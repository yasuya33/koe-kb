//
//  KoeCloud.swift
//  KoeStyle: クラウドでの文字起こし（OpenAI か Groq）と整形（OpenAI）。鍵は中継（Cloudflare Workers）の中だけにある。
//  個人版: 自分の中継（cloud/koe-cloud）を、貼った URL の合言葉で呼ぶ。月の上限は中継が止める。
//  ストア版: サブスクの中継（cloud/koe-store）を、サブスクの署名付きの取引と App Attest で呼ぶ（KoeCloudStore.swift）。
//    使いすぎた月・日は、中継が「端末内へ」と返す（notice に理由を残して、画面に出す）。
//  使えない・失敗したときは、呼び出し側（KoeDevice / KoeLLM）が端末内に切り替える
//

import Foundation

enum KoeCloud {
    private static let urlKey = "koe.cloudURL"
    private static let tokenKey = "koe.cloudToken"
    private static let noticeKey = "koe.cloudNotice"
    private static let pausedKey = "koe.cloudPausedUntil"
    private static var defaults: UserDefaults { KoeKeys.defaults }

    /// 一度に送る録音の長さの上限（OpenAI の文字起こしは長い音声を受けないので、これより長い録音は端末内で文字にする）。
    /// shortcut: 長い録音を区切って送る処理は無い。議事録は 3 分ごとに区切って送るので困らない。おまかせで 20 分を超えて話すなら区切りを足す
    static let maxSeconds: Double = 1200

    #if KOE_STORE
    /// ストア版の中継。Info.plist の KoeCloudHost（リリースのときに入れる。空ならクラウドは出さない）
    static var base: String? {
        guard let h = Bundle.main.object(forInfoDictionaryKey: "KoeCloudHost") as? String,
              !h.isEmpty, !h.contains("$"), !h.contains("/") else { return nil }
        return "https://\(h)"
    }
    static var configured: Bool { base != nil }
    #else
    static var base: String? { defaults.string(forKey: urlKey) }
    static var configured: Bool { base != nil && defaults.string(forKey: tokenKey) != nil }

    /// 「https://koe-cloud.＜名前＞.workers.dev/?k=＜合言葉＞」の形を読んで覚える
    static func save(pasted: String) -> Bool {
        let s = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let c = URLComponents(string: s), c.scheme == "https", let host = c.host,
              let k = c.queryItems?.first(where: { $0.name == "k" })?.value, !k.isEmpty else { return false }
        defaults.set("https://\(host)", forKey: urlKey)
        defaults.set(k, forKey: tokenKey)
        return true
    }

    static func clear() {
        defaults.removeObject(forKey: urlKey)
        defaults.removeObject(forKey: tokenKey)
    }
    #endif

    /// 中継が「端末内へ」と返した理由（たくさん使われた月・日など）。クラウドで文字にできたら消える
    static var notice: String? {
        get { defaults.string(forKey: noticeKey) }
        set { defaults.set(newValue, forKey: noticeKey) }
    }

    /// たくさん使われた日・月の終わりまでは、録音を送らずに端末内で文字にする（送っても端末内へと返るだけなので）
    static var transcribePaused: Bool {
        guard let until = defaults.object(forKey: pausedKey) as? Date else { return false }
        return Date() < until
    }

