//
//  KoeShared.swift
//  koe: 本体アプリと Dynamic Island 表示（KoeWidget）で共有するもの
//

import ActivityKit
import AppIntents
import Foundation

/// 本体・キーボード・ウィジェットで共有する値（App Group の UserDefaults 経由）。
/// キーボード側は azooKey の SharedStore.userDefaults（同じ App Group）で同じキーを読む
enum KoeKeys {
    /// 個人版とストア版で違うので、Info.plist の KoeAppGroup（ビルド設定 KOE_APP_GROUP）から読む（キーボード側は KoeKeyboardStore.appGroup）
    static let appGroup: String = {
        let g = Bundle.main.object(forInfoDictionaryKey: "KoeAppGroup") as? String ?? ""
        return g.isEmpty ? "group.com.yasuya.koekb" : g
    }()
    static let result = "koe.lastResult"          // 最後の結果（整形後）
    static let resultAt = "koe.lastResultAt"      // その時刻（1970 年からの秒）
    static let recording = "koe.recording"        // 本体が録音中か
    static let sessionAlive = "koe.sessionAlive"  // 待機中の本体が 1 秒ごとに書く時刻（App Group があるときの補助）
    static let appearance = "koe.appearance"         // 見た目: system / light / dark
    static let pendingSince = "koe.pendingSince"  // キーボードのマイクを押した時刻
    static let server = "koe.server"              // https://<PC>.ts.net
    static let key = "koe.key"
    static let localModel = "koe.localModel"      // 整形・議事録に使う高性能モデル（Hugging Face の ID）。無ければ Apple の言語モデル
    static let engine = "koe.engine"              // 文字起こしの場所: device（端末内）/ cloud（クラウド）/ pc（自宅 PC）。無ければ KoeSettings.place が決める
    static let mode = "koe.mode"
    static let standbyMinutes = "koe.standbyMinutes"  // 何もしない時間がこれだけ続いたら待機を終える（分。無ければ 10）
    static let keyboardUsed = "koe.keyboardUsed"  // キーボードから録音したことがあるか（あれば、アプリを開いたときに待機を始める）
    static let modeName = "koe.modeName"
    static let modes = "koe.modes"                   // 選べるモードの一覧（koe-desk から最後に取れたもの、またはこの iPhone の 2 つ。キーボードに渡す）
    static let modeAt = "koe.modeAt"                 // 本体でモードが最後に変わった時刻（キーボードに渡す）
    static let keyboardToken = "koe.keyboardToken"   // キーボード用の窓口の合言葉（キーボードが作って渡してくる）
    // ストア版の受け渡し（App Group）。キーボード側（KoeResultWatcher.swift・KoeBar.swift）にも同じ名前がある
    static let toggleSeq = "koe.toggleSeq"               // キーボード → 本体: 録音 / 停止を押した回数（本体は増えた分だけ切り替える）
    static let resultMore = "koe.lastResultMore"         // 本体 → キーボード: result の後も次の結果が続く（App Group の見回りでも続きを待てるように）
    static let keyboardModeReq = "koe.keyboardModeReq"   // キーボード → 本体: 選んだモードの ID
    static let keyboardModeReqAt = "koe.keyboardModeReqAt"
    static let level = "koe.level"                       // 本体 → キーボード: 録音中の声の大きさ（0〜7）
    static let openReqAt = "koe.openReqAt"               // キーボード → 本体: マイクで本体を開いた時刻（ストア版は、これが新しいときだけ URL で録音する）
    static let keyboardFullAccess = "koe.keyboardFullAccess"  // キーボード → 本体: フルアクセスありで開かれたことがある（ホームのキーボード設定ガイドが読む）
    static let handoffResult = "koe/result"              // 本体 → キーボード: キーボードから録った最後の結果（JSON）
    static let handoffShared = "koe/shared"              // 本体 → キーボード: 履歴・モード一覧・いまのモード（JSON）

    nonisolated(unsafe) static let defaults: UserDefaults = UserDefaults(suiteName: appGroup) ?? .standard

    static var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
    }
}

