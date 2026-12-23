//
//  KoeMinutes.swift
//  KoeStyle: 文字起こしを「議事録・箇条書き・要約・メール」の形にする。
//  端末内の AI は小さいので、長い話は区切りごとに項目（話題・要点・決定・やること・未定）だけを抜き出させ、
//  形は KoeNotesFormat で組み立てる（要約を要約し直すと中身が落ちるので、しない）。短い話や、クラウドで 1 回に収まる話は、そのまま 1 回で仕上げる。
//  長い録音は、録音しながら 3 分ごとの区切りを文字にして、たまった分を先に抜き出しておく。
//  区切りの処理が失敗したとき（裏での制限・区切りのファイルの欠け）は、止めた後に録音全体からやり直す
//

import Foundation

@available(iOS 26, *)
@MainActor
final class KoeMinutes {
    /// 仕上げの形（ID は KoeSettings.deviceModes と同じ）
    enum Style: String, Sendable {
        case minutes, bullets, summary, email

        var name: String {
            switch self {
            case .minutes: "議事録"
            case .bullets: "箇条書き"
            case .summary: "要約"
            case .email: "メール"
            }
        }

        /// template はテンプレート（出力の形）、extra は追加の指示（どちらもクラウドのプランの人だけ）
        func instructions(template: String?, extra: String) -> String {
            let common = "受け取るのは、話した言葉の文字起こしか、そこから抜き出した項目です。後の部分で覆った内容は後のほうを採用します。話に無いことは書きません。"
            let added = extra.isEmpty ? "" : "\n追加の指示: \(extra)"
            if let template {
                return "あなたは\(name)を書く係です。\(common)次の形（見出しと順番）のとおりに書き、書いたものだけを返します。当てはまる内容が無い欄は「なし」と書きます。\n\(template)" + added
            }
            return base(common) + added
        }

        private func base(_ common: String) -> String {
            switch self {
            case .minutes:
                return """
                    あなたは会議の記録係です。\(common)議事録にまとめ、次の形だけを返します。
                    ■ 要点
                    ・…
                    ■ 決まったこと
                    ・…
                    ■ やること
                    ・…（担当・期限が分かれば書く）
                    ■ 未決・確認すること
                    ・…
                    当てはまるものが無い項目は「なし」と書きます。
                    """
            case .bullets:
                return "あなたは記録係です。\(common)話の内容を、要点ごとの箇条書き（「・」で始める）に整理します。言葉づかいはなるべく残します。箇条書きだけを返します。"
            case .summary:
                return "あなたは記録係です。\(common)話の内容を、数文の短い要約にまとめます。要約だけを返します。"
            case .email:
                return """
                    あなたはメールの下書き係です。\(common)話した内容をもとに、日本語のメールの文面を書きます。
                    1 行目は「件名: 」で始めます。宛名・あいさつ・本文・結びを含めます。宛名が分からなければ「〇〇様」とします。メールの文面だけを返します。
                    """
            }
        }
    }

    let style: Style
    private let template: String?
    private let extra: String
    private var transcript = ""   // 全文
    private var pending = ""      // まだ項目を抜き出していない分
    private var notes: [KoeNotes] = []  // 区切りごとの項目
    private var seen = KoeSeen()  // 出た項目（同じことを繰り返さない）
    private var skipped = 0       // 読み取れなかった区切り
    private var failed = false
    private var chain: Task<Void, Never>?
    private var engine: KoeLLM.Engine  // 使う AI（録音中は GPU を使わない: Apple の言語モデル、無い機種は Qwen を CPU で、クラウドならクラウド）

    init(style: Style) {
        self.style = style
        let unlocked = KoeTemplates.unlocked
        template = unlocked ? KoeTemplates.selected(style.rawValue)?.body : nil
        extra = unlocked ? KoeTemplates.extra(style.rawValue) : ""
        engine = KoeLLM.pick(allowLocal: false)
    }

    private var instructions: String { style.instructions(template: template, extra: extra) }

    /// 録音中: 区切りのファイルを文字にし、たまった分の項目を抜き出しておく（1 つずつ順に）
    func add(segment url: URL, seconds: Double, live: KoeLive?) {
        let previous = chain
        chain = Task {
            await previous?.value
            defer { try? FileManager.default.removeItem(at: url) }
            guard !failed else {
                live?.cancel()
                return
            }
            do {
                let text = try await KoeDevice.transcribe(url, seconds: seconds, live: live).text
                transcript += text
                pending += text
                await extractPending(all: false)  // 録音中: 画面を閉じても落ちない AI で（engine を参照）
            } catch {
                failed = true
            }
        }
    }

