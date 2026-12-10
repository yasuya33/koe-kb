//
//  KoeTemplates.swift
//  KoeStyle: 議事録・箇条書き・要約・メールの「テンプレート（出力の形）」と「追加の指示」。
//  ストア版はクラウドのプランの人だけが使える（解約したら、保存した内容は残して使わない）。個人版はいつでも使える
//

import Foundation

struct KoeTemplate: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    /// KoeMinutes.Style の rawValue
    var style: String
    var name: String
    /// 出力の形（この通りに書かせる）
    var body: String
}

enum KoeTemplates {
    /// 追加の指示とテンプレートの長さの上限（端末内の AI は一度に読める量が少ない）
    static let maxExtra = 300
    static let maxBody = 600

    static var unlocked: Bool {
        #if KOE_STORE
        KoeSubscription.cachedActive
        #else
        true
        #endif
    }

    /// 最初から入っている見本
    private static let samples = [
        // ID は固定（起動のたびに変わると、選んだ見本が外れる）
        KoeTemplate(id: UUID(uuidString: "6B0E3A10-0000-4000-8000-000000000001")!, style: "minutes", name: "お客様との打ち合わせ", body: """
            ■ 打ち合わせの目的
            ■ お客様の要望
            ■ 当社の回答・提案
            ■ 決まったこと
            ■ 次回までの宿題（担当・期限）
            """),
        KoeTemplate(id: UUID(uuidString: "6B0E3A10-0000-4000-8000-000000000002")!, style: "email", name: "打ち合わせのお礼", body: """
            件名: 打ち合わせのお礼
            〇〇様
            お礼のあいさつ
            打ち合わせで確認した内容（箇条書き）
            今後の進め方
            結びのあいさつ
            """),
    ]

    private static var defaults: UserDefaults { .standard }

    static var all: [KoeTemplate] {
        get {
            guard let d = defaults.data(forKey: "koe.templates") else { return samples }
            return (try? JSONDecoder().decode([KoeTemplate].self, from: d)) ?? samples
        }
        set { if let d = try? JSONEncoder().encode(newValue) { defaults.set(d, forKey: "koe.templates") } }
    }

    static func selectedID(_ style: String) -> UUID? {
        defaults.string(forKey: "koe.template.\(style)").flatMap(UUID.init(uuidString:))
    }

    static func select(_ id: UUID?, style: String) {
        defaults.set(id?.uuidString, forKey: "koe.template.\(style)")
    }

    static func selected(_ style: String) -> KoeTemplate? {
        selectedID(style).flatMap { id in all.first { $0.id == id && $0.style == style && !$0.body.isEmpty } }
    }

    static func extra(_ style: String) -> String { defaults.string(forKey: "koe.extra.\(style)") ?? "" }

    static func setExtra(_ text: String, style: String) {
        defaults.set(String(text.prefix(maxExtra)), forKey: "koe.extra.\(style)")
    }
}
