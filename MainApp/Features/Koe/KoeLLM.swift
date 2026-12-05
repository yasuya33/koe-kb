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
    /// いま使える高性能モデル（選んである・ダウンロード済み・画面を開いている。裏に回ったアプリは GPU を使えない）
    @MainActor static var activeLocalModel: KoeLocalModel? {
        guard let m = KoeSettings.localModel, KoeModelStore.isDownloaded(m),
              UIApplication.shared.applicationState == .active else { return nil }
        return m
    }

    /// 一度に渡す文字起こしの量。Apple の言語モデルは一度に読める量が約 4,000 トークンと少ない
    @MainActor static var chunkChars: Int { activeLocalModel != nil ? 4000 : 1500 }

    /// 指示と文を渡して返事をもらう。使えない・時間切れ・失敗のときは nil（呼び出し側は元の文を使う）
    static func respond(instructions: String, prompt: String, seconds: Double, maxTokens: Int) async -> String? {
        if let m = await activeLocalModel,
           let r = try? await KoeDevice.within(seconds * 3, {
               try await KoeLocalLLM.shared.respond(m, instructions: instructions, prompt: prompt, maxTokens: maxTokens)
           }), let text = clean(r) {
            return text
        }
        let r = try? await KoeDevice.within(seconds) {
            let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
            guard model.isAvailable else { return "" }
            let session = LanguageModelSession(model: model, instructions: instructions)
            return try await session.respond(to: prompt, options: GenerationOptions(sampling: .greedy, maximumResponseTokens: maxTokens)).content
        }
        return r.flatMap(clean)
    }

    /// 前後の空白と、混ざった「考え」（<think>…</think>）を除く。空なら nil
    private static func clean(_ s: String) -> String? {
        var t = s
        if let end = t.range(of: "</think>") { t = String(t[end.upperBound...]) }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
