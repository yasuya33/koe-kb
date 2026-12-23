//
//  KoeLLM.swift
//  KoeStyle: この iPhone の中の AI（整形・議事録）の入口。標準は Apple の言語モデル（Foundation Models）、
//  設定で高性能モデル（KoeLocalLLM）を選んでダウンロードしてあれば、画面を開いているときはそちらを使う
//

import Foundation
import FoundationModels
import MLX
import UIKit

@available(iOS 26, *)
enum KoeLLM {
    /// 使う AI。呼び出しの最初に一度決め、渡す量（chunkChars）と実際に呼ぶ AI を揃える
    enum Engine: Sendable, Equatable {
        case apple
        case local(KoeLocalModel, gpu: Bool)  // gpu: false なら CPU で（裏に回っても落ちない。遅い）
        case cloud  // 個人版のクラウド（KoeCloud）

        /// 一度に渡す文字起こしの量。Apple の言語モデルは一度に読める量が約 4,000 トークンと少ない。
        /// 端末内の AI は小さいので、短く区切るほど項目を落とさない
        var chunkChars: Int {
            switch self {
            case .apple: 1200
            case .local: 1500
            case .cloud: 5000
            }
        }

        /// 区切らずに 1 回で仕上げられる量（クラウドは中継の上限 20,000 字の内。超える話は項目を抜き出してから仕上げる）
        var oneShotChars: Int {
            switch self {
            case .apple: 1500
            case .local: 3000
            case .cloud: 17000
            }
        }

        /// 仕上げで返せる長さ
        var maxTokens: Int {
            switch self {
            case .apple: 1200
            case .local: 1500
            case .cloud: 4000
            }
        }
    }

    /// Apple の言語モデル（Apple Intelligence）が使えるか。対応していない機種（iPhone 15 Pro より前など）・オフ・準備中なら false
    static var appleAvailable: Bool { SystemLanguageModel.default.isAvailable }