    /// 区切りのファイルが欠けた（書き込めなかった・作れなかった）: 止めた後に録音全体からやり直す
    func markFailed() {
        failed = true
    }

    /// 止めた後: 仕上げた文（できなければ nil）と全文。区切りの文字起こしに失敗していたら、録音全体から文字にし直す
    func finish(fullFile: URL, seconds: Double) async throws -> (text: String?, transcript: String) {
        await chain?.value
        if failed || transcript.isEmpty {
            transcript = try await KoeDevice.transcribe(fullFile, seconds: seconds).text
            pending = transcript
            notes = []
            seen = KoeSeen()
            skipped = 0
        }
        guard !transcript.isEmpty else { return (nil, "") }
        return (await summarize(allowLocal: true), transcript)
    }

    /// 文字起こし済みの文（履歴の「形を変える」）をこの形にする
    static func make(from text: String, style: Style) async -> String? {
        let m = KoeMinutes(style: style)
        m.transcript = text
        m.pending = text
        return await m.summarize(allowLocal: true)
    }

    /// 止めた後（か履歴から）: 画面を開いていれば高性能モデルも使う。録音中に抜き出した分はそのまま使う
    private func summarize(allowLocal: Bool) async -> String? {
        engine = KoeLLM.pick(allowLocal: allowLocal)
        // 1 回で仕上げる: クラウドで収まる話と、短い話（端末内の議事録は、形が崩れないように組み立てる）
        while transcript.count <= engine.oneShotChars, engine == .cloud || (notes.isEmpty && (style != .minutes || template != nil)) {
            if let text = await oneShot() { return text }
            guard let n = KoeLLM.next(after: engine, allowLocal: allowLocal) else { return nil }
            engine = n
        }
        await extractPending(all: true)
        guard pending.isEmpty else { return nil }
        let found = notes.filter { !$0.isEmpty }
        // 抜き出せる項目が無い短い話（ひと言のメモなど）は、そのまま 1 回で
        if found.isEmpty { return transcript.count <= engine.oneShotChars ? await oneShot() : nil }
        var text = await assemble(found, allowLocal: allowLocal)
        if skipped > 0 { text += "\n\n（\(skipped) か所は読み取れませんでした。全文は「原文に戻す」で見られます）" }
        return text
    }

    private func oneShot() async -> String? {
        await KoeLLM.respond(engine, instructions: instructions, prompt: "文字起こし:\n" + transcript,
                             seconds: 90, maxTokens: engine.maxTokens)
    }

    private static let extractInstructions = """
        あなたは会議の記録係です。文字起こし（音声認識の誤りがある）の一部から、話されたことを抜き出します。
        各項目は、何がどうなのか分かる整った 1 文（15〜60 字）にします。数値・期限・型番・名前はそのまま残します。
        あいさつ・相づち・雑談は入れません。話に無いことは書きません。決定ややることがはっきり話されていなければ書きません。
        """

    /// たまった分を区切りの大きさごとに抜き出す（all なら端数も）。録音中に失敗したら残しておき、あとでやり直す
    private func extractPending(all: Bool) async {
        while true {
            // クラウドで 1 回に収まるうちは、抜き出さない（最後に全文から仕上げる）
            if !all, engine == .cloud, transcript.count <= engine.oneShotChars { return }
            let parts = KoeNotesFormat.split(pending, size: engine.chunkChars)
            guard let part = parts.first, all || parts.count > 1 else { return }
            if let found = await extract(part) {
                for n in found { notes.append(KoeNotesFormat.clean(n, source: part, seen: &seen)) }
            } else if let n = KoeLLM.next(after: engine) {
                engine = n  // 使えなかった（画面を閉じた・時間切れ・クラウドの失敗）: 次の候補の大きさで区切り直す
                continue
            } else if all {
                skipped += 1
            } else {
                return
            }
            pending.removeFirst(part.count)
        }
    }

