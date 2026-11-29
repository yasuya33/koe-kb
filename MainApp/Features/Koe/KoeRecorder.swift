//
//  KoeRecorder.swift
//  koe: 録音 → 自宅 PC の koe-desk に送る → クリップボードと通知とキーボードへ。
//
//  キーボード拡張は iOS の決まりでマイクを使えないので、録音は本体が行う。
//  毎回本体の画面に飛ばないように「待機セッション」を持つ: キーボードのマイクで一度本体を開くと、
//  本体はバックグラウンドでマイクを開いたまま待機し、以後キーボードのマイクは Darwin 通知で
//  本体に「録音 / 停止」を伝えるだけになる（画面は切り替わらない）。一定時間使わなければ待機を終える。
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
        case .noMic: return "マイクが許可されていません（設定 → koe-kb → マイク）"
        case .recordFailed: return "録音を始められませんでした"
        case .noActivity: return "ライブアクティビティを出せないので録音できません（設定 → koe-kb → ライブアクティビティをオン）"
        case .noServer: return "送り先が未設定です（koe-kb の「声」タブで URL を貼ってください）"
        case .server(let code): return "PC の処理に失敗しました（\(code)）。koe-desk が起動しているか、Tailscale がオンか確認してください"
        }
    }
}

/// マイクの音を録音中だけファイルに書く。タップは音声スレッドで呼ばれるので、メインアクターに属さない
final class KoeTapWriter: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var frames: AVAudioFramePosition = 0
    private var rate: Double = 16000

    func begin(_ f: AVAudioFile) {
        lock.withLock { file = f; frames = 0; rate = f.processingFormat.sampleRate }
    }

    /// 書き込みを終えてファイルを閉じる。戻り値は録れた秒数
    func end() -> Double {
        lock.withLock {
            let secs = file == nil ? 0 : Double(frames) / rate
            file = nil  // 解放でファイルが確定する
            return secs
        }
    }

    func write(_ buf: AVAudioPCMBuffer) {
        lock.withLock {
            guard let file else { return }
            do {
                try file.write(from: buf)
                frames += AVAudioFramePosition(buf.frameLength)
            } catch {
                self.file = nil
            }
        }
    }

    /// タップを付ける。nonisolated にしておかないと、クロージャがメインアクター扱いになり音声スレッドで落ちる
    nonisolated static func install(on node: AVAudioInputNode, writer: KoeTapWriter) {
        node.installTap(onBus: 0, bufferSize: 4096, format: node.outputFormat(forBus: 0)) { buf, _ in
            writer.write(buf)
        }
    }
}

/// beginBackgroundTask の ID を、時間切れのハンドラと送信後の両方から終えるための入れ物（メインスレッドでだけ触る）
final class BackgroundTaskBox: @unchecked Sendable {
    var id = UIBackgroundTaskIdentifier.invalid

    @MainActor func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

@MainActor
final class KoeRecorder: ObservableObject {
    static let shared = KoeRecorder()

    @Published var isRecording = false
    @Published private(set) var inSession = false   // マイクを開いたまま待機中（キーボードから画面を切り替えずに録音できる）
    @Published private(set) var uploads = 0
    @Published var status = "待機中"
    @Published var lastText = ""
    @Published var logs: [String] = []
    var isBusy: Bool { uploads > 0 }

    private let engine = AVAudioEngine()
    private let writer = KoeTapWriter()
    private var persistent = false      // 待機を続けるか（false なら 1 回録ったら閉じる: 背面タップ・アプリ内のボタン）
    private var activity: Activity<KoeAttributes>?
    private var startedAt = Date()
    private var lastUsed = Date()
    private var fileURL: URL?
    private var loop: Task<Void, Never>?
    private var starting = false
    private var lastToggleHandled: Double = 0