/// 本体とキーボードの合図（Darwin 通知）。App Group が付かない無料署名でもプロセスをまたいで届く。
/// キーボードの Keyboard/Display/KoeResultWatcher.swift にも同じ名前がある。
/// 名前の頭は App Group の ID から作る（個人版は com.yasuya.koekb）。個人版とストア版を同じ iPhone に入れても混線しない
enum KoeDarwin {
    static let prefix = KoeKeys.appGroup.hasPrefix("group.") ? String(KoeKeys.appGroup.dropFirst(6)) : KoeKeys.appGroup
    static let toggle = prefix + ".toggle"                // キーボード → 本体: 録音 / 停止
    static let aliveIdle = prefix + ".alive.idle"         // 本体 → キーボード: 待機中（0.5 秒ごと）
    static let aliveRecording = prefix + ".alive.rec"     // 本体 → キーボード: 録音中（0.5 秒ごと）
    static let aliveBusy = prefix + ".alive.busy"         // 本体 → キーボード: 送信中（PC の文字起こしを待っている。0.5 秒ごと）
    static let ended = prefix + ".ended"                  // 本体 → キーボード: 待機を終えた
    static let result = prefix + ".result"                // 本体 → キーボード: 結果をクリップボードに入れた
    static let resultMore = prefix + ".result.more"       // 同上。ただし次の録音・送信が続いているので、入れた後も待ち続ける
    static let failed = prefix + ".failed"                // 本体 → キーボード: 失敗（入力しない）
    static let modePrefix = prefix + ".mode."             // キーボード → 本体: モードを選んだ（名前の後ろがモードの ID。個人版）
    static let modeChanged = prefix + ".modeChanged"      // キーボード → 本体: モードを選んだ（ID は App Group の KoeKeys.keyboardModeReq。ストア版）
    static let levelChanged = prefix + ".level"           // 本体 → キーボード: 声の大きさが変わった（値は App Group の KoeKeys.level。ストア版）

    /// 本体 → キーボード: 録音中の声の大きさ（0〜7。中身を運べないので名前で段階を伝える。0.1 秒ごと。個人版）
    static func level(_ n: Int) -> String { "\(prefix).level.\(n)" }

    static func post(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(name as CFString), nil, nil, true)
    }
}

/// 録音中に Dynamic Island とロック画面に出すライブアクティビティ
struct KoeAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        var phase: String      // standby / recording / processing / done
        var startedAt: Date
        var message: String
    }
    var modeName: String
}

/// ライブアクティビティの停止ボタン。perform は本体アプリの中で動く（ウィジェット側では何もしない）
struct KoeStopRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "録音を止める"
    static let description = IntentDescription("録音を止めて、文字起こしします。")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if KOE_APP
        await KoeRecorder.shared.runIntent { KoeRecorder.shared.stop() }
        #endif
        return .result()
    }
}

/// ライブアクティビティの「終了」ボタン: 待機をやめてマイクを閉じる
struct KoeEndSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "待機を終える"
    static let description = IntentDescription("キーボードから録音するための待機をやめて、マイクを閉じます。")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if KOE_APP
        await KoeRecorder.shared.runIntent { KoeRecorder.shared.endSession() }
        #endif
        return .result()
    }
}

/// 背面タップ・アクションボタン・ショートカットから。1 回目で録音開始、2 回目で停止して送信。
/// AudioRecordingIntent なので、アプリを開かずにバックグラウンドで録音を始められる（ライブアクティビティが必須）
struct KoeToggleRecordingIntent: AudioRecordingIntent {
    static let title: LocalizedStringResource = "KoeStyle で録音 / 停止"
    static let description = IntentDescription("1 回目で録音を始め、もう一度で止めて文字起こしし、結果をクリップボードに入れます。")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if KOE_APP
        KoeLaunchGuide.markUsed()  // 設定の案内で「ためしてみる」を済みにする
        await KoeRecorder.shared.runIntent { await KoeRecorder.shared.toggle() }
        #endif
        return .result()
    }
}

/// コントロールセンターのボタン用。中身は KoeToggleRecordingIntent と同じ。
/// LiveActivityIntent も付けると、perform がウィジェット側ではなく本体アプリの中で動く（録音は本体でしかできない）
struct KoeControlRecordingIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "録音 / 停止（コントロール）"
    static let isDiscoverable = false  // ショートカットの一覧に同じものを 2 つ出さない

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = try await KoeToggleRecordingIntent().perform()
        return .result()
    }
}
