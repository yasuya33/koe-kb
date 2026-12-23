// KoePolishCheck（整形の結果が元から離れていないか）の確認。CI（build-store.yml）で次のように動かす:
//   swiftc MainApp/Features/Koe/KoePolishCheck.swift scripts/koe-polish-check/main.swift -o polish-check && ./polish-check

func check(_ expected: Bool, _ raw: String, _ polished: String) {
    let got = KoePolishCheck.isFaithful(raw: raw, polished: polished)
    precondition(got == expected, "\(raw) → \(polished): \(got)")
}

// 使ってよい: 言いよどみを除いた・句読点を付けた・変えていない
check(true, "えーと明日の会議は三時からでお願いします", "明日の会議は三時からでお願いします。")
check(true, "あの資料なんですけど今日中に送ってもらえますか", "資料なんですけど、今日中に送ってもらえますか？")
check(true, "えっとあの了解です", "了解です。")
check(true, "了解です", "了解です")
// 使わない: 質問に答えた・要約した・作り話を足した・後半を落とした・数字や否定や疑問を変えた・空
check(false, "明日の天気を教えて", "明日の天気は晴れで、最高気温は二十度の予報です。")
check(false, "今日は朝から会議が続いていて昼ごはんを食べる時間もなくて夕方にやっと休めました", "今日は忙しかった。")
check(false, "ありがとうございます", "ありがとうございます。何かお手伝いできることがあれば、いつでもお知らせください。")
check(false, "牛乳と卵とパンを買って帰りに郵便局で荷物を出してそれから銀行に寄ってください", "牛乳と卵とパンを買って、帰りに郵便局で荷物を出して。")
check(false, "明日は休みですか", "明日は休みです。")
check(false, "その日は参加できない", "その日は参加できる。")
check(false, "締め切りは十日です", "締め切りは二十日です。")
check(false, "こんにちは", "")

// 整形を待たずに使う: 短くて直すところが無い / AI に任せる: 言いよどみ・言い直し・繰り返し・句読点なし・長い
func needs(_ expected: Bool, _ raw: String) {
    precondition(KoePolishCheck.needsPolish(raw) == expected, "needsPolish: \(raw)")
}
needs(false, "了解です")
needs(false, "明日の会議は三時からでお願いします。")
needs(false, "あ")
needs(true, "えーと、明日の会議は三時からです。")
needs(true, "三時、いや四時からでお願いします。")
needs(true, "明日明日の会議は三時からです。")
needs(true, "明日、明日の会議です。")
needs(true, "三時じゃない四時です。")
needs(true, "十時に、違う、十一時に集合です。")
needs(true, "はい、三時、ごめん四時で。")
needs(true, "あー明日行きます。")
needs(true, "明日の会議は三時からでお願いします")
needs(true, String(repeating: "今日は天気が良いです。", count: 5))
print("KoePolishCheck OK")
