// KoeNotesFormat（長い話の項目の整理と組み立て）の確認。CI（build-store.yml）で次のように動かす:
//   swiftc MainApp/Features/Koe/KoeNotesFormat.swift scripts/koe-notes-check/main.swift -o notes-check && ./notes-check

// 分ける: 大きさを超えない・つなげると元に戻る
let text = String(repeating: "今日は新しい装置の話をします。次の打ち合わせは来週です。", count: 20) + String(repeating: "あ", count: 130)
let parts = KoeNotesFormat.split(text, size: 100)
precondition(parts.joined() == text)
precondition(parts.allSatisfy { $0.count <= 100 }, "\(parts.map(\.count))")

// 読む
let parsed = KoeNotesFormat.parse("話題: 装置の導入\n・要点: 新しい装置は来年の夏に入れる\n**決定**： 見積もりは1月に出す\nやること:\n・図面を送る\n未定: 設置する場所は決まっていない\n話題: 費用\n要点: 費用は別に相談する")
precondition(parsed.count == 2, "\(parsed)")
let n = parsed[0]
precondition(n.topic == "装置の導入" && n.points.count == 1 && n.decisions.count == 1 && n.todos == ["図面を送る"] && n.open.count == 1, "\(n)")
precondition(parsed[1].topic == "費用" && parsed[1].points.count == 1)
precondition(KoeNotesFormat.parse("すみません、できません").isEmpty)

// 整える: 元に無い話・指示の写し・単語だけ・重なりを落とす
let source = "新しい装置は来年の夏に入れます。見積もりは1月に出します。設置する場所はまだ決まっていないんですけど。"
var seen = KoeSeen()
let cleaned = KoeNotesFormat.clean(
    KoeNotes(topic: "装置の導入",
             points: ["新しい装置は来年の夏に入れる", "新しい装置は来年の夏に入れる。", "大事な事実・要望・条件", "装置", "社員旅行の行き先は北海道になった",
                      "場所は決まっていないんですけど"],
             decisions: ["見積もりは1月に出す"]),
    source: source, seen: &seen)
precondition(cleaned.points == ["新しい装置は来年の夏に入れる"], "\(cleaned.points)")
precondition(cleaned.decisions == ["見積もりは1月に出す"] && cleaned.topic == "装置の導入", "\(cleaned)")

// 日付・数値・相手だけが違うものと、短い決定は残す。要点と同じ文の決定は消えない
let s2 = "見積書は12月20日に出す。見積書は1月20日に出す。A社向けの試作品は来週発送する。B社向けの試作品は来週発送する。A案に決定。図面を送る。"
var seen2 = KoeSeen()
let first = KoeNotesFormat.clean(KoeNotes(points: ["A社向けの試作品は来週発送する", "B社向けの試作品は来週発送する"]), source: s2, seen: &seen2)
let second = KoeNotesFormat.clean(KoeNotes(decisions: ["A社向けの試作品は来週発送する", "A案に決定"],
                                           todos: ["見積書は12月20日に出す", "見積書は1月20日に出す", "図面を送る", "特になし"]),
                                  source: s2, seen: &seen2)
precondition(first.points.count == 2 && second.decisions.count == 2 && second.todos.count == 3, "\(first) \(second)")

// 組み立てる: 形がいつも同じ・中身が落ちない
let minutes = KoeNotesFormat.minutes([cleaned], overview: "")
for s in ["■ 話した内容\n【装置の導入】", "■ 決まったこと\n・見積もりは1月に出す", "■ やること\nなし", "■ 未決・確認すること\nなし"] {
    precondition(minutes.contains(s), minutes)
}
precondition(KoeNotesFormat.bullets([cleaned]).contains("・新しい装置は来年の夏に入れる"))
precondition(KoeNotesFormat.email([cleaned], subject: "", overview: "").hasPrefix("件名: "))

// 材料: 大きさを守り、決定を必ず入れる
let many = (0..<200).map { KoeNotes(topic: "t", points: ["要点の番号は\($0)番です"], decisions: $0 == 199 ? ["最後に決まった大事なこと"] : []) }
let material = KoeNotesFormat.material(many, limit: 600)
precondition(material.count <= 600 && material.contains("最後に決まった大事なこと") && material.contains("番号は0番"), material)
precondition(KoeNotesFormat.groups(many, size: 500).allSatisfy { $0.count <= 500 })

print("koe-notes ok")
