//
//  KoeRecorder.swift
//  koe: 録音 → 自宅 PC の koe-desk に送る → クリップボードと通知。
//  録音中はバックグラウンドでも続き、Dynamic Island / ロック画面に停止ボタンを出す
//

import ActivityKit
import AVFoundation
import Foundation
import UIKit
import UserNotifications

enum KoeError: LocalizedError {
    case noMic, recordFailed, noActivity, noServer, server(Int)

    var errorDescription: String? {
        switch self {
        case .noMic: return "マイクが許可されていません（設定 → koe → マイク）"
        case .recordFailed: return "録音を始められませんでした"
        case .noActivity: return "ライブアクティビティを出せないので録音できません（設定 → koe → ライブアクティビティをオン）"
        case .noServer: return "送り先が未設定です（koe の「声」タブで URL を貼ってください）"
        case .server(let code): return "PC の処理に失敗しました（\(code)）。koe-desk が起動しているか、Tailscale がオンか確認してください"
        }
    }
}

@MainActor
final class KoeRecorder: ObservableObject {
    static let shared = KoeRecorder()

    @Published var isRecording = false
    @Published var isBusy = false
    @Published var status = "待機中"
    @Published var lastText = ""
    @Published var logs: [String] = []

    private var recorder: AVAudioRecorder?
    private var activity: Activity<KoeAttributes>?
    private var startedAt = Date()
    private var stopPoll: Task<Void, Never>?
    private var starting = false
    private var bgTask = UIBackgroundTaskIdentifier.invalid
    private let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("koe.m4a")

    private init() {
        // 前回、録音中にアプリが終了させられていたら、キーボードが「録音中」のまま固まらないよう戻す
        KoeKeys.defaults.set(false, forKey: KoeKeys.recording)
        KoeKeys.defaults.set(false, forKey: KoeKeys.stopRequested)
        // 前回の残りの Dynamic Island 表示を片付ける
        for a in Activity<KoeAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        log("起動")
    }

    /// 動作ログ（「声」タブに出す。話した内容と鍵は書かない）
    func log(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.S"
        logs.insert("\(f.string(from: Date())) \(s)", at: 0)
        if logs.count > 60 { logs.removeLast(logs.count - 60) }
    }

    func toggle() async {
        if isRecording {
            await stop()
        } else {
            do {
                try await start()
            } catch {
                // 背面タップから始めたときは画面が無いので、通知で知らせる
                notify(title: "koe: 録音できませんでした", body: error.localizedDescription)
            }
        }
    }

    /// オーディオセッションの切り替えは時間がかかって画面が固まることがあるので、画面の処理とは別に行う
    nonisolated private static func activateSession() async throws {
        try await Task.detached(priority: .userInitiated) {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try s.setActive(true)
        }.value
    }

