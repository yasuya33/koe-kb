//
//  KoeMinutes.swift
//  KoeStyle: この iPhone の中で、文字起こしを「議事録・箇条書き・要約・メール」の形にする。
//  一度に渡せる量（約 1,500 字）に収まればそのまま 1 回で。長い録音は、録音しながら 3 分ごとの区切りを文字にし、
//  たまったら（約 1,500 字）その部分を要約しておき、止めたら区切りの要約をまとめ直してその形にする。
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

        var instructions: String {
            let common = "受け取るのは、話した言葉の文字起こしか、長い話を区切りごとに要約したものです。後の部分で覆った内容は後のほうを採用します。話に無いことは書きません。"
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
    private var transcript = ""   // 全文
    private var pending = ""      // まだ要約していない分
    private var notes: [String] = []  // 区切りの要約
    private var failed = false
    private var chain: Task<Void, Never>?
    private var engine: KoeLLM.Engine  // 区切りの要約に使う AI（録音中は GPU を使わない: Apple の言語モデル、無い機種は Qwen を CPU で、クラウドならクラウド）

    init(style: Style) {
        self.style = style
        engine = KoeLLM.pick(allowLocal: false)
    }

    /// 録音中: 区切りのファイルを文字にし、たまった分を要約しておく（1 つずつ順に）
    func add(segment url: URL, seconds: Double) {
        let previous = chain
        chain = Task {
            await previous?.value
            defer { try? FileManager.default.removeItem(at: url) }
            guard !failed else { return }
            do {
                let text = try await KoeDevice.transcribe(url, seconds: seconds)
                transcript += text
                pending += text
                await summarizePending(all: false)  // 録音中: 画面を閉じても落ちない AI で（engine を参照）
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
            transcript = try await KoeDevice.transcribe(fullFile, seconds: seconds)
            pending = transcript
            notes = []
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

    /// 止めた後（か履歴から）: 画面を開いていれば高性能モデルも使う。録音中に要約した分はそのまま使う
    private func summarize(allowLocal: Bool) async -> String? {
        engine = KoeLLM.pick(allowLocal: allowLocal)
        // 一度に渡せる量なら、区切らずに 1 回で仕上げる
        while notes.isEmpty, pending.count <= engine.chunkChars {
            if let text = await KoeLLM.respond(engine, instructions: style.instructions, prompt: "文字起こし:\n" + pending,
                                               seconds: 60, maxTokens: 1200) {
                return text
            }
            guard let n = KoeLLM.next(after: engine, allowLocal: allowLocal) else { return nil }
            engine = n
        }
        await summarizePending(all: true)
        guard pending.isEmpty, !notes.isEmpty else { return nil }
        return await combine(notes)
    }

    /// たまった分を区切りの大きさごとに要約する（all なら端数も）。失敗したら残しておき、あとでやり直す
    private func summarizePending(all: Bool) async {
        while pending.count >= engine.chunkChars || (all && !pending.isEmpty) {
            let part = String(pending.prefix(engine.chunkChars))
            guard let note = await Self.note(part, previous: notes.last, engine) else {
                guard let n = KoeLLM.next(after: engine) else { return }
                engine = n  // 使えなかった（画面を閉じた・時間切れ・クラウドの失敗）: 次の候補の大きさで区切り直す
                continue
            }
            notes.append(note)
            pending.removeFirst(part.count)
        }
    }

    private static let noteInstructions = """
        あなたは記録係です。長い話の文字起こしの一部を受け取り、その部分を短い箇条書きにまとめます。
        要点、決まったこと、やること（担当や期限が分かれば）を、全部で 300 字以内で書きます。文字起こしに無いことは書きません。箇条書きだけを返します。
        """

    private static func note(_ part: String, previous: String?, _ engine: KoeLLM.Engine) async -> String? {
        let context = previous.map { "直前までの要約:\n\($0)\n\n" } ?? ""
        return await KoeLLM.respond(engine, instructions: noteInstructions, prompt: "\(context)文字起こし（続き）:\n\(part)",
                                    seconds: 60, maxTokens: 500)
    }

    /// 区切りの要約をまとめる。一度に入りきらなければ、いくつかずつまとめてから（2 段以上）。
    /// まとめきれなかったら、区切りの要約をつないだものを返す（全文は「元の言葉」に残る）
    private func combine(_ notes: [String]) async -> String? {
        let size = engine.chunkChars
        var parts = notes
        while parts.joined(separator: "\n").count > size, parts.count > 1 {
            var groups: [[String]] = [[]]
            for p in parts {
                if !groups[groups.count - 1].isEmpty, (groups[groups.count - 1] + [p]).joined(separator: "\n").count > size {
                    groups.append([])
                }
                groups[groups.count - 1].append(p)
            }
            guard groups.count < parts.count else { break }  // もう縮まない
            var next: [String] = []
            for g in groups {
                guard let merged = await KoeLLM.respond(engine, instructions: Self.noteInstructions,
                                                        prompt: "区切りごとの要約（続き）:\n" + g.joined(separator: "\n"),
                                                        seconds: 60, maxTokens: 500) else { return Self.fallback(parts) }
                next.append(merged)
            }
            parts = next
        }
        let joined = parts.joined(separator: "\n\n")
        guard joined.count <= size,
              let text = await KoeLLM.respond(engine, instructions: style.instructions, prompt: "区切りごとの要約:\n" + joined,
                                              seconds: 90, maxTokens: 1200) else { return Self.fallback(parts) }
        return text
    }

    /// まとめきれなかったとき: 区切りの要約をそのまま並べる
    private static func fallback(_ parts: [String]) -> String {
        "■ 区切りごとの要約（まとめきれなかったので、そのまま並べています）\n" + parts.joined(separator: "\n\n")
    }
}
