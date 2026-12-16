//
//  KoeHistory.swift
//  koe: 文字起こしの履歴。この iPhone の中だけに保存する（PC につながっていなくても振り返れる）
//

import Foundation
import UIKit

struct KoeEntry: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    var text: String
    var mode: String        // 整え方（koe-desk が返した名前。例:「整文（おまかせ）」）
    let seconds: Double     // 録音の長さ
    var serverID: Int?      // koe-desk の履歴の番号（あとから形を変えるのに使う）
    var raw: String?        // 整える前の文字起こし（この iPhone で整えたときだけ。元に戻すのに使う）
    var audio: String?      // 文字起こしできなかった録音のファイル名（やり直すと消える）
    var file: String?       // 設定で選んだフォルダに書き出したときのファイル名（形を変えたら同じファイルを上書きする。KoeExport）

    /// 一覧の 2 行目:「14:03・議事録・32分」
    var meta: String {
        var parts = [date.formatted(date: .omitted, time: .shortened), mode]
        if seconds >= 1 {
            parts.append(Duration.seconds(seconds.rounded()).formatted(
                .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)))
        }
        return parts.joined(separator: "・")
    }

    /// 共有するときの件名（メールの件名などに使われる）
    var shareTitle: String {
        "\(mode)（\(date.formatted(date: .numeric, time: .shortened))）"
    }
}

@MainActor
final class KoeHistory: ObservableObject {
    static let shared = KoeHistory()

    @Published private(set) var items: [KoeEntry] = []  // 新しい順

    private static let limit = 500
    private let url = URL.applicationSupportDirectory.appending(path: "koe-history.json")
    /// 1 つ前に保存できた履歴（本体が読めなくなったときに戻す）
    private var backupURL: URL { url.deletingLastPathComponent().appending(path: "koe-history.backup.json") }
    /// 読めなかったときは、空の履歴で上書きして消してしまわないよう、保存を止める（直せるまで）
    private var saveBlocked = false
    /// いまの保存ファイルが読めると分かっているか（読めるときだけ、書く前に 1 つ前の保存として写す）
    private var fileIsGood = false

    private init() {
        items = load()
    }

    /// 履歴を読む。壊れていたら、読める記録だけ拾い、それも無理なら 1 つ前の保存から戻す。
    /// 戻せなかったファイルは消さずに別名で残す（あとで調べたり、手で戻したりできるように）
    private func load() -> [KoeEntry] {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return Self.decode(backupURL) ?? [] }
        if let saved = Self.decode(url) {
            fileIsGood = true
            return saved
        }
        let broken = url.deletingLastPathComponent().appending(path: "koe-history.broken-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.copyItem(at: url, to: broken)
        if let partial = Self.decodeLossy(url), !partial.isEmpty {
            Self.note("履歴の一部が読めなかったので、読める \(partial.count) 件で続けます（元のファイルは別名で残しました）")
            return partial
        }
        if let backup = Self.decode(backupURL) {
            Self.note("履歴が読めなかったので、1 つ前の保存（\(backup.count) 件）から戻しました（元のファイルは別名で残しました）")
            return backup
        }
        saveBlocked = !FileManager.default.fileExists(atPath: broken.path(percentEncoded: false))  // 別名で残せなかったときは上書きしない
        Self.note(saveBlocked ? "履歴を読めず、別名でも残せなかったので、上書きしないよう保存を止めています" : "履歴を読めませんでした（元のファイルは別名で残しました）")
        return []
    }

    /// 動作ログに残す（起動の途中で KoeRecorder を作り合わないよう、あとで書く）
    private static func note(_ s: String) {
        Task { @MainActor in KoeRecorder.shared.log(s) }
    }

