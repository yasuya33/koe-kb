//
//  KoeCloud.swift
//  KoeStyle（個人版）: クラウドでの文字起こしと整形。自分の Cloudflare Workers（cloud/koe-cloud）を中継に OpenAI を使う。
//  OpenAI の鍵は Workers の中だけにあり、アプリが持つのは中継の URL と合言葉だけ。月の上限は中継が止める。
//  使えない・失敗したときは、呼び出し側（KoeDevice / KoeLLM）が端末内に切り替える
//

import Foundation

enum KoeCloud {
    private static let urlKey = "koe.cloudURL"
    private static let tokenKey = "koe.cloudToken"
    private static var defaults: UserDefaults { KoeKeys.defaults }

    /// 一度に送る録音の長さの上限（OpenAI の文字起こしは長い音声を受けないので、これより長い録音は端末内で文字にする）。
    /// shortcut: 長い録音を区切って送る処理は無い。議事録は 3 分ごとに区切って送るので困らない。おまかせで 20 分を超えて話すなら区切りを足す
    static let maxSeconds: Double = 1200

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

    // MARK: 中継への問い合わせ

    /// 録音ファイルを文字にする
    static func transcribe(_ file: URL, seconds: Double) async throws -> String {
        let boundary = "koe-\(UUID().uuidString)"
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n".utf8)
        body.append(try Data(contentsOf: file))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var req = try request("transcribe", timeout: 60 + seconds)
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue(String(Int(seconds.rounded(.up))), forHTTPHeaderField: "X-Koe-Seconds")  // 中継が月の使用量に足す
        return try await text(URLSession.shared.upload(for: req, from: body))
    }

    /// 指示と文を渡して返事をもらう（整形・要約・議事録）
    static func chat(instructions: String, prompt: String, maxTokens: Int, timeout: Double) async throws -> String {
        var req = try request("chat", timeout: timeout)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = ["instructions": instructions, "prompt": prompt, "max_tokens": maxTokens]
        return try await text(URLSession.shared.upload(for: req, from: JSONSerialization.data(withJSONObject: payload)))
    }

    /// 今月の使用量（秒）と上限（秒）
    static func usage() async throws -> (used: Double, limit: Double) {
        let (data, res) = try await URLSession.shared.data(for: request("usage", timeout: 15))
        try check(res, data)
        let o = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return ((o?["used"] as? NSNumber)?.doubleValue ?? 0, (o?["limit"] as? NSNumber)?.doubleValue ?? 0)
    }

    private static func request(_ path: String, timeout: Double) throws -> URLRequest {
        guard let base, let token = defaults.string(forKey: tokenKey), let url = URL(string: "\(base)/\(path)") else {
            throw CloudError("クラウドの URL が設定されていません")
        }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = path == "usage" ? "GET" : "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return req
    }

    private static func text(_ r: (Data, URLResponse)) throws -> String {
        try check(r.1, r.0)
        guard let o = try JSONSerialization.jsonObject(with: r.0) as? [String: Any], let t = o["text"] as? String else {
            throw CloudError("クラウドの返事を読めませんでした")
        }
        return t
    }

    private static func check(_ res: URLResponse, _ data: Data) throws {
        let code = (res as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200: return
        case 401: throw CloudError("クラウドの合言葉が違います")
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
