//
//  KoeMinutes.swift
//  KoeStyle: この iPhone の中で議事録をつくる。録音しながら数分ごとの区切りを文字にし、たまったら（約 1,500 字）
//  その部分を要約しておく。止めたら残りを要約し、区切りの要約をまとめ直して議事録の形にする。
//  区切りの処理が失敗したとき（裏での制限など）は、止めた後に録音全体からやり直す
//

import Foundation

@available(iOS 26, *)
@MainActor
final class KoeMinutes {
    private var transcript = ""   // 全文
    private var pending = ""      // まだ要約していない分
    private var notes: [String] = []  // 区切りの要約
    private var failed = false
    private var chain: Task<Void, Never>?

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
                await summarizePending(all: false)
            } catch {
                failed = true
            }
        }
    }

    /// 止めた後: 議事録（要約できなければ nil）と全文。区切りの文字起こしに失敗していたら、録音全体から文字にし直す
    func finish(fullFile: URL, seconds: Double) async throws -> (minutes: String?, transcript: String) {
        await chain?.value
        if failed || transcript.isEmpty {
            transcript = try await KoeDevice.transcribe(fullFile, seconds: seconds)
            pending = transcript
            notes = []
        }
        guard !transcript.isEmpty else { return (nil, "") }
        return (await summarize(), transcript)
    }

    /// 文字起こし済みの文（履歴から「議事録にする」）を議事録にする
    static func make(from text: String) async -> String? {
        let m = KoeMinutes()
        m.transcript = text
        m.pending = text
        return await m.summarize()
    }

    private func summarize() async -> String? {
        await summarizePending(all: true)
        guard pending.isEmpty, !notes.isEmpty else { return nil }
        return await Self.combine(notes)
    }

    /// たまった分を区切りの大きさごとに要約する（all なら端数も）。失敗したら残しておき、あとでやり直す
    private func summarizePending(all: Bool) async {
        let size = KoeLLM.chunkChars
        while pending.count >= size || (all && !pending.isEmpty) {
            let part = String(pending.prefix(size))
            guard let note = await Self.note(part, previous: notes.last) else { return }
            notes.append(note)
            pending.removeFirst(part.count)
        }
    }

    private static let noteInstructions = """
        あなたは会議の記録係です。会議の文字起こしの一部を受け取り、その部分を短い箇条書きにまとめます。
        要点、決まったこと、やること（担当や期限が分かれば）を書きます。文字起こしに無いことは書きません。箇条書きだけを返します。
        """

    private static let finalInstructions = """
        あなたは会議の記録係です。会議を区切りごとに要約したものを受け取り、議事録にまとめます。次の形だけを返します。
        ■ 要点
        ・…
        ■ 決まったこと
        ・…
        ■ やること
        ・…（担当・期限が分かれば書く）
        後の区切りで覆った内容は、後のほうを採用します。要約に無いことは書きません。当てはまるものが無い項目は「なし」と書きます。
        """

    private static func note(_ part: String, previous: String?) async -> String? {
        let context = previous.map { "直前までの要約:\n\($0)\n\n" } ?? ""
        return await KoeLLM.respond(instructions: noteInstructions, prompt: "\(context)文字起こし（続き）:\n\(part)",
                                    seconds: 60, maxTokens: 500)
    }

    /// 区切りの要約をまとめる。一度に入りきらなければ、いくつかずつまとめてから（2 段以上）
    private static func combine(_ notes: [String]) async -> String? {
        let size = await KoeLLM.chunkChars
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
                guard let merged = await KoeLLM.respond(instructions: noteInstructions,
                                                        prompt: "会議の区切りごとの要約（続き）:\n" + g.joined(separator: "\n"),
                                                        seconds: 60, maxTokens: 500) else { return nil }
                next.append(merged)
            }
            parts = next
        }
        return await KoeLLM.respond(instructions: finalInstructions, prompt: "区切りごとの要約:\n" + parts.joined(separator: "\n\n"),
                                    seconds: 90, maxTokens: 1200)
    }
}