    /// 中継の「日」「月」は日本時間で切り替わる
    private static func pause(_ kind: String) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = Date()
        let until: Date? = switch kind {
        case "day": cal.nextDate(after: now, matching: DateComponents(hour: 0), matchingPolicy: .nextTime)
        case "month": cal.nextDate(after: now, matching: DateComponents(day: 1, hour: 0), matchingPolicy: .nextTime)
        default: nil
        }
        if let until { defaults.set(until, forKey: pausedKey) }
    }

    // MARK: 中継への問い合わせ

    /// 録音中に中継へつないでおく（止めた後の接続の手間を省く）。録音も文章も送らない。失敗しても録音には関係ない
    static func warm() {
        guard KoeSettings.usesCloud || KoeSettings.usesCloudAI, let base, let url = URL(string: "\(base)/challenge") else { return }
        Task {
            _ = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10))
            #if KOE_STORE
            await KoeCloudStore.warm()
            #endif
        }
    }

    /// 録音ファイルを文字にする。polish（整形の指示）を渡すと、中継が続けて整形もする（往復が 1 回で済む）。
    /// polished が nil なら、整形が要らないか、できなかったか、中継が古い（呼び出し側が見分けて、要れば別に整形する）
    static func transcribe(_ file: URL, seconds: Double, polish: String? = nil) async throws -> (text: String, polished: String?) {
        let boundary = "koe-\(UUID().uuidString)"
        var fields: [(String, String)] = []
        if let polish { fields.append(("polish", polish)) }
        #if KOE_STORE
        if KoeSettings.groqConsent { fields.append(("groq", "1")) }  // 前の同意（OpenAI だけ）の人の録音は Groq に送らない
        #endif
        var body = Data(fields.map { "--\(boundary)\r\nContent-Disposition: form-data; name=\"\($0.0)\"\r\n\r\n\($0.1)\r\n" }.joined().utf8)
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n".utf8))
        body.append(try Data(contentsOf: file))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let headers = [
            "Content-Type": "multipart/form-data; boundary=\(boundary)",
            "X-Koe-Seconds": String(Int(seconds.rounded(.up))),  // 中継が使用量に足す
        ]
        let began = Date()
        let o = try reply(await send("transcribe", body: body, headers: headers, timeout: 60 + seconds))
        // どこで時間がかかったか（中継が返す区間ごとのミリ秒。話した内容は書かない）
        let ms = (o["ms"] as? [String: Any] ?? [:]).compactMapValues { ($0 as? NSNumber)?.intValue }
        let parts = [("受信", "receive"), ("確認", "check"), ("文字起こし", "transcribe"), ("整形", "polish"), ("記録", "save")]
            .compactMap { name, key in ms[key].map { "\(name) \($0)" } }.joined(separator: "・")
        await KoeRecorder.shared.log(String(format: "クラウド: 全体 %.1f 秒", Date().timeIntervalSince(began)) + (parts.isEmpty ? "" : "（中継の中: \(parts) ミリ秒、\(o["by"] as? String ?? "")）"))
        return (o["text"] as? String ?? "", o["polished"] as? String)
    }

    /// 指示と文を渡して返事をもらう（整形・要約・議事録）
    static func chat(instructions: String, prompt: String, maxTokens: Int, timeout: Double) async throws -> String {
        let payload: [String: Any] = ["instructions": instructions, "prompt": prompt, "max_tokens": maxTokens]
        let body = try JSONSerialization.data(withJSONObject: payload)
        return try reply(await send("chat", body: body, headers: ["Content-Type": "application/json"], timeout: timeout))["text"] as? String ?? ""
    }

    #if !KOE_STORE
    /// 今月の使用量（秒）と上限（秒）
    static func usage() async throws -> (used: Double, limit: Double) {
        let (data, res) = try await send("usage", body: nil, headers: [:], timeout: 15)
        try check(res, data)
        let o = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return ((o?["used"] as? NSNumber)?.doubleValue ?? 0, (o?["limit"] as? NSNumber)?.doubleValue ?? 0)
    }
    #endif

    /// body が nil なら GET
    static func send(_ path: String, body: Data?, headers: [String: String], timeout: Double) async throws -> (Data, URLResponse) {
        #if KOE_STORE
        return try await KoeCloudStore.send(path, body: body, headers: headers, timeout: timeout)
        #else
        guard let base, let token = defaults.string(forKey: tokenKey), let url = URL(string: "\(base)/\(path)") else {
            throw CloudError("クラウドの URL が設定されていません")
        }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = body == nil ? "GET" : "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let body { return try await URLSession.shared.upload(for: req, from: body) }
        return try await URLSession.shared.data(for: req)
        #endif
    }

    /// 返事の中身（text は必ずある）
    private static func reply(_ r: (Data, URLResponse)) throws -> [String: Any] {
        try check(r.1, r.0)
        guard let o = try JSONSerialization.jsonObject(with: r.0) as? [String: Any], o["text"] is String else {
            throw CloudError("クラウドの返事を読めませんでした")
        }
        notice = nil
        return o
    }

    /// 失敗なら投げる。ストア版の「端末内へ」（{"fallback", "message"}）は、理由を notice に残して投げる
    static func check(_ res: URLResponse, _ data: Data) throws {
        let code = (res as? HTTPURLResponse)?.statusCode ?? 0
        if let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let kind = o["fallback"] as? String {
            let message = o["message"] as? String ?? "端末内で文字起こししています"
            notice = message
            pause(kind)
            throw CloudError(message)
        }
        switch code {
        case 200: return
        #if KOE_STORE
        case 401: throw CloudError("アプリを確かめられませんでした")
        #else
        case 401: throw CloudError("クラウドの合言葉が違います")
        #endif
        case 429: throw CloudError("今月のクラウドの上限に達しました")
        default: throw CloudError("クラウドでエラーが起きました（\(code)）")
        }
    }

    struct CloudError: LocalizedError {
        let message: String
        init(_ m: String) { message = m }
        var errorDescription: String? { message }
    }
}
