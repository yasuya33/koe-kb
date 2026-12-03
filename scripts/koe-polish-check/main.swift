// KoePolishCheck（整形の結果が元から離れていないか）の確認。CI（build-store.yml）で次のように動かす:
//   swiftc MainApp/Features/Koe/KoePolishCheck.swift scripts/koe-polish-check/main.swift -o polish-check && ./polish-check

func check(_ expected: Bool, _ raw: String, _ polished: String) {
    let got = KoePolishCheck.isFaithful(raw: raw, polished: polished)
    precondition(got == expected, "\(raw) → \(polished): \(got)")
}

// 使ってよい: 言いよどみを除いた・句読点を付けた・変えていない
check(true, "えーと明日の会議は三時からでお願いします", "明日の会議は三時からでお願いします。")
check(true, "あの資料なんですけど今日中に送ってもらえますか", "資料なんですけど、今日中に送ってもらえますか？")
check(true, "了解です", "了解です")
// 使わない: 質問に答えた・要約した・作り話を足した・空
check(false, "明日の天気を教えて", "明日の天気は晴れで、最高気温は二十度の予報です。")
check(false, "今日は朝から会議が続いていて昼ごはんを食べる時間もなくて夕方にやっと休めました", "今日は忙しかった。")
check(false, "ありがとうございます", "ありがとうございます。何かお手伝いできることがあれば、いつでもお知らせください。")
check(false, "こんにちは", "")
print("KoePolishCheck OK")
