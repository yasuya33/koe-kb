//
//  KoeLocalServer.swift
//  KoeStyle: 本体 → キーボードの受け渡し窓口（同じ iPhone の中だけ: 127.0.0.1 の決まったポート）。
//  無料署名では App Group が無く、待機中（バックグラウンド）の本体はクリップボードにも書けない（iOS 15 以降、前面でないと書けない）。
//  そこで、キーボードが文字起こしの結果・履歴・モード一覧をここへ取りに来る。
//  ほかのアプリに読まれないよう、キーボードが作った合言葉が合うときだけ答える
//  （合言葉は、キーボードのマイクで本体が開くときの URL の t= か、Darwin 通知の名前で 1 ビットずつ届く）
//  ストア版（KOE_STORE）は窓口を開かず、App Group に置く（下の #if 側）
//

import Foundation

#if KOE_STORE
/// ストア版: ループバックの窓口は開かない（合言葉が Darwin 通知の名前で流れるので、ほかのアプリにも読まれうる）。
/// キーボードに渡すもの（結果・履歴・モード一覧）は App Group の UserDefaults に置き、キーボードは合図（Darwin 通知）を受けて
/// KoeKeyboardStore.groupDefaults から読む（AzooKeyCore/Sources/KeyboardViews/View/KeyboardBar/KoeBar.swift）
@MainActor
final class KoeLocalServer {
    static let shared = KoeLocalServer()

    func start() {
        publishShared()
    }

    /// キーボードから録った結果を置く（形は個人版の /result と同じ）
    func setResult(_ text: String) {
        let r: [String: Any] = ["text": text, "at": Date().timeIntervalSince1970]
        KoeKeys.defaults.set(try? JSONSerialization.data(withJSONObject: r), forKey: KoeKeys.handoffResult)
    }

    /// 履歴・モード一覧・いまのモードを置き直す（変わるたびに呼ぶ。個人版の /shared と同じ形）
    func publishShared() {
        KoeKeys.defaults.set(KoeHistory.shared.sharedJSON(), forKey: KoeKeys.handoffShared)
    }
}
#else
import Network

@MainActor
final class KoeLocalServer {
    static let shared = KoeLocalServer()
    /// AzooKeyCore/Sources/KeyboardViews/View/KeyboardBar/KoeBar.swift の KoeKeyboardStore.serverPort と同じ
    static let port: UInt16 = 47392

    private var listener: NWListener?
    private var lastResult: (text: String, at: Double)?  // キーボードから録った最後の結果
    private var tokenBits = [Int?](repeating: nil, count: 32)
    private var observingToken = false

    /// 窓口を開く（アプリの起動時と待機を始めるとき。開いていれば何もしない）
    func start() {
        observeToken()
        guard listener == nil, let port = NWEndpoint.Port(rawValue: Self.port) else { return }
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback  // 同じ iPhone の中からだけ（Wi-Fi などからは受けない）
        params.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: params, on: port)
            // .main で動かすので、ハンドラはメインスレッドで呼ばれる
            l.newConnectionHandler = { conn in
                MainActor.assumeIsolated { KoeLocalServer.shared.serve(conn) }
            }
            l.stateUpdateHandler = { state in
                if case .failed = state {
                    MainActor.assumeIsolated {
                        KoeLocalServer.shared.listener?.cancel()
                        KoeLocalServer.shared.listener = nil
                        KoeRecorder.shared.log("キーボード用の窓口が止まった")
                    }
                }
            }
            l.start(queue: .main)
            listener = l
        } catch {
            KoeRecorder.shared.log("キーボード用の窓口を開けませんでした: \(error.localizedDescription)")
        }
    }

    /// キーボードから録った結果を置く（キーボードが取りに来る）
    func setResult(_ text: String) {
        lastResult = (text, Date().timeIntervalSince1970)
    }

    /// 個人版はキーボードが /shared を取りに来るので、置き直すものは無い
    func publishShared() {}

    private func serve(_ conn: NWConnection) {
        conn.start(queue: .main)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
            MainActor.assumeIsolated {
                let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
                let body = KoeLocalServer.shared.respond(request)
                let payload = body ?? Data()
                let head = "HTTP/1.1 \(body == nil ? "403 Forbidden" : "200 OK")\r\n"
                    + "Content-Type: application/json; charset=utf-8\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n"
                conn.send(content: Data(head.utf8) + payload, completion: .contentProcessed { _ in conn.cancel() })
            }
        }
    }

    /// 「GET /result?t=合言葉 HTTP/1.1」など。合言葉が違えば nil（403）
    private func respond(_ request: String) -> Data? {
        let line = request.split(separator: "\r\n", maxSplits: 1).first ?? ""
        let parts = line.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET", let c = URLComponents(string: String(parts[1])),
              let token = KoeSettings.keyboardToken,
              c.queryItems?.first(where: { $0.name == "t" })?.value == token else { return nil }
        switch c.path {
        case "/result":
            // 10 分より古い結果は渡さない（関係ない入力欄に入らないように）
            guard let r = lastResult, Date().timeIntervalSince1970 - r.at < 600 else { return Data("{}".utf8) }
            return try? JSONSerialization.data(withJSONObject: ["text": r.text, "at": r.at])
        case "/shared":
            return KoeHistory.shared.sharedJSON()
        default:
            return nil
        }
    }

    /// 合言葉を Darwin 通知の名前（<KoeDarwin.prefix>.tok.<何ビット目>.<0 か 1>。個人版は com.yasuya.koekb.tok.…）で受け取る
    private func observeToken() {
        guard !observingToken else { return }
        observingToken = true
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for i in 0..<32 {
            for b in 0..<2 {
                CFNotificationCenterAddObserver(center, nil, { _, _, name, _, _ in
                    guard let raw = name?.rawValue as String? else { return }
                    let p = raw.split(separator: ".")
                    guard p.count >= 2, let i = Int(p[p.count - 2]), let b = Int(p[p.count - 1]) else { return }
                    Task { @MainActor in KoeLocalServer.shared.gotTokenBit(i, b) }
                }, "\(KoeDarwin.prefix).tok.\(i).\(b)" as CFString, nil, .deliverImmediately)
            }
        }
    }

    private func gotTokenBit(_ i: Int, _ b: Int) {
        guard (0..<32).contains(i), (0...1).contains(b) else { return }
        tokenBits[i] = b
        guard tokenBits.allSatisfy({ $0 != nil }) else { return }
        var v: UInt32 = 0
        for (n, bit) in tokenBits.enumerated() where bit == 1 {
            v |= UInt32(1) << UInt32(n)
        }
        let t = String(v)
        if KoeSettings.keyboardToken != t {
            KoeSettings.keyboardToken = t
            KoeRecorder.shared.log("キーボードとつながった")
        }
    }
}
#endif
