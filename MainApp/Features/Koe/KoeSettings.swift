//
//  KoeSettings.swift
//  koe: 文字起こしの場所（この iPhone / 自宅 PC の koe-desk）の設定。PC はショートカット用 URL（…/transcribe?k=鍵&mode=…）を貼るだけで埋まる
//

import AppIntents
import Foundation
import UIKit

enum KoeSettings {
    static var server: String? { KoeKeys.defaults.string(forKey: KoeKeys.server) }
    static var key: String? { KoeKeys.defaults.string(forKey: KoeKeys.key) }
    static var mode: String { KoeKeys.defaults.string(forKey: KoeKeys.mode) ?? "auto" }
    static var modeName: String { KoeKeys.defaults.string(forKey: KoeKeys.modeName) ?? "おまかせ" }
    /// 待機（キーボード用にマイクを開いて待つ）を、何もしない時間が何分続いたら終えるか（App Store の 2.5.4: 使っていないときにマイクを開けたままにしない）
    static var standbyMinutes: Int {
        get { let v = KoeKeys.defaults.integer(forKey: KoeKeys.standbyMinutes); return v > 0 ? v : 10 }
        set { KoeKeys.defaults.set(newValue, forKey: KoeKeys.standbyMinutes) }
    }

    /// 自宅 PC の URL を設定してあるか
    static var hasServer: Bool { server != nil && key != nil }
    /// そのまま録音できるか（この iPhone で文字起こしするなら設定は要らない）
    static var isConfigured: Bool { usesDevice || hasServer }
    /// この iPhone の中で文字起こしできるか（iOS 26 から）
    static var deviceAvailable: Bool {
        if #available(iOS 26, *) { return true }
        return false
    }
    /// 文字起こしの場所: device（端末内）/ cloud（クラウド。個人版）/ pc（自宅 PC。個人版）。
    /// 選んでいなければ、PC の URL があれば PC、無ければ端末内
    static var place: String {
        get {
            #if KOE_STORE
            return "device"  // ストア版は自宅 PC を使わない（端末内と、将来のクラウド）
            #else
            guard deviceAvailable else { return "pc" }
            return KoeKeys.defaults.string(forKey: KoeKeys.engine) ?? (hasServer ? "pc" : "device")
            #endif
        }
        set { KoeKeys.defaults.set(newValue, forKey: KoeKeys.engine) }
    }
    /// この iPhone の流れ（端末内の文字起こしと整形）を使うか（false なら自宅 PC）。クラウドもこの流れの中で文字起こしと整形だけをクラウドに頼む
    static var usesDevice: Bool { deviceAvailable && place != "pc" }
    #if KOE_STORE
    /// クラウドで文字起こしするか（ストア版: サブスクが有効で、設定でオフにしていないとき）
    static var usesCloud: Bool { usesDevice && cloudOn && cloudReady }
    /// クラウドで文字起こしするか。OpenAI に送ることに同意して、オンにしたときだけ true（App Store の 5.1.2(i): 外部の AI に送る前に同意を取る）
    static var cloudOn: Bool {
        get { KoeKeys.defaults.bool(forKey: "koe.cloudOn") }
        set { KoeKeys.defaults.set(newValue, forKey: "koe.cloudOn") }
    }
    /// クラウドのプランを使える（中継があり、サブスクが有効）
    static var cloudReady: Bool { KoeCloud.configured && KoeSubscription.cachedActive }
    /// 整形・要約（おまかせ・箇条書き・要約・議事録・メール）をクラウドでするか。文字起こしとは別に選べる。
    /// クラウドのプランでは標準でクラウド（OpenAI に送ることに同意したあと）。設定で「この iPhone の中」に戻せる
    static var usesCloudAI: Bool { usesDevice && cloudReady && cloudConsent && cloudAI }
    /// 整形・要約にクラウドを選んでいるか（選んでいなければ true = プランの標準）
    static var cloudAI: Bool {
        get { KoeKeys.defaults.object(forKey: "koe.cloudAI") as? Bool ?? true }
        set { KoeKeys.defaults.set(newValue, forKey: "koe.cloudAI") }
    }
    /// OpenAI に送ることに同意したか。前にクラウドの文字起こしをオンにした人は同意済み
    static var cloudConsent: Bool {
        get { KoeKeys.defaults.bool(forKey: "koe.cloudConsent") || cloudOn }
        set { KoeKeys.defaults.set(newValue, forKey: "koe.cloudConsent") }
    }
    #else
    /// クラウドで文字起こし・整形するか（個人版。接続先を設定してあるときだけ）
    static var usesCloud: Bool { usesDevice && place == "cloud" && KoeCloud.configured }
    /// 整形・要約をクラウドでするか（個人版は文字起こしと同じ）
    static var usesCloudAI: Bool { usesCloud }
    #endif
    /// 見た目: system（端末に合わせる）/ light / dark
    static var appearance: String {
        get { KoeKeys.defaults.string(forKey: KoeKeys.appearance) ?? "system" }
        set { KoeKeys.defaults.set(newValue, forKey: KoeKeys.appearance) }
    }

    /// 見た目をアプリ全体（シートも含む）に反映する。
    /// preferredColorScheme(nil) では端末の設定に戻らないことがあるので、ウインドウに直接設定する
    @MainActor static func applyAppearance() {
        let style: UIUserInterfaceStyle = switch appearance {
        case "light": .light
        case "dark": .dark
        default: .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
            for window in (scene as? UIWindowScene)?.windows ?? [] {
                window.overrideUserInterfaceStyle = style
            }
        }
    }

