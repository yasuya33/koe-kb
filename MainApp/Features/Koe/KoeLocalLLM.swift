//
//  KoeLocalLLM.swift
//  KoeStyle: 追加で入れられる高性能モデル（Qwen3 の 4 ビット版）を、MLX でこの iPhone の中で動かす。
//  モデルは Hugging Face（mlx-community）から、設定で選んだ人だけがダウンロードする。文字起こしの文は外に出さない。
//  iOS では裏に回ったアプリは GPU を使えないので、画面を開いているときだけ使う（KoeLLM が選ぶ）
//

import Combine
import Foundation
import MLXLLM
import os
import MLXLMCommon
import Tokenizers

/// 選べる高性能モデル（Qwen3 の文字分割は、アプリにある swift-tokenizers が対応している Qwen2Tokenizer）
enum KoeLocalModel: String, CaseIterable, Identifiable, Sendable {
    case qwen3Small = "mlx-community/Qwen3-1.7B-4bit"
    case qwen3Large = "mlx-community/Qwen3-4B-4bit"

    var id: String { rawValue }
    var name: String {
        switch self {
        case .qwen3Small: "Qwen3 1.7B（約 1 GB）"
        case .qwen3Large: "Qwen3 4B（約 2.3 GB）"
        }
    }

    /// この iPhone で選べるか（本体のメモリが要る分の 2 倍以上。iPhone 11〜15 の 4〜6 GB では 1.7B だけ、8 GB の機種で 4B も）
    var fits: Bool { ProcessInfo.processInfo.physicalMemory >= memoryNeeded * 2 }

    /// 読み込んで動かすのに要りそうなメモリ（重み＋作業分の目安）
    var memoryNeeded: UInt64 {
        switch self {
        case .qwen3Small: 1_800_000_000
        case .qwen3Large: 3_500_000_000
        }
    }
}

/// ダウンロードしたモデルの置き場所（Application Support の下。iCloud のバックアップには入れない）
enum KoeModelStore {
    static func folder(_ m: KoeLocalModel) -> URL {
        URL.applicationSupportDirectory.appending(path: "koe-models/\(m.rawValue.replacingOccurrences(of: "/", with: "_"))")
    }

    static func isDownloaded(_ m: KoeLocalModel) -> Bool {
        FileManager.default.fileExists(atPath: folder(m).appending(path: ".complete").path)
    }

    static func delete(_ m: KoeLocalModel) {
        try? FileManager.default.removeItem(at: folder(m))
    }

    private struct Entry: Decodable {
        let type: String
        let path: String
        let size: Int64?
    }

    /// 設定・重み・文字分割のファイルを全部取ってくる。progress は 0〜1
    static func download(_ m: KoeLocalModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard !isDownloaded(m) else { return }
        let dir = folder(m)
        guard let list = URL(string: "https://huggingface.co/api/models/\(m.rawValue)/tree/main") else { throw KoeError.noLocalModel }
        let (data, response) = try await URLSession.shared.data(from: list)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw KoeError.server((response as? HTTPURLResponse)?.statusCode ?? 0) }
        let files = try JSONDecoder().decode([Entry].self, from: data)
            .filter { $0.type == "file" && ["json", "safetensors", "txt"].contains(($0.path as NSString).pathExtension) }
        let total = max(1, files.reduce(Int64(0)) { $0 + ($1.size ?? 0) })
        // 空き容量（残しておきたい分も見込む）
        if let free = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage, free < total + 1_000_000_000 {
            throw KoeError.noSpace
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true  // 先に付けておく（途中のファイルも iCloud のバックアップに入れない）
        var d = dir
        try? d.setResourceValues(values)
        do {
            try await fetchAll(files, of: m, into: dir, total: total, progress: progress)
        } catch {
            try? FileManager.default.removeItem(at: dir)  // 途中まで落とした分を残さない
            throw error
        }
        FileManager.default.createFile(atPath: dir.appending(path: ".complete").path, contents: nil)
    }

    private static func fetchAll(_ files: [Entry], of m: KoeLocalModel, into dir: URL, total: Int64,
                                 progress: @escaping @Sendable (Double) -> Void) async throws {
        var done: Int64 = 0
        for f in files {
            guard let url = URL(string: "https://huggingface.co/\(m.rawValue)/resolve/main/\(f.path)") else { continue }
            let base = done
            let tmp = try await fetch(url) { received in progress(Double(base + received) / Double(total)) }
            let dest = dir.appending(path: f.path)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            done += f.size ?? 0
            progress(Double(done) / Double(total))
        }
    }

    /// 進み具合を 0.5 秒ごとに知らせながら 1 ファイル取る
    private static func fetch(_ url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        final class Poller: @unchecked Sendable { var task: Task<Void, Never>? }
        let poller = Poller()
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<URL, any Error>) in
            let task = URLSession.shared.downloadTask(with: url) { tmp, response, error in
                poller.task?.cancel()
                if let error { return c.resume(throwing: error) }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let tmp, code == 200 else { return c.resume(throwing: KoeError.server(code)) }
                // 一時ファイルはこの中を出ると消されるので、先に移す
                let keep = FileManager.default.temporaryDirectory.appending(path: "koemodel-\(UUID().uuidString)")
                do {
                    try FileManager.default.moveItem(at: tmp, to: keep)
                    c.resume(returning: keep)
                } catch {
                    c.resume(throwing: error)
                }
            }
            poller.task = Task {
                while !Task.isCancelled {
                    progress(task.countOfBytesReceived)
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
            task.resume()
        }
    }
}

