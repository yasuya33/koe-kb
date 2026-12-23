//
//  KoeRecorder.swift
//  koe: 録音 → 文字起こし（この iPhone の中か、自宅 PC の koe-desk）→ クリップボードと通知とキーボードへ。
//
//  キーボード拡張は iOS の決まりでマイクを使えないので、録音は本体が行う。
//  毎回本体の画面に飛ばないように「待機セッション」を持つ: キーボードのマイクで一度本体を開くと、
//  本体はバックグラウンドでマイクを開いたまま待機し、以後キーボードのマイクは Darwin 通知で
//  本体に「録音 / 停止」を伝えるだけになる（画面は切り替わらない）。待機は自動では終えない（アプリを開くと始め直す）。
//

import Accelerate
import ActivityKit
import AVFoundation
import Foundation
import UIKit
import UserNotifications

enum KoeError: LocalizedError {
    case noMic, recordFailed, noActivity, noServer, server(Int), noDeviceSpeech, noVoice, timeout, noLocalModel, noSpace, noMemory

    var errorDescription: String? {
        switch self {
        case .noMic: return "マイクが許可されていません（設定 → KoeStyle → マイク）"
        case .recordFailed: return "録音を始められませんでした"
        case .noActivity: return "ライブアクティビティを出せないので録音できません（設定 → KoeStyle → ライブアクティビティをオン）"
        case .noServer: return "送り先が未設定です（KoeStyle の「声」タブで URL を貼ってください）"
        case .server(let code): return "PC の処理に失敗しました（\(code)）。koe-desk が起動しているか、Tailscale がオンか確認してください"
        case .noDeviceSpeech:
            #if KOE_STORE
            return "この iPhone では日本語の音声認識を使えません"
            #else
            return "この iPhone では日本語の音声認識を使えません（設定で自宅 PC を選べます）"
            #endif
        case .noVoice: return "声が聞き取れませんでした"
        case .timeout: return "時間内に終わりませんでした"
        case .noLocalModel: return "高性能モデルを用意できませんでした"
        case .noSpace: return "iPhone の空き容量が足りません"
        case .noMemory: return "メモリが足りないので、高性能モデルを使えません"
        }
    }
}

