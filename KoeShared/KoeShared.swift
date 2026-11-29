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
    static let appGroup = "group.com.yasuya.koekb"
    static let result = "koe.lastResult"          // 最後の結果（整形後）
    static let resultAt = "koe.lastResultAt"      // その時刻（1970 年からの秒）
    static let recording = "koe.recording"        // 本体が録音中か
    static let sessionAlive = "koe.sessionAlive"  // 待機中の本体が 1 秒ごとに書く時刻（App Group があるときの補助）
    static let sessionMinutes = "koe.sessionMinutes" // 何分使わなければ待機を終えるか（0 ならオフにしない）
    static let standbyWanted = "koe.standbyWanted"   // 「キーボードから直接録音」をオンにしているか（アプリを開いたら待機を始め直す）
    static let appearance = "koe.appearance"         // 見た目: system / light / dark
    static let pendingSince = "koe.pendingSince"  // キーボードのマイクを押した時刻
    static let server = "koe.server"              // https://<PC>.ts.net
    static let key = "koe.key"
    static let mode = "koe.mode"
    static let modeName = "koe.modeName"
    static let modes = "koe.modes"                   // 最後に koe-desk から取れたモード一覧（キーボードに渡す）
    static let modeAt = "koe.modeAt"                 // 本体でモードが最後に変わった時刻（キーボードに渡す）
    static let keyboardToken = "koe.keyboardToken"   // キーボード用の窓口の合言葉（キーボードが作って渡してくる）

    nonisolated(unsafe) static let defaults: UserDefaults = UserDefaults(suiteName: appGroup) ?? .standard

    static var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
    }
}

/// 本体とキーボードの合図（Darwin 通知）。App Group が付かない無料署名でもプロセスをまたいで届く。
/// キーボードの Keyboard/Display/KoeResultWatcher.swift にも同じ名前がある
enum KoeDarwin {
    static let toggle = "com.yasuya.koekb.toggle"                // キーボード → 本体: 録音 / 停止
    static let aliveIdle = "com.yasuya.koekb.alive.idle"         // 本体 → キーボード: 待機中（0.5 秒ごと）
    static let aliveRecording = "com.yasuya.koekb.alive.rec"     // 本体 → キーボード: 録音中（0.5 秒ごと）
    static let aliveBusy = "com.yasuya.koekb.alive.busy"         // 本体 → キーボード: 送信中（PC の文字起こしを待っている。0.5 秒ごと）
    static let ended = "com.yasuya.koekb.ended"                  // 本体 → キーボード: 待機を終えた
    static let result = "com.yasuya.koekb.result"                // 本体 → キーボード: 結果をクリップボードに入れた
    static let resultMore = "com.yasuya.koekb.result.more"       // 同上。ただし次の録音・送信が続いているので、入れた後も待ち続ける
    static let failed = "com.yasuya.koekb.failed"                // 本体 → キーボード: 失敗（入力しない）
    static let modePrefix = "com.yasuya.koekb.mode."             // キーボード → 本体: モードを選んだ（名前の後ろがモードの ID）

    /// 本体 → キーボード: 録音中の声の大きさ（0〜7。中身を運べないので名前で段階を伝える。0.1 秒ごと）
    static func level(_ n: Int) -> String { "com.yasuya.koekb.level.\(n)" }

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
    static let description = IntentDescription("録音を止めて、PC で文字起こしします。")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if KOE_APP
        KoeRecorder.shared.stop()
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
        KoeRecorder.shared.endSession()
        #endif
        return .result()
    }
}
