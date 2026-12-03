//
//  KoePolishCheck.swift
//  KoeStyle: 整形の結果が、話した内容から離れていないか（AI が質問に答えた・要約した・作り話をした、を弾く）。
//  Foundation だけで動くので、CI が scripts/koe-polish-check/main.swift と一緒にコンパイルして確かめる
//

import Foundation

enum KoePolishCheck {
    /// 記号と空白を除いた文字で比べる。整えた文の 8 割以上が元にある文字で、元の半分以上が残っていれば true
    static func isFaithful(raw: String, polished: String) -> Bool {
        let before = raw.filter { $0.isLetter || $0.isNumber }
        let after = polished.filter { $0.isLetter || $0.isNumber }
        guard !after.isEmpty else { return false }
        var rest: [Character: Int] = [:]
        for c in before { rest[c, default: 0] += 1 }
        var kept = 0
        for c in after {
            guard let n = rest[c], n > 0 else { continue }
            rest[c] = n - 1
            kept += 1
        }
        return kept * 10 >= after.count * 8 && kept * 2 >= before.count
    }
}
