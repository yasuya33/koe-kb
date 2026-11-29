//
//  KoeResultWatcher.swift
//  koe: タブバーのマイクで本体アプリを開いた後、本体が文字起こしの結果を App Group に書いたら、入力欄に自動で入れる
//

import AzooKeyUtils
import Foundation
import KeyboardViews
import UIKit

/// 本体（KoeShared/KoeShared.swift の KoeKeys）と同じキー。キーボードは azooKey の SharedStore.userDefaults（同じ App Group）で読む
private enum KoeKeyboardKeys {
    static let result = "koe.lastResult"
    static let resultAt = "koe.lastResultAt"
    static let pendingSince = "koe.pendingSince"
    static let recording = "koe.recording"
    static let sessionAlive = "koe.sessionAlive"
    static let toggleAt = "koe.toggleAt"
    static let toggleNotification = "com.yasuya.koekb.toggle"
}

@MainActor
private var koeWatchTask: Task<Void, Never>?

extension KeyboardViewController {
    private var koeDefaults: UserDefaults { SharedStore.userDefaults }

    /// マイク（azooKey://koe/record）を押したとき。この時刻より後に届いた結果を自動で入れる。
    /// 本体が待機中（3 秒以内に生存の印あり）なら、本体を開かずに録音 / 停止を伝えて true を返す
    func koeHandleMic(scheme: String) -> Bool {
        guard scheme.lowercased().contains("koe/record") else { return false }
        let now = Date().timeIntervalSince1970
        // 2 回目（停止）のときに上書きしない: まだ結果が届いていない保留中の時刻があればそのまま
        if koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince) <= 0 {
            koeDefaults.set(now, forKey: KoeKeyboardKeys.pendingSince)
        }
        guard now - koeDefaults.double(forKey: KoeKeyboardKeys.sessionAlive) < 3 else { return false }
        let wasRecording = koeDefaults.bool(forKey: KoeKeyboardKeys.recording)
        koeDefaults.set(now, forKey: KoeKeyboardKeys.toggleAt)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(KoeKeyboardKeys.toggleNotification as CFString), nil, nil, true)
        // 画面が切り替わらないので、始めたか止めたかを振動で伝える（録音開始は強め）
        UIImpactFeedbackGenerator(style: wasRecording ? .light : .heavy).impactOccurred()
        return true
    }

    func koeStartWatching() {
        koeWatchTask?.cancel()
        koeWatchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.koeInsertIfArrived()
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    func koeStopWatching() {
        koeWatchTask?.cancel()
        koeWatchTask = nil
    }

    private func koeInsertIfArrived() {
        let since = koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
        guard since > 0 else { return }
        // 10 分以上前のマイクの結果待ちは捨てる（関係ない入力欄に突然入らないように）
        if Date().timeIntervalSince1970 - since > 600 {
            koeDefaults.set(0, forKey: KoeKeyboardKeys.pendingSince)
            return
        }
        guard koeDefaults.double(forKey: KoeKeyboardKeys.resultAt) > since,
              let text = koeDefaults.string(forKey: KoeKeyboardKeys.result), !text.isEmpty else { return }
        koeDefaults.set(0, forKey: KoeKeyboardKeys.pendingSince)
        Self.action.registerAction(.input(text, simplyInsert: true), variableStates: Self.variableStates)
    }
}