    private init() {
        // 前回、待機中にアプリが終了させられていたら、キーボードが「待機中」と誤解しないよう戻す
        KoeKeys.defaults.set(0, forKey: KoeKeys.sessionAlive)
        KoeKeys.defaults.set(false, forKey: KoeKeys.recording)
        lastToggleHandled = KoeKeys.defaults.double(forKey: KoeKeys.toggleAt)
        for a in Activity<KoeAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        // キーボードからの「録音 / 停止」。Darwin 通知はすぐ届くが中身を運べないので、合図にだけ使う
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Task { @MainActor in KoeRecorder.shared.checkKeyboardToggle() }
        }, KoeKeys.toggleNotification as CFString, nil, .deliverImmediately)
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            Task { @MainActor in if began { KoeRecorder.shared.interrupted() } }
        }
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { _ in
            Task { @MainActor in KoeRecorder.shared.restartEngine() }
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

    // MARK: 入口

    /// 背面タップ・アプリ内のボタン。待機中ならそのセッションで録り、そうでなければ 1 回だけマイクを開く
    func toggle() async {
        await toggle(keepSession: inSession)
    }

    /// キーボードのマイクで本体が開かれたとき。待機を始めて録音する（以後は画面を切り替えずに済む）
    func toggleFromKeyboard() async {
        await toggle(keepSession: true)
    }

    private func toggle(keepSession: Bool) async {
        if isRecording {
            stop()
            return
        }
        do {
            try await start(keepSession: keepSession)
        } catch {
            // 背面タップから始めたときは画面が無いので、通知で知らせる
            notify(title: "koe: 録音できませんでした", body: error.localizedDescription)
        }
    }

    /// キーボードが App Group に書いた「録音 / 停止」の時刻を見て、新しければ実行する
    func checkKeyboardToggle() {
        let at = KoeKeys.defaults.double(forKey: KoeKeys.toggleAt)
        guard at > lastToggleHandled else { return }
        lastToggleHandled = at
        guard inSession else { return }
        log("キーボードから録音 / 停止")
        Task { await toggle(keepSession: true) }
    }

    // MARK: 待機セッション

    /// 「声」タブの「待機を始める」
    func startSessionForKeyboard() async throws {
        persistent = true
        do {
            try await startSession()
        } catch {
            persistent = false
            throw error
        }
    }

    func startSession() async throws {
        guard !inSession else { return }
        guard await AVAudioApplication.requestRecordPermission() else { throw KoeError.noMic }
        try await Self.activateSession()
        KoeTapWriter.install(on: engine.inputNode, writer: writer)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            Self.deactivateSession()
            throw KoeError.recordFailed
        }
        startedAt = Date()
        // ライブアクティビティが無いと、背面タップからの録音は OS に止められる（AudioRecordingIntent の決まり）
        do {
            try startActivity()
        } catch {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            Self.deactivateSession()
            throw error
        }
        inSession = true
        lastUsed = Date()
        log(persistent ? "待機を開始" : "マイクを開いた")
        loop = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                KoeKeys.defaults.set(Date().timeIntervalSince1970, forKey: KoeKeys.sessionAlive)
                self.checkKeyboardToggle()  // Darwin 通知を取りこぼしたときの保険
                tick += 1
                if tick % 4 == 0, self.persistent, !self.isRecording,
                   Date().timeIntervalSince(self.lastUsed) > Double(KoeSettings.sessionMinutes) * 60 {
                    self.log("しばらく使わなかったので待機を終了")
                    self.endSession()
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// 待機を終えてマイクを閉じる（録音中なら止めて送る）
    func endSession() {
        guard inSession else { return }
        if isRecording { stop() }
        loop?.cancel()
        loop = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        Self.deactivateSession()
        inSession = false
        persistent = false
        KoeKeys.defaults.set(0, forKey: KoeKeys.sessionAlive)
        if !isBusy { endActivity("待機を終了") }
        log("マイクを閉じた")
    }

    /// 電話などで音声が止められた
    private func interrupted() {
        guard inSession else { return }
        log("割り込みで音声が止まった")
        endSession()
    }

    /// イヤホンの抜き差しなどでエンジンが止まったら付け直す
    private func restartEngine() {
        guard inSession else { return }
        log("音声の経路が変わったので付け直し")
        engine.inputNode.removeTap(onBus: 0)
        KoeTapWriter.install(on: engine.inputNode, writer: writer)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            log("付け直し失敗: \(error.localizedDescription)")
            endSession()
        }
    }

    /// オーディオセッションの切り替えは時間がかかって画面が固まることがあるので、画面の処理とは別に行う
    nonisolated private static func activateSession() async throws {
        try await Task.detached(priority: .userInitiated) {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers])
            try s.setActive(true)
        }.value
    }

    nonisolated private static func deactivateSession() {
        Task.detached(priority: .utility) {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: 録音

    func start(keepSession: Bool) async throws {
        guard !isRecording, !starting else {
            log("開始を無視（録音中 \(isRecording) / 開始中 \(starting)）")
            return
        }
        starting = true  // マイク許可を待つあいだに二重に始まらないように
        defer { starting = false }
        log("開始")
        do {
            if keepSession { persistent = true }
            if !inSession { try await startSession() }
            let fmt = engine.inputNode.outputFormat(forBus: 0)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("koe-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: fmt.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ]
            let f = try AVAudioFile(forWriting: url, settings: settings,
                                    commonFormat: fmt.commonFormat, interleaved: fmt.isInterleaved)
            writer.begin(f)
            fileURL = url
        } catch {
            log("開始失敗: \(error.localizedDescription)")
            status = error.localizedDescription
            if !persistent { endSession() }
            if !inSession { persistent = false }
            throw error
        }
        isRecording = true
        startedAt = Date()
        lastUsed = Date()
        status = "録音中…"
        KoeKeys.defaults.set(true, forKey: KoeKeys.recording)
        updateActivity(phase: "recording", message: "録音中")
        log("録音中")
    }

    /// 録音を止めて送る。送信は待たずに返す（背面タップや Dynamic Island の停止がアップロードを待って固まらないように）
    func stop() {
        log("停止の指示")
        guard isRecording, let url = fileURL else {
            log("停止を無視（録音中 \(isRecording)）")
            return
        }
        let secs = writer.end()
        fileURL = nil
        isRecording = false
        lastUsed = Date()
        KoeKeys.defaults.set(false, forKey: KoeKeys.recording)
        log(String(format: "録音を止めた（%.1f 秒）", secs))
        if !persistent { endSessionKeepingActivity() }
        if secs < 0.5 {
            try? FileManager.default.removeItem(at: url)
            status = "短すぎるので送りませんでした"
            KoeKeys.defaults.set(0, forKey: KoeKeys.pendingSince)
            finishActivity(status)
            return
        }
        uploads += 1
        status = "PC で文字起こし中…"
        updateActivity(phase: "processing", message: "文字起こし中…")
        // 画面を離れていても送り終えられるように、少しだけ（約 30 秒）動き続ける時間をもらう
        let bg = BackgroundTaskBox()
        bg.id = UIApplication.shared.beginBackgroundTask(withName: "koe-upload") {
            // すぐ返さないと iOS にアプリごと終了させられる
            Task { @MainActor in
                KoeRecorder.shared.log("バックグラウンドの時間切れ")
                KoeRecorder.shared.notify(title: "koe: 時間切れ", body: "PC の処理が長いので待ちきれませんでした。結果は koe-desk の履歴にあります")
                bg.end()
            }
        }
        Task {
            await self.send(url)
            bg.end()
        }
    }

    /// 1 回だけ開いたマイクを閉じる。表示は送信の結果が出るまで残す
    private func endSessionKeepingActivity() {
        let a = activity
        activity = nil
        endSession()
        activity = a
    }

    private func send(_ url: URL) async {
        defer {
            try? FileManager.default.removeItem(at: url)
            uploads -= 1
        }
        do {
            log("PC へ送信")
            let (text, note) = try await upload(url)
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
                // キーボードから録った分は入力欄に入るので、通知は出さない（うるさいので）
                if !inSession {
                    notify(title: note.isEmpty ? "koe: コピーしました" : "koe: コピーしました（整形なし）", body: text)
                }
            }
            finishActivity(text.isEmpty ? status : "入力しました")
        } catch {
            log("送信失敗: \(error.localizedDescription)")
            status = error.localizedDescription
            KoeKeys.defaults.set(0, forKey: KoeKeys.pendingSince)
            notify(title: "koe: 失敗しました", body: status)
            finishActivity("失敗しました")
        }
    }

    /// 固まりかけたときの後始末: 録音・待機・Dynamic Island の表示・フラグをまとめて片付ける
    func forceReset() {
        log("強制リセット")
        _ = writer.end()
        fileURL = nil
        isRecording = false
        starting = false
        persistent = false
        if inSession { endSession() }
        KoeKeys.defaults.set(false, forKey: KoeKeys.recording)
        KoeKeys.defaults.set(0, forKey: KoeKeys.sessionAlive)
        KoeKeys.defaults.set(0, forKey: KoeKeys.pendingSince)
        for a in Activity<KoeAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
        status = "リセットしました"
    }

    /// (本文, koe-desk の失敗メモ)
    private func upload(_ fileURL: URL) async throws -> (String, String) {
        guard let url = KoeSettings.transcribeURL() else { throw KoeError.noServer }
        var req = URLRequest(url: url, timeoutInterval: 180)
        req.httpMethod = "POST"
        req.setValue("audio/mp4", forHTTPHeaderField: "Content-Type")
        let (body, resp) = try await URLSession.shared.upload(for: req, fromFile: fileURL)
        let http = resp as? HTTPURLResponse
        guard http?.statusCode == 200 else { throw KoeError.server(http?.statusCode ?? 0) }
        let note = (http?.value(forHTTPHeaderField: "X-Koe-Note") ?? "").removingPercentEncoding ?? ""
        return (String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), note)
    }

    // MARK: ライブアクティビティ（更新は待たない。OS 側が遅くても録音の操作を止めない）

    private func startActivity() throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw KoeError.noActivity }
        let state = KoeAttributes.ContentState(phase: "standby", startedAt: startedAt, message: "待機中")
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

    /// 1 回の録音が終わったとき: 待機中なら「待機中」の表示に戻し、そうでなければ数秒後に消す
    private func finishActivity(_ message: String) {
        if inSession {
            updateActivity(phase: "standby", message: message)
        } else if uploads <= 1 {  // ほかの送信が残っていれば、最後の送信が消す
            endActivity(message)
        }
    }

    private func endActivity(_ message: String) {
        guard let a = activity else { return }
        activity = nil
        let state = KoeAttributes.ContentState(phase: "done", startedAt: startedAt, message: message)
        Task { await a.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now + 4)) }
    }

    func notify(title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
