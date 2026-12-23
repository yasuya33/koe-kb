//
//  KoePolishCheck.swift
//  KoeStyle: 整形の結果が、話した内容から離れていないか（AI が質問に答えた・要約した・数字や否定を変えた、を弾く）。迷ったら弾く（元の文字起こしを使う）。
//  Foundation だけで動くので、CI が scripts/koe-polish-check/main.swift と一緒にコンパイルして確かめる
//

import Foundation

enum KoePolishCheck {
    /// 整形で消えてよい言葉（長いものから消す）
    private static let fillers = ["えーっと", "えーと", "えっと", "あのー", "そのー", "うーん", "えー", "あの", "まあ", "んー"]

    /// 言い直しに使う言葉（あれば AI に任せる）
    private static let corrections = ["いや", "じゃな", "ではな", "間違", "まちが", "違う", "ちがう", "訂正", "やっぱ", "もとい", "ごめん"]

    /// AI で整える必要があるか。短くて、言いよどみ・言い直し・同じ言葉の繰り返しが無く、句読点も付いていれば、待たせずにそのまま使う。
    /// 中継（cloud/koe-store/worker.js の needsPolish）も同じ基準で見分ける。変えるときは両方と、両方の確認を直す
    static func needsPolish(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count <= 40 else { return true }
        // 句読点の無い文は、ひと言（12 字まで）だけそのまま使う
        guard s.count <= 12 || s.contains(where: { "。、？！?!".contains($0) }) else { return true }
        if (fillers + corrections + ["えと", "その、", "なんか", "あー", "まぁ", "うー"]).contains(where: s.contains) { return true }
        // 「明日明日の」「明日、明日の」のような、2〜6 字の言葉の言い直し
        let c = s.filter { $0.isLetter || $0.isNumber }.map { $0 }
        for n in 2...6 where c.count >= n * 2 {
            for i in 0...(c.count - n * 2) where c[i..<(i + n)] == c[(i + n)..<(i + n * 2)] { return true }
        }
        return false
    }

    static func isFaithful(raw: String, polished: String) -> Bool {
        let before = raw.filter { $0.isLetter || $0.isNumber }
        let after = polished.filter { $0.isLetter || $0.isNumber }
        guard !after.isEmpty else { return false }
        // 否定の数と、疑問の終わり方が変わっていないこと
        for word in ["ない", "ません"] where before.components(separatedBy: word).count != after.components(separatedBy: word).count { return false }
        if before.hasSuffix("か") != after.hasSuffix("か") { return false }
        // 記号と空白を除いた文字で比べる。元に無い数字（漢数字も）が増えていたら使わない
        var rest: [Character: Int] = [:]
        for c in before { rest[c, default: 0] += 1 }
        var kept = 0
        for c in after {
            if let n = rest[c], n > 0 {
                rest[c] = n - 1
                kept += 1
            } else if c.isNumber {
                return false
            }
        }
        // 整えた文の 8 割以上が元にある文字で、言いよどみを除いた元の 8 割以上が残っていること
        let needed = fillers.reduce(before) { $0.replacingOccurrences(of: $1, with: "") }
        return kept * 10 >= after.count * 8 && kept * 10 >= needed.count * 8
    }
}
