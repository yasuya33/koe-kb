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
}

@MainActor
private var koeWatchTask: Task<Void, Never>?

extension KeyboardViewController {
    private var koeDefaults: UserDefaults { SharedStore.userDefaults }

    /// マイク（azooKey://koe/record）で本体を開く直前に呼ぶ。この時刻より後に届いた結果を自動で入れる
    func koeWillOpenApp(scheme: String) {
        guard scheme.lowercased().contains("koe/record") else { return }
        // 2 回目（停止）のときに上書きしない: まだ結果が届いていない保留中の時刻があればそのまま
        if koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince) <= 0 {
            koeDefaults.set(Date().timeIntervalSince1970, forKey: KoeKeyboardKeys.pendingSince)
        }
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