    /// 1 区切り分を抜き出す。失敗したら半分ずつにしてもう一度（長すぎる・一部の言葉で断られることがある）
    private func extract(_ part: String) async -> [KoeNotes]? {
        let instructions = Self.extractInstructions + (extra.isEmpty ? "" : "\n追加の指示: \(extra)")
        func ask(_ text: String) async -> [KoeNotes]? {
            await KoeLLM.extract(engine, instructions: instructions, prompt: "文字起こし:\n" + text, seconds: 60)
        }
        if let found = await ask(part) { return found }
        guard part.count > 200 else { return nil }
        var merged: [KoeNotes] = []
        var missed = false
        for half in KoeNotesFormat.split(part, size: part.count / 2 + 1) {
            if let found = await ask(half) { merged += found } else { missed = true }
        }
        if merged.isEmpty { return nil }
        if missed { skipped += 1 }
        return merged
    }

    /// 仕上げの文を書かせる。使えなければ次の AI で（渡す材料はその AI の量で作り直す）
    private func write(_ instructions: String, maxTokens: Int? = nil, allowLocal: Bool,
                       prompt: (KoeLLM.Engine) -> String) async -> String? {
        while true {
            if let text = await KoeLLM.respond(engine, instructions: instructions, prompt: prompt(engine), seconds: 90,
                                               maxTokens: maxTokens ?? engine.maxTokens) {
                return text
            }
            guard let n = KoeLLM.next(after: engine, allowLocal: allowLocal) else { return nil }
            engine = n
        }
    }

    /// 抜き出した項目を仕上げの形にする
    private func assemble(_ found: [KoeNotes], allowLocal: Bool) async -> String {
        // クラウドは AI に書かせる（指示や形を守れる）。端末内は、テンプレートか指示のあるメールだけ
        var note = ""
        let direct = template != nil || (style == .email && !extra.isEmpty)
        if engine == .cloud || direct {
            var all = ""
            var cut = false  // 材料に入りきらなかった項目がある
            if let text = await write(instructions, allowLocal: allowLocal, prompt: { engine in
                all = KoeNotesFormat.material(found, limit: engine.oneShotChars)
                cut = all.split(separator: "\n").count < found.reduce(0) { $0 + $1.points.count + $1.decisions.count + $1.todos.count + $1.open.count }
                return "打ち合わせから抜き出した項目:\n" + all
            }), direct || engine == .cloud {  // クラウドが失敗して端末内に下がった返事は使わず、下の組み立てにする
                // 端末内は一度に読める量が少ないので、入りきらないときは全部の項目を後ろに付ける
                return cut ? text + "\n\n■ 抜き出した項目（すべて）\n\n" + KoeNotesFormat.bullets(found) : text
            }
            if template != nil { note = "（テンプレートの形にできなかったので、基本の形にしました）\n\n" }
        }
        let added = extra.isEmpty ? "" : "\n追加の指示: \(extra)"
        func overview() async -> String {
            await write("あなたは記録係です。打ち合わせから抜き出した項目を読み、何を話した打ち合わせかを 3 文以内で書きます。項目に無いことは書きません。文章だけを返します。" + added,
                        maxTokens: 300, allowLocal: allowLocal) { KoeNotesFormat.material(found, limit: $0.chunkChars) } ?? ""
        }
        switch style {
        case .minutes:
            return note + KoeNotesFormat.minutes(found, overview: await overview())
        case .bullets:
            return note + KoeNotesFormat.bullets(found)
        case .summary:
            var paragraphs: [String] = []
            for group in KoeNotesFormat.groups(found, size: engine.chunkChars) {
                let p = await write("あなたは記録係です。打ち合わせの項目を、2〜4 文の読みやすい文章にまとめます。項目に無いことは書きません。文章だけを返します。" + added,
                                    maxTokens: 400, allowLocal: allowLocal) { _ in group }
                paragraphs.append(p ?? group)  // まとめられなかった分は項目のまま残す
            }
            return note + paragraphs.joined(separator: "\n\n")
        case .email:
            let title = await write("打ち合わせの項目を読み、内容を表すメールの件名を 20 字以内で 1 つだけ返します。",
                                    maxTokens: 60, allowLocal: allowLocal) { _ in KoeNotesFormat.material(found, limit: 800) } ?? ""
            let subject = String((title.split(whereSeparator: \.isNewline).first ?? "").replacingOccurrences(of: "件名:", with: "")
                .replacingOccurrences(of: "件名：", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " 　「」\"*")).prefix(40))
            return note + KoeNotesFormat.email(found, subject: subject, overview: await overview())
        }
    }
}