    /// Apple Intelligence が使えない理由（使えるなら nil。設定画面に出す）
    static var appleUnavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): "この iPhone は Apple Intelligence に対応していません。"
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence がオフです（iPhone の設定 →「Apple Intelligence と Siri」でオンにできます）。"
        case .unavailable(.modelNotReady): "Apple Intelligence の準備中です（しばらくすると使えます）。"
        case .unavailable: "Apple Intelligence を使えません。"
        }
    }

    /// いま使う AI。高性能モデルは、選んである・ダウンロード済みで、許すとき（録音中の区切りの要約では使わない）・画面を開いているときだけ。
    /// iOS では裏に回ったアプリは GPU を使えず、MLX が落ちうるので。
    /// ただし Apple Intelligence が無い機種では高性能モデルしか無いので、区切りでも裏でも使う（裏では CPU で。respond を参照）
    @MainActor static func pick(allowLocal: Bool, cloud: Bool = true) -> Engine {
        if cloud, KoeSettings.usesCloudAI { return .cloud }
        guard let m = KoeSettings.localModel, KoeModelStore.isDownloaded(m) else { return .apple }
        let active = UIApplication.shared.applicationState == .active
        // GPU は、許すとき（止めた後・履歴から）で画面を開いているときだけ。録音中の区切りは、途中で画面がロックしても落ちないよう CPU で
        if !appleAvailable { return .local(m, gpu: allowLocal && active) }
        guard allowLocal, active else { return .apple }
        return .local(m, gpu: true)
    }

    /// 使えなかったときの次の候補（無ければ nil）。クラウド → 端末内（Apple Intelligence か、無ければ Qwen を CPU で）→ Apple Intelligence
    @MainActor static func next(after e: Engine, allowLocal: Bool = false) -> Engine? {
        switch e {
        case .cloud: pick(allowLocal: allowLocal, cloud: false)
        case .local: appleAvailable ? .apple : nil
        case .apple: nil
        }
    }

    @MainActor private static var warmed: (instructions: String, session: LanguageModelSession)?

    /// 録音中に Apple の言語モデルを読み込ませておく（ほかの AI を使うときは何もしない）
    @MainActor static func warm(instructions: String) {
        guard pick(allowLocal: true) == .apple, appleAvailable else { return }
        let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        session.prewarm()
        warmed = (instructions, session)
    }

    /// 用意しておいた会話を 1 回だけ使う（前の文が残らないように使い回さない）
    @MainActor private static func takeWarmed(_ instructions: String) -> LanguageModelSession? {
        guard let w = warmed, w.instructions == instructions else { return nil }
        warmed = nil
        return w.session
    }

    /// 指示と文を渡して返事をもらう。使えない・時間切れ・失敗のときは nil（呼び出し側は元の文を使うか、Apple の言語モデルでやり直す）
    static func respond(_ engine: Engine, instructions: String, prompt: String, seconds: Double, maxTokens: Int) async -> String? {
        switch engine {
        case .local(let m, let gpu):
            // 呼ぶ直前にも、画面を開いているかを確かめる（区切りごとに呼ぶので、途中で閉じたらそこで止める）。
            // 裏に回っていたら、Apple Intelligence があればそちらに任せ（nil を返す）、無ければ GPU の代わりに CPU で動かす（遅いが落ちない）
            let active = await UIApplication.shared.applicationState == .active
            if !active, appleAvailable { return nil }
            let useGPU = gpu && active
            let r = try? await KoeDevice.within(seconds * (useGPU ? 3 : 10)) {
                // 既定の装置は Task ごとの値なので、読み込みも生成もこの中で行う
                try await MLX.Device.withDefaultDevice(useGPU ? .gpu : .cpu) {
                    try await KoeLocalLLM.shared.respond(m, instructions: instructions, prompt: prompt, maxTokens: maxTokens)
                }
            }
            return r.flatMap(clean)
        case .cloud:
            let r = try? await KoeCloud.chat(instructions: instructions, prompt: prompt, maxTokens: maxTokens, timeout: seconds * 2)
            return r.flatMap(clean)
        case .apple:
            let r = try? await KoeDevice.within(seconds) {
                let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
                guard model.isAvailable else { return "" }
                let session = await takeWarmed(instructions) ?? LanguageModelSession(model: model, instructions: instructions)
                return try await session.respond(to: prompt, options: GenerationOptions(sampling: .greedy, maximumResponseTokens: maxTokens)).content
            }
            return r.flatMap(clean)
        }
    }

    /// 区切り 1 つ分の項目を抜き出す。Apple の言語モデルは決まった欄で答えさせ（形が崩れない）、ほかは行の頭の見出しで読む。
    /// 使えない・失敗のときは nil
    static func extract(_ engine: Engine, instructions: String, prompt: String, seconds: Double) async -> [KoeNotes]? {
        guard case .apple = engine else {
            let format = """

                次の形で返します。見出しは「話題:」「要点:」「決定:」「やること:」「未定:」の 5 つです。1 行に 1 項目を書きます。
                この部分で話された大事なことを、「要点:」の行として 3〜8 行書きます（長い部分はもっと多くても構いません）。
                「決定:」「やること:」「未定:」は、当てはまることがあるときだけ書きます。話題が変わったら「話題:」の行から書き直します。
                話題: （話題。15 字以内）
                要点: （1 つ目の大事なこと）
                要点: （2 つ目の大事なこと）
                要点: （3 つ目の大事なこと）
                要点: （4 つ目の大事なこと）
                """
            let r = await respond(engine, instructions: instructions + format, prompt: prompt, seconds: seconds,
                                  maxTokens: engine == .cloud ? 3000 : 900)
            // 見出しが 1 つも無い返事は失敗。「話題」だけ（雑談の区切り）は、項目なしの成功
            guard let r, ["話題", "要点", "決定", "やること", "未定"].contains(where: r.contains) else { return nil }
            return KoeNotesFormat.parse(r)
        }
        return try? await KoeDevice.within(seconds) {
            let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
            guard model.isAvailable else { throw KoeError.noLocalModel }
            let session = LanguageModelSession(model: model, instructions: instructions)
            let x = try await session.respond(to: prompt, generating: KoeExtract.self,
                                              options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 900)).content
            return [KoeNotes(topic: x.topic, points: x.points, decisions: x.decisions, todos: x.todos, open: x.open)]
        }
    }

    /// 前後の空白と、混ざった「考え」（<think>…</think>）を除く。空なら nil
    private static func clean(_ s: String) -> String? {
        var t = s
        if let end = t.range(of: "</think>") { t = String(t[end.upperBound...]) }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

/// Apple の言語モデルに埋めさせる欄
@available(iOS 26, *)
@Generable
struct KoeExtract {
    @Guide(description: "この部分の話題。15 字以内")
    var topic: String
    @Guide(description: "大事な事実・要望・条件・数値。何がどうなのか分かる 1 文ずつ", .maximumCount(5))
    var points: [String]
    @Guide(description: "はっきり決まったこと。無ければ空", .maximumCount(3))
    var decisions: [String]
    @Guide(description: "これからすること（担当・期限が分かれば含める）。無ければ空", .maximumCount(3))
    var todos: [String]
    @Guide(description: "決まっていないこと・確認が要ること。無ければ空", .maximumCount(3))
    var open: [String]
}
