//
//  KoeNotesFormat.swift
//  KoeStyle: 長い文字起こしから抜き出した項目（話題・要点・決定・やること・未定）を整えて、議事録などの形に組み立てる。
//  端末内の AI は小さいので、AI には区切りごとの抜き出しだけをさせ、形はここ（決まった手順）で作る。要約を要約し直さないので、中身が落ちにくい。
//  Foundation だけで書き、CI で確かめる（scripts/koe-notes-check）
//

import Foundation

/// 1 区切り分の抜き出し
struct KoeNotes: Sendable, Equatable {
    var topic = ""
    var points: [String] = []
    var decisions: [String] = []
    var todos: [String] = []
    var open: [String] = []

    var isEmpty: Bool { points.isEmpty && decisions.isEmpty && todos.isEmpty && open.isEmpty }
}

/// これまでに出た項目（同じことを繰り返さないため）
struct KoeSeen: Sendable {
    var items: [(kind: Int, grams: Set<String>, code: String)] = []
}

enum KoeNotesFormat {
    /// 文の区切り（。？！と改行）で size 字以内に分ける。つなげると元の文に戻る
    static func split(_ text: String, size: Int) -> [String] {
        var parts: [String] = []
        var current = ""
        var sentence = ""
        func close() {
            while sentence.count > size {  // 区切りの無い長い文は、大きさで切る
                if !current.isEmpty { parts.append(current); current = "" }
                parts.append(String(sentence.prefix(size)))
                sentence.removeFirst(size)
            }
            if current.count + sentence.count > size, !current.isEmpty { parts.append(current); current = "" }
            current += sentence
            sentence = ""
        }
        for c in text {
            sentence.append(c)
            if "。？！?!\n".contains(c) { close() }
        }
        close()
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    /// 「話題: …」「要点: …」「決定: …」「やること: …」「未定: …」の行を読む（Qwen・クラウドの返事）。
    /// 「話題」の行ごとに分ける。見出しだけの行の下の箇条書きも読む。1 行も読めなければ空
    static func parse(_ text: String) -> [KoeNotes] {
        var all: [KoeNotes] = []
        var n = KoeNotes()
        var heading = ""
        func add(_ label: String, _ value: String) {
            switch label {
            case "要点": n.points.append(value)
            case "決定": n.decisions.append(value)
            case "やること": n.todos.append(value)
            case "未定": n.open.append(value)
            default: break
            }
        }
        for line in text.split(whereSeparator: \.isNewline) {
            let s = String(line.replacingOccurrences(of: "*", with: "").drop { " 　・-#".contains($0) })
            if let colon = s.firstIndex(where: { $0 == ":" || $0 == "：" }),
               case let label = s[..<colon].trimmingCharacters(in: .whitespaces),
               ["話題", "要点", "決定", "やること", "未定"].contains(label) {
                let value = String(s[s.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                heading = label
                if label == "話題" {
                    if !n.isEmpty { all.append(n); n = KoeNotes() }
                    n.topic = value
                } else if !value.isEmpty {
                    add(label, value)
                }
            } else if !s.isEmpty {
                add(heading, s.trimmingCharacters(in: .whitespaces))
            }
        }
        if !n.isEmpty { all.append(n) }
        return all
    }

    /// 元の文に無いこと・話し言葉の切れ端・単語だけの項目を落とし、前に出た項目とほぼ同じものを省く。
    /// 数字や英字が違うもの（日付・金額・A社と B社）は別の項目。要点は決定などと重なれば省くが、決定は要点に消されない
    static func clean(_ notes: KoeNotes, source: String, seen: inout KoeSeen) -> KoeNotes {
        let src = bigrams(source)
        func keep(_ items: [String], _ kind: Int, minLength: Int, minSource: Double) -> [String] {
            items.compactMap { raw in
                var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                while let f = s.first, "・-*".contains(f) { s.removeFirst() }
                while s.hasSuffix("。") { s.removeLast() }
                let g = bigrams(s)
                let code = s.filter { $0.isNumber || ($0.isASCII && $0.isLetter) }
                guard s.count >= minLength, !g.isEmpty, !["なし", "特になし", "特に無し", "ありません"].contains(s),
                      !["んですけど", "ますけど", "ですけど", "なんで、"].contains(where: s.contains),
                      !["そんで", "それで", "えっと", "あの、"].contains(where: s.hasPrefix),
                      Double(g.intersection(src).count) / Double(g.count) >= minSource,  // 作り話・指示の写しを落とす
                      !seen.items.contains(where: { e in
                          (kind == 0 || e.kind == kind) && e.code == code
                              && Double(g.intersection(e.grams).count) / Double(g.union(e.grams).count) > 0.7
                      })
                else { return nil }
                seen.items.append((kind, g, code))
                return s
            }
        }
        var out = notes
        out.decisions = keep(notes.decisions, 1, minLength: 4, minSource: 0.25)  // 決定・やることを先に見る
        out.todos = keep(notes.todos, 2, minLength: 4, minSource: 0.25)
        out.open = keep(notes.open, 3, minLength: 4, minSource: 0.25)
        out.points = keep(notes.points, 0, minLength: 8, minSource: 0.35)
        out.topic = notes.topic.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.topic.count > 30 || bigrams(out.topic).intersection(src).isEmpty { out.topic = "" }
        return out
    }

    private static func bigrams(_ s: String) -> Set<String> {
        let c = Array(s.lowercased().filter { !$0.isWhitespace && !"、。,.・「」（）()：:".contains($0) })
        guard c.count > 1 else { return [] }
        return Set((0..<c.count - 1).map { String(c[$0...$0 + 1]) })
    }

    private static func list(_ items: [String], empty: String = "なし") -> String {
        items.isEmpty ? empty : items.map { "・" + $0 }.joined(separator: "\n")
    }

    /// 話題ごとにまとめた要点（同じ話題は 1 つに）
    private static func topics(_ all: [KoeNotes]) -> String {
        var order: [String] = []
        var items: [String: [String]] = [:]
        for n in all where !n.points.isEmpty {
            let t = n.topic.isEmpty ? "そのほか" : n.topic
            if items[t] == nil { order.append(t) }
            items[t, default: []] += n.points
        }
        return order.map { "【\($0)】\n" + list(items[$0] ?? []) }.joined(separator: "\n\n")
    }

    static func minutes(_ all: [KoeNotes], overview: String) -> String {
        var sections: [String] = []
        if !overview.isEmpty { sections.append("■ 概要\n" + overview) }
        let t = topics(all)
        sections.append("■ 話した内容\n" + (t.isEmpty ? "なし" : t))
        sections.append("■ 決まったこと\n" + list(all.flatMap(\.decisions)))
        sections.append("■ やること\n" + list(all.flatMap(\.todos)))
        sections.append("■ 未決・確認すること\n" + list(all.flatMap(\.open)))
        return sections.joined(separator: "\n\n")
    }

    static func bullets(_ all: [KoeNotes]) -> String {
        var sections = [topics(all)]
        for (title, items) in [("決まったこと", all.flatMap(\.decisions)), ("やること", all.flatMap(\.todos)), ("確認すること", all.flatMap(\.open))]
        where !items.isEmpty {
            sections.append("【\(title)】\n" + list(items))
        }
        return sections.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    static func email(_ all: [KoeNotes], subject: String, overview: String) -> String {
        var body = ["件名: " + (subject.isEmpty ? "打ち合わせの内容の共有" : subject), "〇〇様", "いつもお世話になっております。\n打ち合わせの内容をお送りします。"]
        if !overview.isEmpty { body.append(overview) }
        let decided = all.flatMap(\.decisions), todos = all.flatMap(\.todos), open = all.flatMap(\.open)
        if !decided.isEmpty { body.append("【決まったこと】\n" + list(decided)) }
        if !todos.isEmpty { body.append("【今後の対応】\n" + list(todos)) }
        if !open.isEmpty { body.append("【確認事項】\n" + list(open)) }
        if decided.isEmpty, todos.isEmpty, open.isEmpty { body.append(list(Array(all.flatMap(\.points).prefix(8)))) }
        body.append("どうぞよろしくお願いいたします。")
        return body.joined(separator: "\n\n")
    }

    /// AI に渡す材料: 決定・やること・未定を先に、残りに要点をまんべんなく入れて limit 字以内にする
    static func material(_ all: [KoeNotes], limit: Int) -> String {
        let head = all.flatMap { n in n.decisions.map { "決定: " + $0 } + n.todos.map { "やること: " + $0 } + n.open.map { "未定: " + $0 } }
        let points = all.flatMap(\.points).map { "要点: " + $0 }
        var lines: [String] = []
        var used = 0
        for l in head where used + l.count + 1 <= limit * 2 / 3 { lines.append(l); used += l.count + 1 }
        // 要点が入りきらないときは、前のほうに偏らないよう間を空けて拾う
        let total = points.reduce(0) { $0 + $1.count + 1 }
        let step = max(1, Int((Double(total) / Double(max(1, limit - used))).rounded(.up)))
        for i in stride(from: 0, to: points.count, by: step) where used + points[i].count + 1 <= limit {
            lines.append(points[i]); used += points[i].count + 1
        }
        return lines.joined(separator: "\n")
    }

    /// 要約用: すべての項目を size 字以内のかたまりに（かたまりごとに数文にまとめ、要約し直さない）
    static func groups(_ all: [KoeNotes], size: Int) -> [String] {
        let lines = all.flatMap { $0.decisions + $0.todos + $0.points + $0.open }.map { "・" + $0 }
        return split(lines.joined(separator: "\n"), size: size)
    }
}
