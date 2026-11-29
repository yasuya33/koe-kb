//
//  KoeHistory.swift
//  koe: 文字起こしの履歴。この iPhone の中だけに保存する（PC につながっていなくても振り返れる）
//

import Foundation

struct KoeEntry: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    var text: String
    var mode: String        // 整え方（koe-desk が返した名前。例:「整文（おまかせ）」）
    let seconds: Double     // 録音の長さ
    let serverID: Int?      // koe-desk の履歴の番号（あとから形を変えるのに使う）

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

    private init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([KoeEntry].self, from: data) {
            items = saved
        }
    }

    func add(text: String, mode: String, seconds: Double, serverID: Int?) {
        items.insert(KoeEntry(id: UUID(), date: Date(), text: text, mode: mode, seconds: seconds, serverID: serverID), at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    /// あとから形を変えたとき（koe-desk に原文が残っているので、「そのまま」を選べば元に戻せる）
    func update(_ id: UUID, text: String, mode: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].text = text
        items[i].mode = mode
        save()
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // 画面ロック中に結果が届いても書けるように「最初のロック解除まで」の保護にする
            try JSONEncoder().encode(items).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            KoeRecorder.shared.log("履歴を保存できませんでした: \(error.localizedDescription)")
        }
    }
}