    /// 貼られた URL から送り先と鍵を取り出す。読めなければ false
    static func save(pasted: String) -> Bool {
        let s = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let c = URLComponents(string: s), let scheme = c.scheme, let host = c.host,
              let k = c.queryItems?.first(where: { $0.name == "k" })?.value, !k.isEmpty else { return false }
        var base = "\(scheme)://\(host)"
        if let p = c.port { base += ":\(p)" }
        let d = KoeKeys.defaults
        d.set(base, forKey: KoeKeys.server)
        d.set(k, forKey: KoeKeys.key)
        if let m = c.queryItems?.first(where: { $0.name == "mode" })?.value, !m.isEmpty {
            d.set(m, forKey: KoeKeys.mode)
        }
        return true
    }

    @MainActor static func setMode(id: String, name: String) {
        KoeKeys.defaults.set(id, forKey: KoeKeys.mode)
        KoeKeys.defaults.set(name, forKey: KoeKeys.modeName)
        KoeKeys.defaults.set(Date().timeIntervalSince1970, forKey: KoeKeys.modeAt)
        KoeLocalServer.shared.publishShared()  // ストア版: キーボードに App Group で渡す（個人版は何もしない）
    }

    static func transcribeURL() -> URL? {
        guard let base = server, let k = key else { return nil }
        var c = URLComponents(string: base + "/transcribe")
        c?.queryItems = [.init(name: "k", value: k), .init(name: "mode", value: mode), .init(name: "plain", value: "1")]
        return c?.url
    }

    /// 録音を始めたことを PC に知らせ、整形 AI を先に読み込ませる（待たない。失敗しても録音には関係ない）
    static func warm() {
        guard !usesDevice, mode != "raw", let base = server, let k = key, var c = URLComponents(string: base + "/warm") else { return }
        c.queryItems = [.init(name: "k", value: k)]
        guard let url = c.url else { return }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "POST"
        Task { [req] in _ = try? await URLSession.shared.data(for: req) }
    }

    /// 履歴の原文（koe-desk に残っている）を別のモードで書き直す。議事録にするなど（Tailscale 経由のときだけ）
    static func reformat(id: Int, mode: String) async throws -> (text: String, mode: String) {
        guard let base = server, let k = key, let url = URL(string: base + "/app/api/reformat") else { throw KoeError.noServer }
        var req = URLRequest(url: url, timeoutInterval: 900)  // 長い会議の議事録は数分かかる
        req.httpMethod = "POST"
        req.setValue(k, forHTTPHeaderField: "X-Koe-Key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct Body: Encodable { let id: Int; let mode: String }
        struct Reply: Decodable { let text: String; let mode: String }
        req.httpBody = try JSONEncoder().encode(Body(id: id, mode: mode))
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw KoeError.server(code) }
        let r = try JSONDecoder().decode(Reply.self, from: data)
        return (r.text, r.mode)
    }

    /// キーボード用の窓口（KoeLocalServer）の合言葉
    static var keyboardToken: String? {
        get { KoeKeys.defaults.string(forKey: KoeKeys.keyboardToken) }
        set { KoeKeys.defaults.set(newValue, forKey: KoeKeys.keyboardToken) }
    }

    /// 最後に取れたモード一覧（キーボードのモード選択に渡す）
    static var cachedModes: [Mode] {
        guard let d = KoeKeys.defaults.data(forKey: KoeKeys.modes),
              let m = try? JSONDecoder().decode([Mode].self, from: d) else { return [] }
        return m
    }

    struct Mode: Codable, Hashable, Identifiable, Sendable {
        let id: String
        let name: String
    }

    /// この iPhone で文字起こしするときのモード（ID は koe-desk と同じ）
    static let deviceModes = [Mode(id: "auto", name: "おまかせ"), Mode(id: "raw", name: "原文"), Mode(id: "bullets", name: "箇条書き"),
                              Mode(id: "summary", name: "要約"), Mode(id: "minutes", name: "議事録"), Mode(id: "email", name: "メール")]

    /// 整形・議事録に使う高性能モデル（nil なら Apple の言語モデル）
    static var localModel: KoeLocalModel? {
        get { KoeKeys.defaults.string(forKey: KoeKeys.localModel).flatMap(KoeLocalModel.init(rawValue:)) }
        set { KoeKeys.defaults.set(newValue?.rawValue, forKey: KoeKeys.localModel) }
    }

    /// いまの場所で選べるモード一覧。取れたらキーボードにも渡す
    static func fetchModes() async -> [Mode] {
        let device = usesDevice
        let modes = device ? deviceModes : await pcModes()
        if usesDevice != device { return await fetchModes() }  // PC の返事を待つあいだに場所が変わった
        guard !modes.isEmpty else { return [] }
        if let d = try? JSONEncoder().encode(modes) { KoeKeys.defaults.set(d, forKey: KoeKeys.modes) }
        await KoeLocalServer.shared.publishShared()  // ストア版: キーボードに App Group で渡す（個人版は何もしない）
        return modes
    }

    /// koe-desk のモード一覧（Tailscale 経由のときだけ取れる）
    static func pcModes() async -> [Mode] {
        guard let base = server, let k = key, let url = URL(string: base + "/app/api/state") else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue(k, forHTTPHeaderField: "X-Koe-Key")
        struct State: Decodable { let modes: [Mode] }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let st = try? JSONDecoder().decode(State.self, from: data) else { return [] }
        return st.modes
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
        await KoeRecorder.shared.toggle()
        return .result()
    }
}

struct KoeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: KoeToggleRecordingIntent(),
                    phrases: ["\(.applicationName)で録音"],
                    shortTitle: "録音 / 停止",
                    systemImageName: "mic.fill")
    }
}
