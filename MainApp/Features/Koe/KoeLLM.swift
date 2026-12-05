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

        /// 一度に渡す文字起こしの量。Apple の言語モデルは一度に読める量が約 4,000 トークンと少ない
        var chunkChars: Int {
            switch self {
            case .apple: 1500
            case .local: 4000
            case .cloud: 8000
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
        if cloud, KoeSettings.usesCloud { return .cloud }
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
                let session = LanguageModelSession(model: model, instructions: instructions)
                return try await session.respond(to: prompt, options: GenerationOptions(sampling: .greedy, maximumResponseTokens: maxTokens)).content
            }
            return r.flatMap(clean)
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