/// MLX の読み込みに渡す「ダウンロード係」: もう取ってあるフォルダを返す（無ければ取る）
private struct KoeModelDownloader: Downloader {
    func download(id: String, revision: String?, matching patterns: [String], useLatest: Bool,
                  progressHandler: @Sendable @escaping (Progress) -> Void) async throws -> URL {
        guard let m = KoeLocalModel(rawValue: id) else { throw KoeError.noLocalModel }
        try await KoeModelStore.download(m) { _ in }
        return KoeModelStore.folder(m)
    }
}

/// MLX の読み込みに渡す「文字分割係」: アプリにある swift-tokenizers（azooKey の変換と同じもの）で読む
private struct KoeTokenizerLoader: TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        KoeTokenizer(upstream: try await AutoTokenizer.from(modelFolder: directory))
    }
}

/// swift-tokenizers の Tokenizer を MLX の Tokenizer に合わせる
private struct KoeTokenizer: MLXLMCommon.Tokenizer, @unchecked Sendable {
    let upstream: any Tokenizers.Tokenizer

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? { upstream.convertTokenToId(token) }
    func convertIdToToken(_ id: Int) -> String? { upstream.convertIdToToken(id) }
    var bosToken: String? { upstream.bosToken }
    var eosToken: String? { upstream.eosToken }
    var unknownToken: String? { upstream.unknownToken }

    /// Qwen3 の会話の形（ChatML）を自分で組み立てる。モデルの Jinja テンプレートは使わず、「考える」部分は空にして答えだけ出させる
    func applyChatTemplate(messages: [[String: any Sendable]], tools: [[String: any Sendable]]?,
                           additionalContext: [String: any Sendable]?) throws -> [Int] {
        var text = ""
        for m in messages {
            text += "<|im_start|>\(m["role"] as? String ?? "user")\n\(m["content"] as? String ?? "")<|im_end|>\n"
        }
        text += "<|im_start|>assistant\n<think>\n\n</think>\n\n"
        return upstream.encode(text: text, addSpecialTokens: false)
    }
}

/// 読み込んだモデルを持っておく（毎回読み込むと数秒かかる）。裏に回ったら手放す
actor KoeLocalLLM {
    static let shared = KoeLocalLLM()
    private var loaded: (model: KoeLocalModel, container: ModelContainer)?
    private var loading = false

    func respond(_ model: KoeLocalModel, instructions: String, prompt: String, maxTokens: Int) async throws -> String {
        // 読み込みの途中に来た呼び出しは、読み込みが終わるのを待つ（二重に読み込まない）
        while loading { try await Task.sleep(for: .milliseconds(200)) }
        let container: ModelContainer
        if let l = loaded, l.model == model {
            container = l.container
        } else {
            loaded = nil
            // メモリが足りなければ読み込まない（iOS に強制終了されないように。呼び出し側は標準の AI に切り替える）
            guard UInt64(os_proc_available_memory()) > model.memoryNeeded else { throw KoeError.noMemory }
            loading = true
            defer { loading = false }
            container = try await loadModelContainer(from: KoeModelDownloader(), using: KoeTokenizerLoader(), id: model.rawValue)
            loaded = (model, container)
        }
        let session = ChatSession(container, instructions: instructions,
                                  generateParameters: GenerateParameters(maxTokens: maxTokens, temperature: 0.3))
        return try await session.respond(to: prompt)
    }

    func unload() {
        loaded = nil
    }
}

/// 設定画面に出すダウンロードの進み具合（シートを閉じても続く）
@MainActor
final class KoeModelDownloads: ObservableObject {
    static let shared = KoeModelDownloads()
    @Published private(set) var progress: Double?  // ダウンロード中だけ 0〜1
    @Published private(set) var model: KoeLocalModel?  // ダウンロード中のモデル
    @Published private(set) var error = ""
    @Published private(set) var version = 0        // 済み・削除で増やす（画面を描き直す）

    func start(_ m: KoeLocalModel) {
        guard progress == nil else { return }
        progress = 0
        model = m
        error = ""
        Task {
            do {
                try await KoeModelStore.download(m) { p in Task { @MainActor in KoeModelDownloads.shared.report(p) } }
            } catch {
                self.error = "ダウンロードできませんでした（\(error.localizedDescription)）。Wi-Fi につないで、画面を開いたままもう一度試してください"
            }
            progress = nil
            model = nil
            version += 1
        }
    }

    func delete(_ m: KoeLocalModel) {
        KoeModelStore.delete(m)
        version += 1
    }

    private func report(_ p: Double) {
        if progress != nil { progress = p }  // 終わった後に届いた分は無視
    }
}
