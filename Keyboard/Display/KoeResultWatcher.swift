//
//  KoeResultWatcher.swift
//  koe: タブバーのマイク。本体が待機中なら画面を切り替えずに録音 / 停止を伝え、結果が届いたら入力欄に自動で入れる。
//  無料署名では App Group が付かず UserDefaults を共有できないので、合図は Darwin 通知、結果はクリップボードで受け取る
//  （App Group が付く署名なら、App Group の結果も使う）。クリップボードを読むのでフルアクセスが要る
//

import AzooKeyUtils
import Foundation
import KeyboardViews
import UIKit

/// 本体（KoeShared/KoeShared.swift の KoeKeys）と同じキー。キーボードは azooKey の SharedStore.userDefaults で読む
private enum KoeKeyboardKeys {
    static let result = "koe.lastResult"
    static let resultAt = "koe.lastResultAt"
    static let pendingSince = "koe.pendingSince"
    static let sessionAlive = "koe.sessionAlive"
}

/// 本体（KoeShared/KoeShared.swift の KoeDarwin）と同じ Darwin 通知の名前
private enum KoeKeyboardDarwin {
    static let toggle = "com.yasuya.koekb.toggle"
    static let aliveIdle = "com.yasuya.koekb.alive.idle"
    static let aliveRecording = "com.yasuya.koekb.alive.rec"
    static let ended = "com.yasuya.koekb.ended"
    static let result = "com.yasuya.koekb.result"
    static let resultMore = "com.yasuya.koekb.result.more"
    static let failed = "com.yasuya.koekb.failed"
}

/// Darwin 通知で知った本体の状態（このキーボードのプロセスの中だけ）
@MainActor private var koeLastAlive: Double = 0
@MainActor private var koeAppRecording = false
@MainActor private var koePasteboardCount = -1  // マイクを押したときのクリップボードの変更回数。変わっていれば本体が結果を入れた
@MainActor private weak var koeCurrent: KeyboardViewController?
@MainActor private var koeObserving = false
@MainActor private var koeWatchTask: Task<Void, Never>?
@MainActor private var koeStoppedAt: Double = 0  // 上の段で録音を止めた時刻（結果を待っている）

extension KeyboardViewController {
    private var koeDefaults: UserDefaults { SharedStore.userDefaults }

