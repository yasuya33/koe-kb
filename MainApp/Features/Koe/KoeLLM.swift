//
//  KoeLLM.swift
//  KoeStyle: この iPhone の中の AI（整形・議事録）の入口。標準は Apple の言語モデル（Foundation Models）、
//  設定で高性能モデル（KoeLocalLLM）を選んでダウンロードしてあれば、画面を開いているときはそちらを使う
//

import Foundation
import FoundationModels
import UIKit

@available(iOS 26, *)
enum KoeLLM {
    /// 使う AI。呼び出しの最初に一度決め、渡す量（chunkChars）と実際に呼ぶ AI を揃える
    enum Engine: Sendable, Equatable {
        case apple
        case local(KoeLocalModel)

        /// 一度に渡す文字起こしの量。Apple の言語モデルは一度に読める量が約 4,000 トークンと少ない
        var chunkChars: Int { self == .apple ? 1500 : 4000 }
    }

    /// いま使う AI。高性能モデルは、許すとき（録音中の区切りの要約では使わない）・選んである・ダウンロード済み・画面を開いているときだけ。
    /// iOS では裏に回ったアプリは GPU を使えず、MLX が落ちうるので
    @MainActor static func pick(allowLocal: Bool) -> Engine {
        guard allowLocal, let m = KoeSettings.localModel, KoeModelStore.isDownloaded(m),
              UIApplication.shared.applicationState == .active else { return .apple }
        return .local(m)
    }

    /// 指示と文を渡して返事をもらう。使えない・時間切れ・失敗のときは nil（呼び出し側は元の文を使うか、Apple の言語モデルでやり直す）
    static func respond(_ engine: Engine, instructions: String, prompt: String, seconds: Double, maxTokens: Int) async -> String? {
        switch engine {
        case .local(let m):
            // 呼ぶ直前にも、画面を開いているかを確かめる（区切りごとに呼ぶので、途中で閉じたらそこで止める）
            guard await UIApplication.shared.applicationState == .active else { return nil }
            let r = try? await KoeDevice.within(seconds * 3) {
                try await KoeLocalLLM.shared.respond(m, instructions: instructions, prompt: prompt, maxTokens: maxTokens)
            }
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