/// マイクの音を録音中だけファイルに書く。タップは音声スレッドで呼ばれるので、メインアクターに属さない
final class KoeTapWriter: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var frames: AVAudioFramePosition = 0
    private var rate: Double = 16000
    private let levelLock = NSLock()  // 画面が 30Hz で読むので、書き込み（AAC 変換）のロックとは分ける
    private var _level: Float = 0     // 音量（0〜1）。画面の波形に使う（画面は録音中だけ読む）
    private var segment: AVAudioFile?  // 議事録: 数分ごとの区切りのファイル（録音中に文字起こしと要約を進める）
    private var segmentFrames: AVAudioFramePosition = 0
    private var segmentBroken = false  // 区切りに書き込めなかった（その区切りは欠けている）
    private var live: KoeLive?         // 録音しながらの文字起こし（録音全体の分）
    private var segmentLive: KoeLive?  // 同じく、区切りの分

    var level: Float { levelLock.withLock { _level } }

    func begin(_ f: AVAudioFile, live l: KoeLive?) {
        lock.withLock { file = f; frames = 0; rate = f.processingFormat.sampleRate; live = l }
    }

    /// 書き込みを終えてファイルを閉じる。戻り値は録れた秒数と、録音しながらの文字起こし
    func end() -> (seconds: Double, live: KoeLive?) {
        lock.withLock {
            let r = (Double(frames) / rate, live)
            file = nil  // 解放でファイルが確定する
            frames = 0
            live?.close()
            live = nil
            return r
        }
    }

    /// 区切りのファイルを替える（nil で閉じるだけ）。戻り値は閉じたファイルの秒数・書き込みに失敗したか・その区切りの文字起こし
    func swapSegment(_ f: AVAudioFile?, live l: KoeLive?) -> (seconds: Double, broken: Bool, live: KoeLive?) {
        lock.withLock {
            let r = (Double(segmentFrames) / rate, segmentBroken, segmentLive)
            segmentLive?.close()
            segmentLive = l
            segment = f  // 解放でファイルが確定する
            segmentFrames = 0
            segmentBroken = false
            return r
        }
    }

    /// 録音しながらの文字起こしだけをやめる（録音は続ける。止めた後にファイルから文字にする）
    func cancelLive() {
        lock.withLock {
            live?.cancel()
            segmentLive?.cancel()
            live = nil
            segmentLive = nil
        }
    }

    func write(_ buf: AVAudioPCMBuffer) {
        guard lock.withLock({ file != nil }) else { return }  // 待機中（録音していない）は何もしない: 電池のため
        if let ch = buf.floatChannelData?[0], buf.frameLength > 0 {
            var rms: Float = 0
            vDSP_rmsqv(ch, 1, &rms, vDSP_Length(buf.frameLength))
            // -50dB〜0dB を 0〜1 に。少しなめらかにする
            let norm = max(0, min(1, (20 * log10(max(rms, 1e-6)) + 50) / 50))
            levelLock.withLock { _level = _level * 0.4 + norm * 0.6 }
        }
        lock.withLock {
            guard let file else { return }
            do {
                try file.write(from: buf)
                frames += AVAudioFramePosition(buf.frameLength)
                live?.append(buf)
            } catch {
                self.file = nil  // 以後は書かない。書けた分（frames）は送る
            }
            if let segment {
                do {
                    try segment.write(from: buf)
                    segmentFrames += AVAudioFramePosition(buf.frameLength)
                    segmentLive?.append(buf)
                } catch {
                    self.segment = nil  // 区切りは失敗しても、止めた後に録音全体からやり直す（swapSegment で知らせる）
                    segmentBroken = true
                }
            }
        }
    }

    /// タップを付ける。nonisolated にしておかないと、クロージャがメインアクター扱いになり音声スレッドで落ちる。
    /// 経路の切り替え途中は書式が 0Hz/0ch になり、そのまま付けると例外で落ちるので false を返す
    /// Bluetooth などで経路が変わった直後は、出力の書式（outputFormat）が古いまま残り、マイクの実際の書式（inputFormat）と
    /// サンプルレートが食い違うことがある。そのまま付けると AVFAudio の例外（format.sampleRate == hwFormat.sampleRate）で
    /// アプリごと落ちるので、食い違っているときも false を返す（呼び出し側は少し待ってエンジンを作り直す）
    nonisolated static func install(on node: AVAudioInputNode, writer: KoeTapWriter) -> Bool {
        let fmt = node.outputFormat(forBus: 0)
        let hw = node.inputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0, hw.sampleRate > 0, hw.channelCount > 0,
              fmt.sampleRate == hw.sampleRate else { return false }
        node.installTap(onBus: 0, bufferSize: 4096, format: fmt) { buf, _ in
            writer.write(buf)
        }
        return true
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

extension Notification.Name {
    /// キーボードでモードが変わった（「声」タブのモードの表示を合わせる）
    static let koeModeChanged = Notification.Name("koeModeChanged")
}

@MainActor
final class KoeRecorder: ObservableObject {
    static let shared = KoeRecorder()

    @Published var isRecording = false
    @Published private(set) var inSession = false   // マイクを開いたまま待機中（キーボードから画面を切り替えずに録音できる）
    @Published private(set) var uploads = 0
    @Published var status = "待機中"
    @Published var logs: [String] = []
    var isBusy: Bool { uploads > 0 }
    /// キーボード待機がオンか（中央のボタンで 1 回録るためにマイクを開いているだけのときは false）
    var keyboardStandby: Bool { inSession && persistent }
    /// 画面の状態: idle / standby / recording / processing（ライブアクティビティの phase と同じ名前）
    var phase: String { isRecording ? "recording" : isBusy ? "processing" : keyboardStandby ? "standby" : "idle" }
    /// 録音中の音量（0〜1）。毎フレーム読む
    var audioLevel: Float { writer.level }

    /// 経路が変わったら作り直す（同じエンジンを使い回すと、古い書式が残って付け直しで落ちることがある）
    private var engine = AVAudioEngine()
    private var restartPending = false  // 経路の変化は続けて届くので、まとめて 1 回だけ付け直す
    /// ショートカット・背面タップ・ライブアクティビティのボタン（App Intents）を実行している数。
    /// 実行中にマイク（オーディオセッション）やライブアクティビティを閉じると、iOS の App Intents の中で
    /// アプリごと落ちることがある（1.1.1 ビルド 34 のクラッシュの記録: BackgroundShortcutRunner から実行中に
    /// setActive(false) が走っていた）ので、閉じるのは実行が終わって少したってからにする
    private(set) var intentsRunning = 0

    /// App Intents の perform から呼ぶ。終わってもすぐには数を減らさない（iOS が実行の後始末をする間も閉じないように）
    func runIntent(_ work: @MainActor () async -> Void) async {
        intentsRunning += 1
        await work()
        Task {
            try? await Task.sleep(for: .seconds(1))
            intentsRunning -= 1
        }
    }

    /// App Intents の実行が終わるまで待つ（マイクやライブアクティビティを閉じる前に）
    func waitForIntents() async {
        while intentsRunning > 0 { try? await Task.sleep(for: .milliseconds(200)) }
    }
    private let writer = KoeTapWriter()
    @Published private(set) var persistent = false  // 待機を続けるか（false なら 1 回録ったら閉じる: 背面タップ・アプリ内のボタン）
    private var activity: Activity<KoeAttributes>?
    @Published private(set) var startedAt = Date()
    private var fileURL: URL?
    private var loop: Task<Void, Never>?
    private var starting = false
    private var sessionStarting = false
    private var minutesJob: AnyObject?   // 議事録をつくっている途中（KoeMinutes。iOS 26 から）
    private var segmentURL: URL?
    private var segmentStarted = Date()
    private var lastActive = Date()  // 最後に録音・文字起こしをしていた時刻（待機の時間制限に使う）
    private var captureFromKeyboard = false  // いまの録音がキーボードからか（結果は入力欄に入るので通知を出さない）
    /// 止め忘れで録り続けない上限。キーボードは短い入力なので 5 分、アプリ内のボタン・背面タップは会議も録れるよう 3 時間
    private var maxSeconds: Double { captureFromKeyboard ? 300 : 3 * 3600 }

    private init() {
        // 前回、文字起こしの途中でアプリが終わって残った録音（一時フォルダ）。いまの録音と混ざらないよう、ここで一覧を取っておく
        let left = ((try? FileManager.default.contentsOfDirectory(at: .temporaryDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("koe-") && $0.pathExtension == "m4a" }
        if !left.isEmpty { Task { @MainActor in KoeRecorder.shared.rescue(left) } }
        #if KOE_STORE
        toggleSeen = KoeKeys.defaults.integer(forKey: KoeKeys.toggleSeq)  // 起動前に押された分は数えない
        #endif
        // 前回、待機中にアプリが終了させられていたら、キーボードが「待機中」と誤解しないよう戻す
        KoeKeys.defaults.set(0, forKey: KoeKeys.sessionAlive)
        KoeKeys.defaults.set(false, forKey: KoeKeys.recording)
        for a in Activity<KoeAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        // キーボードからの「録音 / 停止」。Darwin 通知は App Group が無い署名（無料 Apple ID）でも届く
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Task { @MainActor in
                #if KOE_STORE
                // ストア版: 合図だけでは動かない。キーボードが App Group の回数を増やしたときだけ（ほかのアプリが同じ名前の通知を送っても録音させない）
                guard await KoeRecorder.shared.toggleRequested() else { return }
                #endif
                KoeRecorder.shared.keyboardToggled()
            }
        }, KoeDarwin.toggle as CFString, nil, .deliverImmediately)
        observeKeyboardModes()
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            Task { @MainActor in if began { KoeRecorder.shared.interrupted() } }
        }
        // エンジンは作り直すので、どのエンジンの通知も受けて、いまのエンジンのものだけ扱う
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { n in
            let source = n.object.map { ObjectIdentifier($0 as AnyObject) }
            Task { @MainActor in
                let r = KoeRecorder.shared
                guard source == nil || source == ObjectIdentifier(r.engine) else { return }
                r.scheduleRestart()
            }
        }
        // 音声の仕組みが iOS 側で作り直された（まれ）。古いエンジンを触ると落ちるので、作り直して付け直す
        nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in KoeRecorder.shared.mediaServicesReset() }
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

    /// 途中で残った録音を履歴に移す（あとでやり直せる）。書き終える前に終わった録音は読めないので、そのままにする
    private func rescue(_ files: [URL]) {
        for f in files {
            guard let audio = try? AVAudioFile(forReading: f) else { continue }
            let secs = Double(audio.length) / audio.processingFormat.sampleRate
            if secs >= 0.5, KoeHistory.shared.keepUnsent(f, seconds: secs) { log("前回の途中の録音を履歴に残した") }
        }
    }

    // MARK: 入口

    /// 背面タップ・アプリ内のボタン。キーボード待機中ならそのまま待機を続け、そうでなければ 1 回だけ録る
    func toggle() async {
        await toggle(keepSession: persistent)
    }

    /// キーボードのマイクで本体が開かれたとき。待機を始めて録音する（以後は画面を切り替えずに済む）
    func toggleFromKeyboard() async {
        KoeKeys.defaults.set(true, forKey: KoeKeys.keyboardUsed)
        await toggle(keepSession: true, fromKeyboard: true)
    }

    private func toggle(keepSession: Bool, fromKeyboard: Bool = false) async {
        if isRecording {
            stop()
            return
        }
        do {
            try await start(keepSession: keepSession, fromKeyboard: fromKeyboard)
        } catch {
            // 背面タップから始めたときは画面が無いので、通知で知らせる
            notify(title: "KoeStyle: 録音できませんでした", body: error.localizedDescription)
        }
    }

    /// キーボードで選んだモードにする（「声」タブのモードも変わる）
    func setModeFromKeyboard(_ id: String) {
        guard !id.isEmpty, id != KoeSettings.mode else { return }
        #if KOE_STORE
        // 一覧に無い ID（壊れた値・ほかから差し込まれた値）では切り替えない
        guard let name = (KoeSettings.cachedModes + KoeSettings.deviceModes).first(where: { $0.id == id })?.name else {
            log("知らないモードが届いたので、切り替えなかった")
            return
        }
        #else
        let name = KoeSettings.cachedModes.first { $0.id == id }?.name ?? id
        #endif
        KoeSettings.setMode(id: id, name: name)
        NotificationCenter.default.post(name: .koeModeChanged, object: nil)
        log("キーボードでモードを「\(name)」に")
    }

    private var observedModes: Set<String> = []

    /// キーボードの上の段でモードを選んだ合図を受ける。待機中（バックグラウンド）はペーストボードを読めないので、
    /// モードごとに「<KoeDarwin.prefix>.mode.<ID>」という名前の Darwin 通知を待つ（一覧が増えたら呼び直す）。
    /// ストア版は合図 1 本（modeChanged）を待ち、ID は App Group から読む
    func observeKeyboardModes() {
        #if KOE_STORE
        guard observedModes.insert(KoeDarwin.modeChanged).inserted else { return }
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Task { @MainActor in
                guard await KoeRecorder.shared.freshFromKeyboard(KoeKeys.keyboardModeReqAt),
                      let id = KoeKeys.defaults.string(forKey: KoeKeys.keyboardModeReq) else { return }
                KoeRecorder.shared.setModeFromKeyboard(id)
            }
        }, KoeDarwin.modeChanged as CFString, nil, .deliverImmediately)
        #else
        for m in KoeSettings.cachedModes where !observedModes.contains(m.id) {
            observedModes.insert(m.id)
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, name, _, _ in
                guard let raw = name?.rawValue as String?, raw.hasPrefix(KoeDarwin.modePrefix) else { return }
                let id = String(raw.dropFirst(KoeDarwin.modePrefix.count))
                Task { @MainActor in KoeRecorder.shared.setModeFromKeyboard(id) }
            }, (KoeDarwin.modePrefix + m.id) as CFString, nil, .deliverImmediately)
        }
        #endif
    }

    #if KOE_STORE
    private var consumedAt: [String: Double] = [:]
    private var toggleSeen = 0

    /// ストア版: キーボードが App Group の回数（toggleSeq）を増やしていれば 1 回分使って true。素早く 2 回押しても 2 回切り替わる。
    /// 合図（Darwin 通知）が UserDefaults の値より先に届くことがあるので、0.5 秒まで待つ
    func toggleRequested() async -> Bool {
        for _ in 0..<6 {
            if KoeKeys.defaults.integer(forKey: KoeKeys.toggleSeq) > toggleSeen {
                toggleSeen += 1
                return true
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// ストア版: キーボードが App Group に書いた時刻（key）が、前に使ったものより新しく 3 秒以内なら true（一度使った時刻は二度使わない）。
    /// 合図（Darwin 通知）が UserDefaults の値より先に届くことがあるので、0.5 秒まで待つ
    func freshFromKeyboard(_ key: String) async -> Bool {
        for _ in 0..<6 {
            let at = KoeKeys.defaults.double(forKey: key)
            if at > consumedAt[key, default: 0], Date().timeIntervalSince1970 - at < 3 {
                consumedAt[key] = at
                return true
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
    #endif

    /// 録音中の録音がキーボードから始めたものか（画面に「◀ で戻って話せます」と出す）
    var recordingFromKeyboard: Bool { isRecording && captureFromKeyboard }

    /// アプリを開いたときに、キーボード用の待機を始め直す（iOS に止められていた場合など。キーボードのマイクで画面を切り替えずに済むように）
    func resumeStandbyIfWanted() async {
        // 入れてすぐマイクを開かないように、PC を設定したか、キーボードから一度録音した後だけ
        guard KoeSettings.isConfigured, KoeSettings.hasServer || KoeKeys.defaults.bool(forKey: KoeKeys.keyboardUsed),
              !inSession else { return }
        do {
            try await startSessionForKeyboard()
        } catch {
            log("待機を始められませんでした: \(error.localizedDescription)")
        }
    }

    /// キーボードのマイク（待機中だけ届く Darwin 通知）
    func keyboardToggled() {
        guard inSession else { return }
        log("キーボードから録音 / 停止")
        Task { await toggle(keepSession: true, fromKeyboard: true) }
    }

    // MARK: 待機セッション

    /// キーボード用の待機を始める（アプリを開いたとき・送り先を設定したとき）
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
        // 別の入口（アプリを開いたときの待機の再開と、キーボードからの録音など）が始めている途中なら、終わるのを待つ
        while sessionStarting { try? await Task.sleep(for: .milliseconds(50)) }
        guard !inSession else { return }
        sessionStarting = true  // 許可やセッション切り替えを待つあいだに二重にタップを付けないように
        defer { sessionStarting = false }
        guard await AVAudioApplication.requestRecordPermission() else { throw KoeError.noMic }
        KoeLocalServer.shared.start()  // キーボードが結果を取りに来る窓口
        try await Self.activateSession()
        // 毎回新しいエンジンで始める（待機していない間に経路が変わっても、古い書式を引きずらない）
        engine = AVAudioEngine()
        guard KoeTapWriter.install(on: engine.inputNode, writer: writer) else {
            Self.deactivateSession()
            throw KoeError.recordFailed
        }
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
        lastActive = Date()
        log(persistent ? "待機を開始" : "マイクを開いた")
        loop = Task { [weak self] in
            var lastAlive = Date.distantPast
            while !Task.isCancelled {
                guard let self else { return }
                let now = Date()
                // 生存の合図（0.5 秒ごと）。キーボードはこれが 2.5 秒以内に届いていれば本体を開かない
                if now.timeIntervalSince(lastAlive) >= 0.5 {
                    lastAlive = now
                    KoeDarwin.post(self.isRecording ? KoeDarwin.aliveRecording
                                   : self.uploads > 0 ? KoeDarwin.aliveBusy : KoeDarwin.aliveIdle)
                    // App Group がある署名のときだけ（無料署名ではキーボードから読めないので書かない）
                    if KoeKeys.groupAvailable { KoeKeys.defaults.set(now.timeIntervalSince1970, forKey: KoeKeys.sessionAlive) }
                }
                // キーボードの上の段に、録音中の声の大きさを出す
                if self.isRecording {
                    let n = min(7, Int(self.audioLevel * 8))
                    #if KOE_STORE
                    // ストア版: 値は App Group に置き、通知は合図だけ（声の大きさを通知の名前でほかのアプリに見せない）
                    KoeKeys.defaults.set(n, forKey: KoeKeys.level)
                    KoeDarwin.post(KoeDarwin.levelChanged)
                    #else
                    KoeDarwin.post(KoeDarwin.level(n))
                    #endif
                }
                // 待機の時間制限（M3）: 録音も文字起こしもしていない時間が続いたら、待機を終えてマイクを閉じる
                if self.isRecording || self.uploads > 0 {
                    self.lastActive = now
                } else if self.persistent, now.timeIntervalSince(self.lastActive) > Double(KoeSettings.standbyMinutes * 60) {
                    self.log("\(KoeSettings.standbyMinutes) 分なにもしなかったので待機を終えた")
                    self.endSession()
                    return
                }
                // 議事録: 3 分ごとに区切って、録音しながら文字起こしと要約を進める
                if self.isRecording, self.minutesJob != nil, Date().timeIntervalSince(self.segmentStarted) >= 180 {
                    self.rotateSegment()
                }
                // 止め忘れ（経路の変化で録音が切り替わったときなど）で録り続けないように
                if self.isRecording, Date().timeIntervalSince(self.startedAt) > self.maxSeconds {
                    self.log("最長時間に達したので停止")
                    self.stop()
                }
                // 録音中だけ細かく回す（声の大きさを送るため）。待機中は電池のためにゆっくり
                try? await Task.sleep(for: .milliseconds(self.isRecording ? 100 : 250))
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
        KoeDarwin.post(KoeDarwin.ended)
        if !isBusy { endActivity("待機を終了") }
        log("マイクを閉じた")
    }

    /// 電話などで音声が止められた
    private func interrupted() {
        guard inSession else { return }
        log("割り込みで音声が止まった")
        endSession()
    }

    /// イヤホンの抜き差し・車の Bluetooth などで経路が変わった。通知は続けて届き、経路が落ち着くまで書式が揺れるので、
    /// 少し待ってから 1 回だけ付け直す
    private func scheduleRestart() {
        guard inSession, !restartPending else { return }
        restartPending = true
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            restartPending = false
            restartEngine()
        }
    }

    /// 経路が変わってエンジンが止まったら、エンジンを作り直して付け直す（書式が落ち着くまで数回待つ）
    private func restartEngine() {
        guard inSession else { return }
        log("音声の経路が変わったので付け直し")
        // 書式が変わるので、録音中ならそこまでの分を送ってから付け直す
        if isRecording { stop() }
        guard inSession else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        Task {
            for attempt in 0..<5 {
                guard inSession else { return }
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(300)) }
                guard inSession else { return }
                let fresh = AVAudioEngine()
                guard KoeTapWriter.install(on: fresh.inputNode, writer: writer) else { continue }
                fresh.prepare()
                do {
                    try fresh.start()
                } catch {
                    fresh.inputNode.removeTap(onBus: 0)
                    continue
                }
                engine = fresh
                return
            }
            log("付け直し失敗（マイクの書式が落ち着かない）")
            endSession()
        }
    }

    /// 音声の仕組みが作り直された: 古いエンジンは使えないので捨て、待機中ならセッションを開き直して付け直す
    private func mediaServicesReset() {
        log("音声の仕組みが作り直された")
        engine = AVAudioEngine()  // 古いエンジンには触らない
        guard inSession else { return }
        Task {
            try? await Self.activateSession()
            restartEngine()
        }
    }

    /// オーディオセッションの切り替えは時間がかかって画面が固まることがあるので、画面の処理とは別に行う
    nonisolated private static func activateSession() async throws {
        try await Task.detached(priority: .userInitiated) {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers])  // A2DP: 待機中もイヤホンの音質を落とさない（マイクは本体）
            try s.setActive(true)
        }.value
    }

    nonisolated private static func deactivateSession() {
        Task.detached(priority: .utility) {
            // ショートカットなどの実行中は閉じない（App Intents の中で落ちるのを避ける）
            await KoeRecorder.shared.waitForIntents()
            // 閉じている間にまた待機が始まっていたら閉じない（開いたばかりのマイクの下で止めると、エンジンが止まる）
            let reopened = await MainActor.run { KoeRecorder.shared.inSession }
            guard !reopened else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: 録音

    func start(keepSession: Bool, fromKeyboard: Bool = false) async throws {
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
            guard inSession, engine.isRunning else { throw KoeError.recordFailed }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("koe-\(UUID().uuidString).m4a")
            let file = try audioFile(url)
            // 議事録・箇条書き・要約・メール: 長い録音に備えて、録音しながら区切りごとに文字起こしと要約を進める
            if #available(iOS 26, *), KoeSettings.usesDevice, let style = KoeMinutes.Style(rawValue: KoeSettings.mode) {
                writer.begin(file, live: nil)
                minutesJob = KoeMinutes(style: style)
                rotateSegment()
            } else {
                writer.begin(file, live: makeLive())
            }
            fileURL = url
        } catch {
            log("開始失敗: \(error.localizedDescription)")
            status = error.localizedDescription
            postFailedIfLast()
            if !persistent, uploads == 0 { endSession() }
            if !inSession { persistent = false }
            throw error
        }
        isRecording = true
        captureFromKeyboard = fromKeyboard
        startedAt = Date()
        status = "録音中…"
        KoeKeys.defaults.set(true, forKey: KoeKeys.recording)
        updateActivity(phase: "recording", message: "録音中")
        log("録音中")
        // 話しているあいだに、止めた後に使うものを用意しておく
        KoeSettings.warm()  // PC の整形 AI を読み込ませる（冷えていると約 8 秒かかる）
        KoeCloud.warm()
        if #available(iOS 26, *), KoeSettings.usesDevice, KoeSettings.mode == "auto" { KoeDevice.warmPolish() }
    }

    /// 録音しながらの文字起こし（この iPhone の中で文字にするときだけ。クラウドは録音を丸ごと送る）
    private func makeLive() -> KoeLive? {
        guard #available(iOS 26, *), KoeSettings.usesDevice, !KoeSettings.usesCloud || KoeCloud.transcribePaused else { return nil }
        return KoeLive()
    }

    /// 前の録音をファイルから文字にするのに、認識の空きが要るとき（KoeDevice）
    func cancelLive() {
        writer.cancelLive()
        log("前の録音を先に文字にするので、録音中の文字起こしをやめた")
    }

    /// 録音用のファイル（AAC。マイクの書式に合わせる）
    private func audioFile(_ url: URL) throws -> AVAudioFile {
        let fmt = engine.inputNode.outputFormat(forBus: 0)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: fmt.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        return try AVAudioFile(forWriting: url, settings: settings, commonFormat: fmt.commonFormat, interleaved: fmt.isInterleaved)
    }

    /// 議事録: 区切りのファイルを新しくし、閉じた区切りを文字起こしと要約に回す（名前は前回の残りを拾う koe-*.m4a と分ける）
    private func rotateSegment(closing: Bool = false) {
        guard #available(iOS 26, *), let job = minutesJob as? KoeMinutes else { return }
        var next: (url: URL, file: AVAudioFile)?
        if !closing {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("koeseg-\(UUID().uuidString).m4a")
            if let f = try? audioFile(url) { next = (url, f) } else { job.markFailed() }  // 次の区切りが作れない: 抜けが出るので全体から
        }
        let closed = writer.swapSegment(next?.file, live: next == nil ? nil : makeLive())
        if closed.broken { job.markFailed() }
        if let old = segmentURL { job.add(segment: old, seconds: closed.seconds, live: closed.live) } else { closed.live?.cancel() }
        segmentURL = next?.url
        segmentStarted = Date()
    }

    /// 議事録の途中をやめる（区切りのファイルを消す）
    private func dropMinutes() {
        writer.swapSegment(nil, live: nil).live?.cancel()
        if let s = segmentURL { try? FileManager.default.removeItem(at: s) }
        segmentURL = nil
        minutesJob = nil
    }

    /// 録音を止めて送る。送信は待たずに返す（背面タップや Dynamic Island の停止がアップロードを待って固まらないように）
    func stop() {
        log("停止の指示")
        guard isRecording, let url = fileURL else {
            log("停止を無視（録音中 \(isRecording)）")
            return
        }
        // 議事録: 最後の区切りを閉じて回す（短すぎて送らないときは捨てる）
        let minutes = minutesJob
        rotateSegment(closing: true)
        minutesJob = nil
        let (secs, live) = writer.end()
        fileURL = nil
        isRecording = false
        KoeKeys.defaults.set(false, forKey: KoeKeys.recording)
        log(String(format: "録音を止めた（%.1f 秒）", secs))
        // 1 回だけ開いたマイクは、結果が届くまで開けておく（開いている間は画面を離れても iOS に止められず、長い会議の結果も待てる）
        if secs < 0.5 {
            live?.cancel()
            try? FileManager.default.removeItem(at: url)
            status = "短すぎるので文字起こししませんでした"
            KoeKeys.defaults.set(0, forKey: KoeKeys.pendingSince)
            postFailedIfLast()
            if !persistent, uploads == 0 { endSessionKeepingActivity() }
            if uploads == 0 { finishActivity(status) }  // 送信中なら、その結果が表示を片付ける
            return
        }
        uploads += 1
        status = "文字起こし中…"
        updateActivity(phase: "processing", message: "文字起こし中…")
        // 画面を離れていても送り終えられるように、少しだけ（約 30 秒）動き続ける時間をもらう
        let bg = BackgroundTaskBox()
        bg.id = UIApplication.shared.beginBackgroundTask(withName: "koe-upload") {
            // メインスレッドで呼ばれる。すぐ返さないと iOS にアプリごと終了させられる
            MainActor.assumeIsolated {
                let r = KoeRecorder.shared
                if r.inSession {  // マイクを開いている間は止められないので、そのまま結果を待つ
                    bg.end()
                    return
                }
                r.log("バックグラウンドの時間切れ")
                r.notify(title: "KoeStyle: 時間切れ", body: KoeSettings.usesDevice ? "文字起こしが終わっていません。KoeStyle を開いてください"
                             : "PC の処理が長いので待ちきれませんでした。結果は koe-desk の履歴にあります")
                r.finishActivity("時間切れ")
                bg.end()
            }
        }
        let fromKeyboard = captureFromKeyboard
        Task {
            await self.send(url, fromKeyboard: fromKeyboard, seconds: secs, minutes: minutes, live: live)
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

    /// 1 回だけ開いたマイクを、最後の結果を片付けてから閉じる。
    /// 表示の終了や通知を送り終えるまで少し待つ（閉じた時点で画面の外にいると iOS に止められうるため）
    private func closeOneShotIfDone() {
        guard !persistent, inSession, !isRecording, uploads <= 1 else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            if !persistent, inSession, !isRecording, uploads == 0 { endSession() }
        }
    }

    private func send(_ url: URL, fromKeyboard: Bool, seconds: Double, minutes: AnyObject? = nil, live: KoeLive? = nil) async {
        defer {
            try? FileManager.default.removeItem(at: url)
            uploads -= 1
        }
        do {
            let onDevice = KoeSettings.usesDevice
            let place = onDevice ? "ローカルモデル" : "PC"
            log("\(place)で文字起こし")
            let sent = Date()
            let r = try await transcribe(url, seconds: seconds, minutes: minutes, live: live)
            let (text, note) = (r.text, r.note)
            let hasMore = isRecording || uploads > 1  // キーボードが次の結果も待てるように
            let took = String(format: "%.1f 秒", Date().timeIntervalSince(sent))
            log("\(place)の結果（\(text.count) 文字・全体 \(took)\(r.timing.isEmpty ? "" : "・PC: \(r.timing)")\(note.isEmpty ? "" : "・整形なし")）")
            if text.isEmpty {
                // この iPhone で長めの録音が空だったら、認識の失敗かもしれないので録音を残す（PC なら koe-desk に残る）
                if onDevice, seconds >= 10 { throw KoeError.noVoice }
                status = "声が聞き取れませんでした"
                postFailedIfLast()
            } else {
                if fromKeyboard {
                    // キーボードはこの合図で本体の窓口（App Group があればそちら）から結果を取って入力欄に入れる。
                    // キーボード以外で録った分（会議など）は送らない: 結果を待っている入力欄に紛れ込まないように
                    KoeLocalServer.shared.setResult(text)
                    KoeKeys.defaults.set(hasMore, forKey: KoeKeys.resultMore)  // resultAt より前に書く（キーボードは resultAt を見て読む）
                    KoeKeys.defaults.set(text, forKey: KoeKeys.result)
                    KoeKeys.defaults.set(Date().timeIntervalSince1970, forKey: KoeKeys.resultAt)
                    KoeDarwin.post(hasMore ? KoeDarwin.resultMore : KoeDarwin.result)
                }
                KoeHistory.shared.add(text: text, mode: r.mode, seconds: seconds, serverID: r.serverID, raw: r.raw)
                // 裏にいるとクリップボードに書けない（iOS 15 以降）。書けたかを動作ログに残す
                let before = UIPasteboard.general.changeCount
                if onDevice {  // ほかの端末（ユニバーサルクリップボード）には渡さない
                    UIPasteboard.general.setObjects([text], localOnly: true, expirationDate: nil)
                } else {
                    UIPasteboard.general.string = text
                }
                log(UIPasteboard.general.changeCount != before ? "クリップボードに入れた" : "クリップボードに入れられなかった（裏にいるため）")
                status = note.isEmpty ? "コピーしました（\(took)）" : "コピーしました（\(took)・\(note)）"
                if !fromKeyboard {
                    // キーボードから録った分は入力欄に入るので、通知はキーボード以外だけ（うるさいので）
                    notify(title: note.isEmpty ? "KoeStyle: コピーしました" : "KoeStyle: コピーしました（整形なし）", body: text)
                }
            }
            finishActivity(text.isEmpty ? status : (fromKeyboard ? "入力しました" : "コピーしました"))
        } catch {
            log("文字起こし失敗: \(error.localizedDescription)")
            status = error.localizedDescription
            // 録音は消さずに履歴に残す（PC につながったとき・モデルが用意できたときにやり直せる）。会議を丸ごと失わないように
            let kept = KoeHistory.shared.keepUnsent(url, seconds: seconds)
            postFailedIfLast()
            notify(title: "KoeStyle: 文字起こしできませんでした",
                   body: kept ? "録音は履歴に残しました。あとでやり直せます（\(status)）" : status)
            finishActivity("文字起こしできませんでした")
        }
        closeOneShotIfDone()
    }

    /// 文字起こしできなかった録音を、履歴の全文画面からやり直す
    func resend(_ e: KoeEntry) async throws {
        guard let name = e.audio else { return }
        let r = try await transcribe(KoeHistory.audioURL(name), seconds: e.seconds)
        if r.text.isEmpty, KoeSettings.usesDevice { throw KoeError.noVoice }  // 録音は残す（PC でやり直せるかもしれない）
        KoeHistory.shared.resolve(e.id, text: r.text.isEmpty ? "（声が聞き取れませんでした）" : r.text,
                                  mode: r.mode, serverID: r.serverID, raw: r.raw)
    }

    /// 固まりかけたときの後始末: 録音・待機・Dynamic Island の表示・フラグをまとめて片付ける
    func forceReset() {
        log("強制リセット")
        writer.end().live?.cancel()
        dropMinutes()
        fileURL = nil
        isRecording = false
        starting = false
        persistent = false
        if inSession { endSession() }
        KoeKeys.defaults.set(false, forKey: KoeKeys.recording)
        KoeKeys.defaults.set(0, forKey: KoeKeys.sessionAlive)
        KoeKeys.defaults.set(0, forKey: KoeKeys.pendingSince)
        KoeDarwin.post(KoeDarwin.failed)
        for a in Activity<KoeAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
        status = "リセットしました"
    }

    /// 文字起こしの結果: 本文・失敗メモ・整え方の名前・koe-desk の履歴の番号と時間の内訳（PC だけ）・整える前の文（この iPhone だけ）
    private typealias Transcript = (text: String, note: String, mode: String, serverID: Int?, timing: String, raw: String?)
    private var lastDeviceJob: Task<Void, Never>?

    /// 設定した場所（この iPhone / 自宅 PC）で文字起こしする
    private func transcribe(_ fileURL: URL, seconds: Double, minutes: AnyObject? = nil, live: KoeLive? = nil) async throws -> Transcript {
        guard #available(iOS 26, *), KoeSettings.usesDevice else { return try await upload(fileURL, seconds: seconds) }
        let polishes = KoeSettings.mode != "raw"
        // 議事録: 録音中に進めた分を使う（履歴からやり直すときは、録音全体から作る）
        let minutesJob = minutes as? KoeMinutes ?? KoeMinutes.Style(rawValue: KoeSettings.mode).map(KoeMinutes.init(style:))
        // 1 本ずつ、録った順に行う（続けて録ったときに、短い 2 本目が先に入力欄に入らないように。OS も同時の認識の数を絞っている）
        let previous = lastDeviceJob
        let job = Task { () async throws -> Transcript in
            await previous?.value
            if let minutesJob {
                let r = try await minutesJob.finish(fullFile: fileURL, seconds: seconds)
                let name = minutesJob.style.name
                guard let text = r.text else { return (r.transcript, r.transcript.isEmpty ? "" : "\(name)にできませんでした", "原文", nil, "", nil) }
                return (text, "", name, nil, "", r.transcript)
            }
            let (raw, together) = try await KoeDevice.transcribe(fileURL, seconds: seconds, live: live, polishing: polishes)
            guard polishes, !raw.isEmpty else { return (raw, "", "原文", nil, "", nil) }
            // 直すところの無い短い文は、AI を待たずにそのまま使う
            guard KoePolishCheck.needsPolish(raw) else { return (raw, "", "おまかせ", nil, "", nil) }
            if let together {  // 中継が文字起こしと一緒に整形した
                guard KoePolishCheck.isFaithful(raw: raw, polished: together) else { return (raw, "整形なし", "原文", nil, "", nil) }
                return (together, "", "おまかせ", nil, "", raw)
            }
            let began = Date()
            let polished = await KoeDevice.polish(raw)
            self.log(String(format: "整形に %.1f 秒", Date().timeIntervalSince(began)))
            guard let text = polished else { return (raw, "整形なし", "原文", nil, "", nil) }
            return (text, "", "おまかせ", nil, "", raw)
        }
        lastDeviceJob = Task { _ = try? await job.value }
        return try await job.value
    }

    /// この iPhone で文字起こしするとき、日本語のモデルを先に用意する（初回だけ OS がダウンロードする。PC を使うときは何もしない）
    func prepareDeviceSpeech() async {
        guard #available(iOS 26, *), KoeSettings.usesDevice else { return }
        let preparing = "音声認識の準備中（初回だけ、日本語のモデルをダウンロードします）"
        guard status != preparing else { return }
        do {
            let request = try await KoeDevice.modelRequest()
            if status.hasPrefix("音声認識を準備できませんでした") { status = "待機中" }  // 前の失敗の表示を消す
            guard let request else { return }
            status = preparing
            log("日本語のモデルをダウンロード")
            try await request.downloadAndInstall()
            log("日本語のモデルを用意できた")
            if status == preparing { status = "待機中" }
        } catch {
            log("日本語のモデルを用意できない: \(error.localizedDescription)")
            status = "音声認識を準備できませんでした。Wi-Fi につないで開き直してください（\(error.localizedDescription)）"
        }
    }

    /// koe-desk に送って文字起こしする
    private func upload(_ fileURL: URL, seconds: Double) async throws -> Transcript {
        guard let url = KoeSettings.transcribeURL() else { throw KoeError.noServer }
        // 返事を待つ時間は録音の長さに合わせる（1 時間の会議は文字起こしと議事録づくりで十数分かかることがある）
        // 下限 180 秒: PC が会議やファイルを処理中だと、短い音声も Whisper の順番待ちになる
        var req = URLRequest(url: url, timeoutInterval: max(180, 90 + seconds / 2))
        req.httpMethod = "POST"
        req.setValue("audio/mp4", forHTTPHeaderField: "Content-Type")
        let (body, resp) = try await URLSession.shared.upload(for: req, fromFile: fileURL)
        let http = resp as? HTTPURLResponse
        guard http?.statusCode == 200 else { throw KoeError.server(http?.statusCode ?? 0) }
        func header(_ name: String) -> String {
            (http?.value(forHTTPHeaderField: name) ?? "").removingPercentEncoding ?? ""
        }
        let mode = header("X-Koe-Mode")
        return (String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
                header("X-Koe-Note"), mode.isEmpty ? KoeSettings.modeName : mode, Int(header("X-Koe-Id")), header("X-Koe-Time"), nil)
    }

    // MARK: ライブアクティビティ（更新は待たない。OS 側が遅くても録音の操作を止めない）

    private func startActivity() throws {
        // 前の送信の表示が残っていれば使い回す（上書きすると古い表示が消えずに残る）
        if let a = activity, a.activityState == .active {
            updateActivity(phase: "standby", message: "待機中")
            return
        }
        activity = nil  // 利用者や OS がもう終わらせた表示は使い回さない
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
    /// 次の録音が始まっていれば、録音中の表示（停止ボタン）を残す
    func finishActivity(_ message: String) {
        if isRecording || uploads > 1 { return }  // ほかの送信が残っていれば、最後の送信が片付ける
        if keyboardStandby {
            updateActivity(phase: "standby", message: message)
        } else {
            endActivity(message)
        }
    }

    private func endActivity(_ message: String) {
        guard let a = activity else { return }
        activity = nil
        let state = KoeAttributes.ContentState(phase: "done", startedAt: startedAt, message: message)
        Task {
            await waitForIntents()  // ショートカットなどの実行中は終えない（AudioRecordingIntent はライブアクティビティが要る）
            await a.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now + 4))
        }
    }

    /// キーボードに「この録音の結果は来ない」と伝える。次の録音・送信が続いていれば、キーボードは待ち続ける
    private func postFailedIfLast() {
        guard !isRecording, uploads <= 1 else { return }
        KoeKeys.defaults.set(0, forKey: KoeKeys.pendingSince)
        KoeDarwin.post(KoeDarwin.failed)
    }

    func notify(title: String, body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