    /// マイク（azooKey://koe/record）を押したとき。この時刻より後に届いた結果を自動で入れる。
    /// 本体が待機中（2.5 秒以内に生存の合図あり）なら、本体を開かずに録音 / 停止を伝えて true を返す
    func koeHandleMic(scheme: String) -> Bool {
        guard scheme.lowercased().contains("koe/record") else { return false }
        let now = Date().timeIntervalSince1970
        // 2 回目（停止）のときに上書きしない: まだ結果が届いていない保留中の時刻があればそのまま
        let since = koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
        if since <= 0 || now - since > 600 {
            koeDefaults.set(now, forKey: KoeKeyboardKeys.pendingSince)
            koePasteboardCount = UIPasteboard.general.changeCount
        }
        let alive = max(koeLastAlive, koeDefaults.double(forKey: KoeKeyboardKeys.sessionAlive))
        guard now - alive < 2.5 else { return false }
        // 録音を始めるときにも、上の段で選んだモードを本体に渡し直す（URL の mode=）
        if let m = URLComponents(string: scheme)?.queryItems?.first(where: { $0.name == "mode" })?.value, !m.isEmpty {
            KoeKeyboardStore.sendMode(m)
        }
        let wasRecording = koeAppRecording
        if wasRecording { koeStoppedAt = now }
        koeAppRecording.toggle()  // 次の生存の合図で本当の状態に戻る
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(KoeKeyboardDarwin.toggle as CFString), nil, nil, true)
        // 画面が切り替わらないので、始めたか止めたかを振動で伝える（録音開始は強め）
        UIImpactFeedbackGenerator(style: wasRecording ? .light : .heavy).impactOccurred()
        return true
    }

    func koeStartWatching() {
        koeCurrent = self
        Self.koeObserveDarwin()
        Self.variableStates.koePanel = nil  // 開いたままキーボードを閉じた一覧は閉じておく
        Self.variableStates.koeMode = KoeKeyboardStore.currentMode()
        koeWatchTask?.cancel()
        // App Group が付く署名のときの経路（キーボードを開き直したときに、閉じていた間に届いた結果も入れる）
        koeWatchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.koeInsertIfArrived()
                self?.koeSyncBar()
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    /// 上の段のマイクの表示（録音中 / 文字起こし中）を、本体の生存の合図と結果待ちの印から決める
    private func koeSyncBar() {
        let now = Date().timeIntervalSince1970
        let alive = now - koeLastAlive < 2.5
        var since = koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
        let recording = alive && koeAppRecording
        if koeStoppedAt > 0, !recording {
            if since <= 0 {
                koeStoppedAt = 0  // 入れ終わった・失敗の合図が来た
            } else if UIPasteboard.general.changeCount != koePasteboardCount {
                // 予備: 結果の合図を取りこぼしても、本体がクリップボードに入れていれば入れる
                koeInsertFromResult(more: false)
            } else if now - koeStoppedAt > 60 {
                // 止めてから 60 秒たっても届かなければ待つのをやめる（「文字起こし中」が残り続けないように）
                koeDefaults.set(0, forKey: KoeKeyboardKeys.pendingSince)
                koeStoppedAt = 0
            }
            since = koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
        }
        let waiting = alive && since > 0 && now - since <= 600
        let vs = Self.variableStates
        if vs.koeNoFullAccess == hasFullAccess { vs.koeNoFullAccess = !hasFullAccess }
        if vs.koeRecording != recording { vs.koeRecording = recording }
        if vs.koeWaiting != waiting { vs.koeWaiting = waiting }
        if !recording, !KoeLevelMeter.shared.levels.isEmpty { KoeLevelMeter.shared.levels = [] }
    }

    func koeStopWatching() {
        koeWatchTask?.cancel()
        koeWatchTask = nil
        if koeCurrent === self { koeCurrent = nil }
    }

    /// Darwin 通知の受け取りを一度だけ登録する（コールバックは何も捕まえられないので、状態はファイル内の変数に置く）
    private static func koeObserveDarwin() {
        guard !koeObserving else { return }
        koeObserving = true
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        // 録音中の声の大きさ。中身を運べないので、0〜7 の段階を通知の名前の最後の数字で受け取る
        for n in 0..<8 {
            CFNotificationCenterAddObserver(center, nil, { _, _, name, _, _ in
                guard let raw = name?.rawValue as String?, let n = Int(raw.suffix(1)) else { return }
                Task { @MainActor in
                    let meter = KoeLevelMeter.shared
                    meter.levels = Array((meter.levels + [Double(n) / 7]).suffix(16))
                }
            }, "com.yasuya.koekb.level.\(n)" as CFString, nil, .deliverImmediately)
        }
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeLastAlive = Date().timeIntervalSince1970; koeAppRecording = false }
        }, KoeKeyboardDarwin.aliveIdle as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeLastAlive = Date().timeIntervalSince1970; koeAppRecording = true }
        }, KoeKeyboardDarwin.aliveRecording as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeLastAlive = 0; koeAppRecording = false }
        }, KoeKeyboardDarwin.ended as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeCurrent?.koeInsertFromResult(more: false) }
        }, KoeKeyboardDarwin.result as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeCurrent?.koeInsertFromResult(more: true) }
        }, KoeKeyboardDarwin.resultMore as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in
                SharedStore.userDefaults.set(0, forKey: KoeKeyboardKeys.pendingSince)
                koeStoppedAt = 0
            }
        }, KoeKeyboardDarwin.failed as CFString, nil, .deliverImmediately)
    }

    /// 本体から「結果を入れた」の合図。App Group の結果があればそれを、無ければクリップボードを入れる。
    /// more なら次の録音の結果も来るので、入れた後も待ち続ける
    private func koeInsertFromResult(more: Bool) {
        if koeInsertIfArrived(more: more) { return }
        let since = koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
        guard since > 0, Date().timeIntervalSince1970 - since <= 600,
              UIPasteboard.general.changeCount != koePasteboardCount,
              let text = UIPasteboard.general.string, !text.isEmpty else { return }
        koeInsert(text, more: more)
    }

    /// 入れて、待ちを終える（more なら、いま入れた分より後の結果を待ち続ける）
    private func koeInsert(_ text: String, more: Bool) {
        KoeKeyboardStore.remember(text)
        koeDefaults.set(more ? Date().timeIntervalSince1970 : 0, forKey: KoeKeyboardKeys.pendingSince)
        koePasteboardCount = UIPasteboard.general.changeCount
        if !more { koeStoppedAt = 0 }
        Self.action.registerAction(.input(text, simplyInsert: true), variableStates: Self.variableStates)
    }

    @discardableResult
    private func koeInsertIfArrived(more: Bool = false) -> Bool {
        let since = koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
        guard since > 0 else { return false }
        // 10 分以上前のマイクの結果待ちは捨てる（関係ない入力欄に突然入らないように）
        if Date().timeIntervalSince1970 - since > 600 {
            koeDefaults.set(0, forKey: KoeKeyboardKeys.pendingSince)
            return false
        }
        guard koeDefaults.double(forKey: KoeKeyboardKeys.resultAt) > since,
              let text = koeDefaults.string(forKey: KoeKeyboardKeys.result), !text.isEmpty else { return false }
        koeInsert(text, more: more)
        return true
    }
}
