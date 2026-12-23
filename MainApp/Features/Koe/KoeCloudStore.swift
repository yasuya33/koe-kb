//
//  KoeCloudStore.swift
//  KoeStyle（ストア版）: サブスクの中継（cloud/koe-store）への問い合わせ。
//  要求ごとに、サブスクの署名付きの取引（JWS）と、App Attest のアサーションを付ける。
//  アサーションは「/パス \n JWS の SHA-256（16 進） \n X-Koe-Seconds（無ければ空） \n 本文」に署名する（中継の worker.js と同じ形）。
//  App Attest の鍵は初回に作って中継に登録する。中継が鍵を受け付けなければ（401）、作り直して 1 回だけやり直す
//

#if KOE_STORE
import CryptoKit
import DeviceCheck
import Foundation

enum KoeCloudStore {
    private static let keyIdKey = "koe.attestKeyId"  // 中継に登録した App Attest の鍵（鍵そのものは Secure Enclave の中）
    private static let gate = Serial()

    /// body が nil なら GET
    static func send(_ path: String, body: Data?, headers: [String: String], timeout: Double) async throws -> (Data, URLResponse) {
        // アサーションの回数は増える一方で、中継は前より小さい回数を弾くので、要求は 1 つずつ送る
        try await gate.run {
            guard let base = KoeCloud.base, let url = URL(string: "\(base)/\(path)") else {
                throw KoeCloud.CloudError("クラウドの接続先がありません")
            }
            guard let jws = await KoeSubscription.signedTransaction() else {
                throw KoeCloud.CloudError("サブスクが有効ではありません")
            }
            let jwsHash = SHA256.hash(data: Data(jws.utf8)).map { String(format: "%02x", $0) }.joined()
            let clientData = Data("/\(path)\n\(jwsHash)\n\(headers["X-Koe-Seconds"] ?? "")\n".utf8) + (body ?? Data())
            for attempt in 0..<2 {
                let keyId = try await registeredKey(base: base)
                let assertion: Data
                do {
                    assertion = try await DCAppAttestService.shared.generateAssertion(keyId, clientDataHash: Data(SHA256.hash(data: clientData)))
                } catch let e as DCError where e.code == .invalidKey && attempt == 0 {
                    UserDefaults.standard.removeObject(forKey: keyIdKey)  // OS が鍵を無効にした（復元・機種変更など）
                    continue
                }
                var req = URLRequest(url: url, timeoutInterval: timeout)
                req.httpMethod = body == nil ? "GET" : "POST"
                for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
                req.setValue(jws, forHTTPHeaderField: "X-Koe-JWS")
                req.setValue(keyId, forHTTPHeaderField: "X-Koe-Key")
                req.setValue(assertion.base64EncodedString(), forHTTPHeaderField: "X-Koe-Assertion")
                let r: (Data, URLResponse)
                if let body { r = try await URLSession.shared.upload(for: req, from: body) } else { r = try await URLSession.shared.data(for: req) }
                if (r.1 as? HTTPURLResponse)?.statusCode == 401, attempt == 0 {
                    UserDefaults.standard.removeObject(forKey: keyIdKey)  // 中継が鍵を知らない（中継の作り直しなど）
                    continue
                }
                return r
            }
            throw KoeCloud.CloudError("アプリを確かめられませんでした")
        }
    }

    /// App Attest の鍵がまだ無ければ、先に作って登録しておく
    static func warm() async {
        guard let base = KoeCloud.base else { return }
        _ = try? await gate.run { try await registeredKey(base: base) }
    }

    /// 今月の使用量（秒）と、端末内に切り替えている理由（あれば）
    static func usage() async throws -> (month: Double, message: String?) {
        let (data, res) = try await send("usage", body: nil, headers: [:], timeout: 15)
        if (res as? HTTPURLResponse)?.statusCode == 200, let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            KoeCloud.notice = o["fallback"] is String ? (o["message"] as? String) : nil
            return ((o["month"] as? NSNumber)?.doubleValue ?? 0, KoeCloud.notice)
        }
        try KoeCloud.check(res, data)  // サブスクを確かめられない（notice に残る）か、エラー
        throw KoeCloud.CloudError("クラウドの返事を読めませんでした")
    }

    /// 中継に登録済みの App Attest の鍵。無ければ作って登録する
    private static func registeredKey(base: String) async throws -> String {
        if let k = UserDefaults.standard.string(forKey: keyIdKey) { return k }
        let service = DCAppAttestService.shared
        guard service.isSupported else { throw KoeCloud.CloudError("この端末ではクラウドを使えません") }
        let (cdata, cres) = try await URLSession.shared.data(for: URLRequest(url: URL(string: "\(base)/challenge")!, timeoutInterval: 15))
        guard (cres as? HTTPURLResponse)?.statusCode == 200,
              let challenge = (try? JSONSerialization.jsonObject(with: cdata) as? [String: Any])?["challenge"] as? String else {
            throw KoeCloud.CloudError("クラウドにつながりませんでした")
        }
        let keyId = try await service.generateKey()
        let attestation = try await service.attestKey(keyId, clientDataHash: Data(SHA256.hash(data: Data(challenge.utf8))))
        var req = URLRequest(url: URL(string: "\(base)/attest")!, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload = ["keyId": keyId, "attestation": attestation.base64EncodedString(), "challenge": challenge]
        let (_, res) = try await URLSession.shared.upload(for: req, from: JSONSerialization.data(withJSONObject: payload))
        guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw KoeCloud.CloudError("アプリを確かめられませんでした") }
        UserDefaults.standard.set(keyId, forKey: keyIdKey)
        return keyId
    }
}

/// 前の仕事が終わってから次を始める（失敗しても次は進む）
private actor Serial {
    private var tail: Task<Void, Never>?

    func run<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task {
            _ = await previous?.value
            return try await work()
        }
        tail = Task { _ = try? await task.value }
        return try await task.value
    }
}
#endif