    private static func decode(_ file: URL) -> [KoeEntry]? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode([KoeEntry].self, from: data)
    }

    /// 1 件ずつ読み、読めない記録だけ飛ばす
    private static func decodeLossy(_ file: URL) -> [KoeEntry]? {
        struct Maybe: Decodable {
            let entry: KoeEntry?
            init(from decoder: Decoder) throws { entry = try? KoeEntry(from: decoder) }
        }
        guard let data = try? Data(contentsOf: file),
              let list = try? JSONDecoder().decode([Maybe].self, from: data) else { return nil }
        return list.compactMap(\.entry)
    }

    /// キーボードの上の段（履歴・モード選択）に渡す中身。キーボードが本体の窓口（KoeLocalServer）へ取りに来る。
    /// 形は AzooKeyCore/Sources/KeyboardViews/View/KeyboardBar/KoeBar.swift の KoeKeyboardStore.Shared と同じ
    func sharedJSON() -> Data? {
        struct Item: Encodable { let text: String; let date: Date }
        struct Mode: Encodable { let id: String; let name: String }
        struct Shared: Encodable { let history: [Item]; let modes: [Mode]; let mode: String; let modeAt: Date }
        let shared = Shared(history: items.filter { !$0.text.isEmpty }.prefix(30).map { Item(text: $0.text, date: $0.date) },
                            modes: KoeSettings.cachedModes.map { Mode(id: $0.id, name: $0.name) },
                            mode: KoeSettings.mode,
                            modeAt: Date(timeIntervalSince1970: KoeKeys.defaults.double(forKey: KoeKeys.modeAt)))
        return try? JSONEncoder().encode(shared)
    }

    static func audioURL(_ name: String) -> URL {
        URL.applicationSupportDirectory.appending(path: "koe-audio/\(name)")
    }

    func add(text: String, mode: String, seconds: Double, serverID: Int?, raw: String?) {
        insert(KoeEntry(id: UUID(), date: Date(), text: text, mode: mode, seconds: seconds, serverID: serverID, raw: raw))
    }

    /// 文字起こしできなかった録音を残す（一時フォルダから移す）。残せたら true
    func keepUnsent(_ file: URL, seconds: Double) -> Bool {
        let name = "\(UUID().uuidString).m4a"
        let dest = Self.audioURL(name)
        do {
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: file, to: dest)
        } catch {
            return false
        }
        insert(KoeEntry(id: UUID(), date: Date(), text: "", mode: "文字起こし前", seconds: seconds, serverID: nil, audio: name))
        return true
    }

    /// やり直せたとき: 本文を入れて、残しておいた録音を消す
    func resolve(_ id: UUID, text: String, mode: String, serverID: Int?, raw: String?) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        removeAudio(items[i])
        items[i].text = text
        items[i].mode = mode
        items[i].serverID = serverID
        items[i].raw = raw
        items[i].audio = nil
        save()
        KoeExport.save(id)
    }

    /// 書き出したファイルの名前を覚える（KoeExport から）
    func setFile(_ id: UUID, name: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].file = name
        save()
    }

    private func insert(_ e: KoeEntry) {
        items.insert(e, at: 0)
        while items.count > Self.limit { removeAudio(items.removeLast()) }
        save()
        if !e.text.isEmpty { KoeExport.save(e.id) }
    }

    private func removeAudio(_ e: KoeEntry) {
        if let a = e.audio { try? FileManager.default.removeItem(at: Self.audioURL(a)) }
    }

    /// あとから形を変えたとき（koe-desk に原文が残っているので、「そのまま」を選べば元に戻せる）
    func update(_ id: UUID, text: String, mode: String, raw: String? = nil) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].text = text
        items[i].mode = mode
        if let raw { items[i].raw = raw }
        save()
        KoeExport.save(id)
    }

    func delete(_ id: UUID) {
        if let e = items.first(where: { $0.id == id }) { removeAudio(e) }
        items.removeAll { $0.id == id }
        save()
    }

    private func save() {
        KoeLocalServer.shared.publishShared()  // ストア版: キーボードの履歴を App Group で置き直す（個人版は何もしない）
        guard !saveBlocked else {
            KoeRecorder.shared.log("前の履歴を残せていないので、履歴の保存を止めています")
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(items)
            // 書く前に、いまの保存が読めると分かっていれば 1 つ前の保存として写しておく（途中で壊れても戻せるように）
            if fileIsGood {
                try? FileManager.default.removeItem(at: backupURL)
                try? FileManager.default.copyItem(at: url, to: backupURL)
            }
            // 画面ロック中に結果が届いても書けるように「最初のロック解除まで」の保護にする
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            fileIsGood = true
        } catch {
            KoeRecorder.shared.log("履歴を保存できませんでした: \(error.localizedDescription)")
        }
    }
}

/// 履歴の「形を変える」「やり直す」の進み具合。全文の画面ではなくここで持つので、ほかの画面に移っても処理は続き、
/// 戻ったときも進み具合と結果が見える（同じ記録を二重に始めない）。KoeStyle を裏に回したときは、少しだけ（約 30 秒）動き続ける時間をもらい、
/// 裏で終わったら通知で知らせる
@MainActor
final class KoeJobs: ObservableObject {
    static let shared = KoeJobs()

    /// 進行中の案内（記録の ID ごと）
    @Published private(set) var working: [UUID: String] = [:]
    /// 最後にできなかったときの案内（次に始めたら消える）
    @Published private(set) var failures: [UUID: String] = [:]

    private init() {}

    /// work は、できたら nil を、できなければ画面に出す案内を返す。done は裏で終わったときに通知する文
    func start(_ id: UUID, message: String, done: String, work: @escaping @MainActor @Sendable () async -> String?) {
        guard working[id] == nil else { return }
        working[id] = message
        failures[id] = nil
        let bg = BackgroundTaskBox()
        bg.id = UIApplication.shared.beginBackgroundTask(withName: "koe-reshape") {
            // メインスレッドで呼ばれる。すぐ返さないと iOS にアプリごと終了させられる
            MainActor.assumeIsolated { bg.end() }
        }
        Task {
            let failure = await work()
            self.working[id] = nil
            self.failures[id] = failure
            if UIApplication.shared.applicationState != .active {
                KoeRecorder.shared.notify(title: "KoeStyle", body: failure ?? done)
            }
            bg.end()
        }
    }
}
