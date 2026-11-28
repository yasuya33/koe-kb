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
    static let stopRequested = "koe.stopRequested" // キーボードからの「停止」
    static let pendingSince = "koe.pendingSince"  // キーボードのマイクを押した時刻
    static let server = "koe.server"              // https://<PC>.ts.net
    static let key = "koe.key"
    static let mode = "koe.mode"
    static let modeName = "koe.modeName"

    nonisolated(unsafe) static let defaults: UserDefaults = UserDefaults(suiteName: appGroup) ?? .standard

    static var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
    }
}

/// 録音中に Dynamic Island とロック画面に出すライブアクティビティ
struct KoeAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        var phase: String      // recording / processing / done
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
        await KoeRecorder.shared.stop()
        #endif
        return .result()
    }
}