    nonisolated private static func deactivateSession() {
        Task.detached(priority: .utility) {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func start() async throws {
        guard !isRecording, !isBusy, !starting else {
            log("開始を無視（録音中 \(isRecording) / 処理中 \(isBusy) / 開始中 \(starting)）")
            return
        }
        starting = true  // マイク許可を待つあいだに二重に始まらないように
        defer { starting = false }
        log("開始")
        do {
            guard await AVAudioApplication.requestRecordPermission() else { throw KoeError.noMic }
            log("マイク許可 OK")
            try await Self.activateSession()
            log("オーディオセッション OK")
            startedAt = Date()
            // ライブアクティビティが無いと、背面タップからの録音は OS に止められる（AudioRecordingIntent の決まり）
            try startActivity()
            log("ライブアクティビティ OK")
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 16000,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ]
            let r = try AVAudioRecorder(url: fileURL, settings: settings)
            guard r.record() else { throw KoeError.recordFailed }
            recorder = r
            log("録音中")
        } catch {
            log("開始失敗: \(error.localizedDescription)")
            status = error.localizedDescription
            endActivity("録音できませんでした")
            Self.deactivateSession()
            throw error
        }
        isRecording = true
        status = "録音中…"
        KoeKeys.defaults.set(true, forKey: KoeKeys.recording)
        KoeKeys.defaults.set(false, forKey: KoeKeys.stopRequested)
        // キーボードの「停止」は App Group のフラグで届く
        stopPoll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                if KoeKeys.defaults.bool(forKey: KoeKeys.stopRequested) {
                    await self?.stop()
                    return
                }
            }
        }
    }

    func stop() async {
        log("停止の指示")
        guard isRecording, let r = recorder else {
            log("停止を無視（録音中 \(isRecording) / 録音機 \(recorder != nil)）")
            return
        }
        stopPoll?.cancel()
        stopPoll = nil
        let secs = r.currentTime
        r.stop()
        recorder = nil
        isRecording = false
        log(String(format: "録音を止めた（%.1f 秒）", secs))
        KoeKeys.defaults.set(false, forKey: KoeKeys.recording)
        KoeKeys.defaults.set(false, forKey: KoeKeys.stopRequested)
        Self.deactivateSession()
        if secs < 0.5 {
            status = "短すぎるので送りませんでした"
            endActivity(status)
            return
        }
        isBusy = true
        status = "PC で文字起こし中…"
        updateActivity(phase: "processing", message: "文字起こし中…")
        // 画面を離れていても送り終えられるように、少しだけ（約 30 秒）動き続ける時間をもらう
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "koe-upload") { [weak self] in
            Task { @MainActor in self?.expireBackground() }
        }
        // 送信は待たずに返す: 背面タップや Dynamic Island の停止がアップロード（最大 180 秒）を待って固まらないように
        Task { await self.sendRecording() }
    }

    private func sendRecording() async {
        do {
            log("PC へ送信")
            let (text, note) = try await upload()
            log("PC から返事（\(text.count) 文字\(note.isEmpty ? "" : "、整形なし")）")
            lastText = text
            if text.isEmpty {
                status = "声が聞き取れませんでした"
                KoeKeys.defaults.set(0, forKey: KoeKeys.pendingSince)
            } else {
                UIPasteboard.general.string = text
                KoeKeys.defaults.set(text, forKey: KoeKeys.result)
                KoeKeys.defaults.set(Date().timeIntervalSince1970, forKey: KoeKeys.resultAt)
                status = note.isEmpty ? "コピーしました" : "コピーしました（\(note)）"
                notify(title: note.isEmpty ? "koe: コピーしました" : "koe: コピーしました（整形なし）", body: text)
            }
            endActivity(text.isEmpty ? status : "コピーしました")
        } catch {
            log("送信失敗: \(error.localizedDescription)")
            status = error.localizedDescription
            KoeKeys.defaults.set(0, forKey: KoeKeys.pendingSince)
            notify(title: "koe: 失敗しました", body: status)
            endActivity("失敗しました")
        }
        isBusy = false
        endBackground()
    }

    /// 固まりかけたときの後始末: 録音・Dynamic Island の表示・フラグをまとめて片付ける
    func forceReset() {
        log("強制リセット")
        stopPoll?.cancel()
        stopPoll = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        isBusy = false
        starting = false
        KoeKeys.defaults.set(false, forKey: KoeKeys.recording)
        KoeKeys.defaults.set(false, forKey: KoeKeys.stopRequested)
        Self.deactivateSession()
        for a in Activity<KoeAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
        endBackground()
        status = "リセットしました"
    }

    private func endBackground() {
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }

    /// バックグラウンドの持ち時間が切れたとき。すぐ返さないと iOS にアプリごと終了させられる
    private func expireBackground() {
        log("バックグラウンドの時間切れ")
        notify(title: "koe: 時間切れ", body: "PC の処理が長いので待ちきれませんでした。結果は koe-desk の履歴にあります")
        endActivity("時間切れ")
        endBackground()
    }

    /// (本文, koe-desk の失敗メモ)
    private func upload() async throws -> (String, String) {
        guard let url = KoeSettings.transcribeURL() else { throw KoeError.noServer }
        var req = URLRequest(url: url, timeoutInterval: 180)
        req.httpMethod = "POST"
        req.setValue("audio/mp4", forHTTPHeaderField: "Content-Type")
        let data = try Data(contentsOf: fileURL)
        let (body, resp) = try await URLSession.shared.upload(for: req, from: data)
        let http = resp as? HTTPURLResponse
        guard http?.statusCode == 200 else { throw KoeError.server(http?.statusCode ?? 0) }
        let note = (http?.value(forHTTPHeaderField: "X-Koe-Note") ?? "").removingPercentEncoding ?? ""
        return (String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), note)
    }

    // MARK: ライブアクティビティ（更新は待たない。OS 側が遅くても録音の操作を止めない）

    private func startActivity() throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw KoeError.noActivity }
        let state = KoeAttributes.ContentState(phase: "recording", startedAt: startedAt, message: "録音中")
        do {
            activity = try Activity.request(attributes: KoeAttributes(modeName: KoeSettings.modeName),
                                            content: .init(state: state, staleDate: nil))
        } catch {
            throw KoeError.noActivity
        }
    }

    private func updateActivity(phase: String, message: String) {
        guard let a = activity else { return }
        let state = KoeAttributes.ContentState(phase: phase, startedAt: startedAt, message: message)
        Task { await a.update(.init(state: state, staleDate: nil)) }
    }

    private func endActivity(_ message: String) {
        guard let a = activity else { return }
        activity = nil
        let state = KoeAttributes.ContentState(phase: "done", startedAt: startedAt, message: message)
        Task { await a.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now + 4)) }
    }

    private func notify(title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
