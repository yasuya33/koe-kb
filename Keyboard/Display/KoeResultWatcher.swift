//
//  KoeResultWatcher.swift
//  KoeStyle: 上の段の録音ボタン。本体が待機中なら画面を切り替えずに録音 / 停止を伝え、結果が届いたら入力欄に自動で入れる。
//  無料署名では App Group が無く、待機中（バックグラウンド）の本体はクリップボードにも書けない（iOS 15 以降、前面でないと書けない）。
//  そこで、本体が同じ iPhone の中だけで開く窓口（127.0.0.1、MainApp/Features/Koe/KoeLocalServer.swift）へ結果を取りに行く。
//  合図は Darwin 通知。窓口の合言葉はキーボードが作って本体に渡す（KoeKeyboardStore.sendToken）。ネットワークを使うのでフルアクセスが要る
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
    static let resultMore = "koe.lastResultMore"  // result の後も次の結果が続く
    static let toggleSeq = "koe.toggleSeq"  // ストア版: 録音 / 停止を押した回数（本体は増えた分だけ動く）
    static let level = "koe.level"        // ストア版: 録音中の声の大きさ（0〜7）
    static let fullAccess = "koe.keyboardFullAccess"  // フルアクセスありで開かれたことがある（本体のキーボード設定ガイドが読む）
    static let openReqAt = "koe.openReqAt"  // ストア版: このキーボードがマイクで本体を開いた時刻（本体はこれが新しいときだけ URL で録音を始める）
}

/// 本体（KoeShared/KoeShared.swift の KoeDarwin）と同じ Darwin 通知の名前（頭は App Group の ID から作る。個人版は com.yasuya.koekb）
private enum KoeKeyboardDarwin {
    static let prefix = KoeKeyboardStore.darwinPrefix
    static let toggle = prefix + ".toggle"
    static let aliveIdle = prefix + ".alive.idle"
    static let aliveRecording = prefix + ".alive.rec"
    static let aliveBusy = prefix + ".alive.busy"
    static let ended = prefix + ".ended"
    static let result = prefix + ".result"
    static let resultMore = prefix + ".result.more"
    static let failed = prefix + ".failed"
    static let levelChanged = prefix + ".level"  // ストア版（個人版は .level.<0-7>）
}

/// Darwin 通知で知った本体の状態（このキーボードのプロセスの中だけ）
@MainActor private var koeLastAlive: Double = 0
@MainActor private var koeAppRecording = false
@MainActor private var koeAppBusy = false          // 本体が送信中（PC の文字起こしを待っている）
@MainActor private var koeLastBusy: Double = 0
@MainActor private var koeLastInsertedAt: Double = 0  // 入れた結果の時刻（同じ結果を二度入れない）
@MainActor private var koeFetching = false
@MainActor private var koeLastPoll: Double = 0
@MainActor private var koeStoppedAt: Double = 0     // 上の段で録音を止めた時刻（結果を待っている）
@MainActor private weak var koeCurrent: KeyboardViewController?
@MainActor private weak var koeWatchOwner: KeyboardViewController?
@MainActor private var koeObserving = false
@MainActor private var koeWatchTask: Task<Void, Never>?

extension KeyboardViewController {
    private var koeDefaults: UserDefaults { SharedStore.userDefaults }

    /// 録音ボタン（azooKey://koe/record）を押したとき。この時刻より後に届いた結果を自動で入れる。
    /// 本体が待機中（2.5 秒以内に生存の合図あり）なら、本体を開かずに録音 / 停止を伝えて true を返す
    func koeHandleMic(scheme: String) -> Bool {
        guard scheme.lowercased().contains("koe/record") else { return false }
        // M4: フルアクセスが無いと本体を開けず（iOS 26 から）、結果も入力欄に入れられない。開こうとせずに案内だけ出す（日本語入力はそのまま使える）
        guard hasFullAccess else {
            Self.variableStates.koePanel = .notice(
                title: "声で入力するにはフルアクセスが必要です",
                text: "声の入力では、KoeStyle を開いて録音し、文字起こしの結果をこのキーボードで入力欄に入れます。そのためにキーボードの「フルアクセス」が必要です。\n\n設定 → 一般 → キーボード → キーボード → KoeStyle →「フルアクセスを許可」をオンにしてください。\n\nフルアクセスが無くても、日本語・英語の入力はそのまま使えます。"
            )
            return true
        }
        let now = Date().timeIntervalSince1970
        // 2 回目（停止）のときに上書きしない: まだ結果が届いていない保留中の時刻があればそのまま
        let since = koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
        if since <= 0 || now - since > 600 {
            koeDefaults.set(now, forKey: KoeKeyboardKeys.pendingSince)
        }
        KoeKeyboardStore.sendToken()  // 窓口の合言葉を本体に渡しておく
        let alive = max(koeLastAlive, koeDefaults.double(forKey: KoeKeyboardKeys.sessionAlive))
        guard now - alive < 2.5 else {
            // 本体を URL で開く。本体は、この時刻が新しいときだけ録音を始める（ほかのアプリやウェブのリンクから録音させない）
            koeDefaults.set(now, forKey: KoeKeyboardKeys.openReqAt)
            return false
        }
        // 録音を始めるときにも、上の段で選んだモードを本体に渡し直す（URL の mode=）
        if let m = URLComponents(string: scheme)?.queryItems?.first(where: { $0.name == "mode" })?.value, !m.isEmpty {
            KoeKeyboardStore.sendMode(m)
        }
        let wasRecording = koeAppRecording
        if wasRecording { koeStoppedAt = now }
        koeAppRecording.toggle()  // 次の生存の合図で本当の状態に戻る
        #if KOE_STORE
        // 本体は合図だけでは動かず、この回数が増えたかを確かめる
        koeDefaults.set(koeDefaults.integer(forKey: KoeKeyboardKeys.toggleSeq) + 1, forKey: KoeKeyboardKeys.toggleSeq)
        #endif
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName(KoeKeyboardDarwin.toggle as CFString), nil, nil, true)
        // 画面が切り替わらないので、始めたか止めたかを振動で伝える（録音開始は強め）
        UIImpactFeedbackGenerator(style: wasRecording ? .light : .heavy).impactOccurred()
        return true
    }

    func koeStartWatching() {
        #if KOE_STORE
        // ストア版: 窓口（ループバック）と合言葉を使わず、App Group で受け渡す（パッケージ側はこの値で分ける）
        KoeKeyboardStore.groupDefaults = koeDefaults
        #endif
        koeCurrent = self
        koeWatchOwner = self
        // 本体のキーボード設定ガイドに「フルアクセス済み」を伝える（フルアクセスが無いと App Group に書けないので、ありのときだけ書く）
        if hasFullAccess, !koeDefaults.bool(forKey: KoeKeyboardKeys.fullAccess) {
            koeDefaults.set(true, forKey: KoeKeyboardKeys.fullAccess)
        }
        Self.koeObserveDarwin()
        let vs = Self.variableStates
        vs.koePanel = nil  // 開いたままキーボードを閉じた一覧は閉じておく
        vs.koeMode = KoeKeyboardStore.currentMode()
        KoeKeyboardStore.sendToken()
        // 窓口から最新のモード一覧・履歴を取っておく（本体が動いていなければ、前に取った分のまま）
        Task { @MainActor in
            if await KoeKeyboardStore.refresh() { vs.koeMode = KoeKeyboardStore.currentMode() }
        }
        koeWatchTask?.cancel()
        koeWatchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.koeInsertIfArrived()
                self?.koeSyncBar()
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }

    func koeStopWatching() {
        if koeCurrent === self { koeCurrent = nil }
        // 別の画面が見張りを引き継いでいたら止めない（azooKey は画面を作り直すことがある）
        guard koeWatchOwner === self else { return }
        koeWatchOwner = nil
        koeWatchTask?.cancel()
        koeWatchTask = nil
    }

    /// 上の段の表示（録音中 / 文字起こし中）を決める。止めた後は、本体の送信が終わったら結果を取りに行く
    private func koeSyncBar() {
        let now = Date().timeIntervalSince1970
        let alive = now - koeLastAlive < 2.5
        let recording = alive && koeAppRecording
        var since = koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
        if koeStoppedAt > 0, !recording {
            if since <= 0 {
                koeStoppedAt = 0  // 入れ終わった・失敗の合図が来た
            } else if !(alive && koeAppBusy) {
                // 送信が終わっていれば、結果の合図を取りこぼしていても窓口へ取りに行く（1 秒おき）
                if now - koeLastPoll > 1 {
                    koeLastPoll = now
                    koeFetchAndInsert(more: false)
                }
                // 送信が終わって 10 秒たっても入らなければ待つのをやめる（「文字起こし中」が残り続けないように）
                if now - max(koeStoppedAt, koeLastBusy) > 10 {
                    koeDefaults.set(0, forKey: KoeKeyboardKeys.pendingSince)
                    koeStoppedAt = 0
                }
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

    /// Darwin 通知の受け取りを一度だけ登録する（コールバックは何も捕まえられないので、状態はファイル内の変数に置く）
    private static func koeObserveDarwin() {
        guard !koeObserving else { return }
        koeObserving = true
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        #if KOE_STORE
        // 録音中の声の大きさ。ストア版は値を App Group から読む（通知は合図だけ）
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in
                let n = SharedStore.userDefaults.integer(forKey: KoeKeyboardKeys.level)
                let meter = KoeLevelMeter.shared
                meter.levels = Array((meter.levels + [Double(n) / 7]).suffix(16))
            }
        }, KoeKeyboardDarwin.levelChanged as CFString, nil, .deliverImmediately)
        #else
        // 録音中の声の大きさ。中身を運べないので、0〜7 の段階を通知の名前の最後の数字で受け取る
        for n in 0..<8 {
            CFNotificationCenterAddObserver(center, nil, { _, _, name, _, _ in
                guard let raw = name?.rawValue as String?, let n = Int(raw.suffix(1)) else { return }
                Task { @MainActor in
                    let meter = KoeLevelMeter.shared
                    meter.levels = Array((meter.levels + [Double(n) / 7]).suffix(16))
                }
            }, "\(KoeKeyboardDarwin.prefix).level.\(n)" as CFString, nil, .deliverImmediately)
        }
        #endif
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeLastAlive = Date().timeIntervalSince1970; koeAppRecording = false; koeAppBusy = false }
        }, KoeKeyboardDarwin.aliveIdle as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeLastAlive = Date().timeIntervalSince1970; koeAppRecording = true; koeAppBusy = false }
        }, KoeKeyboardDarwin.aliveRecording as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in
                let now = Date().timeIntervalSince1970
                koeLastAlive = now
                koeLastBusy = now
                koeAppRecording = false
                koeAppBusy = true
            }
        }, KoeKeyboardDarwin.aliveBusy as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeLastAlive = 0; koeAppRecording = false; koeAppBusy = false }
        }, KoeKeyboardDarwin.ended as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeCurrent?.koeFetchAndInsert(more: false) }
        }, KoeKeyboardDarwin.result as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in koeCurrent?.koeFetchAndInsert(more: true) }
        }, KoeKeyboardDarwin.resultMore as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            Task { @MainActor in
                SharedStore.userDefaults.set(0, forKey: KoeKeyboardKeys.pendingSince)
                koeStoppedAt = 0
            }
        }, KoeKeyboardDarwin.failed as CFString, nil, .deliverImmediately)
    }

    /// 本体の窓口から結果を取ってきて入れる。待っている結果（マイクを押した後の時刻のもの）だけを入れる
    private func koeFetchAndInsert(more: Bool) {
        guard !koeFetching else { return }
        koeFetching = true
        Task { @MainActor [weak self] in
            defer { koeFetching = false }
            let result = await KoeKeyboardStore.fetchResult()
            let since = SharedStore.userDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
            guard let self, let r = result, since > 0, r.at > since, r.at > koeLastInsertedAt, !r.text.isEmpty else { return }
            self.koeInsert(r.text, more: more, at: r.at)
        }
    }

    /// 入れて、待ちを終える（more なら、いま入れた分より後の結果を待ち続ける）
    private func koeInsert(_ text: String, more: Bool, at: Double) {
        koeLastInsertedAt = max(koeLastInsertedAt, at)
        KoeKeyboardStore.remember(text)
        koeDefaults.set(more ? Date().timeIntervalSince1970 : 0, forKey: KoeKeyboardKeys.pendingSince)
        if !more { koeStoppedAt = 0 }
        Self.action.registerAction(.input(text, simplyInsert: true), variableStates: Self.variableStates)
        koeSyncBar()
    }

    /// App Group が付く署名のときの経路（キーボードを開き直したときに、閉じていた間に届いた結果も入れる）
    @discardableResult
    private func koeInsertIfArrived(more: Bool = false) -> Bool {
        let since = koeDefaults.double(forKey: KoeKeyboardKeys.pendingSince)
        guard since > 0 else { return false }
        // 10 分以上前のマイクの結果待ちは捨てる（関係ない入力欄に突然入らないように）
        if Date().timeIntervalSince1970 - since > 600 {
            koeDefaults.set(0, forKey: KoeKeyboardKeys.pendingSince)
            return false
        }
        let at = koeDefaults.double(forKey: KoeKeyboardKeys.resultAt)
        guard at > since, at > koeLastInsertedAt,
              let text = koeDefaults.string(forKey: KoeKeyboardKeys.result), !text.isEmpty else { return false }
        // 本体が「続きがある」と書いていれば待ち続ける（合図 resultMore より先にこの見回りで入れても、次の結果を取りこぼさない）
        koeInsert(text, more: more || koeDefaults.bool(forKey: KoeKeyboardKeys.resultMore), at: at)
        return true
    }
}
