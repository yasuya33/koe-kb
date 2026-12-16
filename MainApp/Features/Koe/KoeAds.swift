//
//  KoeAds.swift
//  KoeStyle（ストア版）: ホーム画面の下の広告（AdMob のバナー）。プラン（クラウド・広告なし）を買った人には出さない。
//  パーソナライズしない広告だけを頼む（npa=1）。IDFA を使わないので、トラッキングの許可（ATT）は出さない。
//  キーボードの中には出さない（App Store の審査ガイドライン 4.4: 拡張機能に広告を入れない）
//  広告が届かないと場所ごと消えるので、出さなかった・届かなかった理由を動作ログ（KoeRecorder.log）に残す。
//  動作ログは TestFlight・Xcode のビルドの設定に出て、本番ではお問い合わせに添えたときだけ届く
//

#if KOE_STORE
import GoogleMobileAds
import SwiftUI

enum KoeAds {
    /// バナーの広告ユニット ID（Info.plist の KoeAdUnitID。リリースのときに Variables から入れる。空なら広告を出さない）
    static var unitID: String? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "KoeAdUnitID") as? String,
              id.hasPrefix("ca-app-pub-") else { return nil }
        return id
    }
    static var enabled: Bool { unitID != nil }

    @MainActor private static var started = false

    /// SDK を始める（広告を出す人だけ。プランを買った人の端末では SDK を動かさない）
    @MainActor static func startIfNeeded() {
        guard !started else { return }
        started = true
        log("SDK を始める（アプリ ID \(appIDTail)）")
        MobileAds.shared.start()
    }

    /// 動作ログに「広告: 」を付けて残す。同じ内容が続くときは 1 回だけ
    @MainActor private static var last = ""
    @MainActor static func log(_ s: String) {
        guard s != last else { return }
        last = s
        KoeRecorder.shared.log("広告: " + s)
    }

    /// ID は公開してよい値だが、ログには末尾だけ出す（どの ID が入ったかの見分けには足りる）
    static func tail(_ id: String) -> String { "…" + String(id.suffix(6)) }
    static var appIDTail: String {
        (Bundle.main.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String).map(tail) ?? "なし"
    }

    /// 届かなかった理由。AdMob のエラー番号と Google の文言をそのまま残す（例: No ad to show、Account not approved yet）
    static func describe(_ error: any Error) -> String {
        let e = error as NSError
        let hint: String
        switch e.code {
        case 1: hint = "広告の在庫なし（AdMob の審査前・App Store と未リンク・新しい広告ユニットで多い）"
        case 0: hint = "要求が正しくない（ID の設定やアカウントの状態）"
        case 2: hint = "ネットにつながらない"
        case 3: hint = "Google のサーバーの応答が正しくない"
        case 8: hint = "アプリ ID が正しくない"
        case 9: hint = "広告ユニット ID が正しくない"
        default: hint = "その他"
        }
        return "届かなかった（\(e.domain) \(e.code) \(hint)）: \(e.localizedDescription)"
    }

    /// パーソナライズしない広告の要求
    static func request() -> Request {
        let extras = Extras()
        extras.additionalParameters = ["npa": "1"]
        let request = Request()
        request.register(extras)
        return request
    }
}

/// 画面の幅に合わせたバナー。読み込めなかったときは場所を取らない
struct KoeAdBanner: View {
    @ObservedObject private var sub = KoeSubscription.shared
    @State private var loaded = false
    @State private var width: CGFloat = 0

    /// 広告を出さないときの理由（出すときは nil）
    private var skipReason: String? {
        if KoeAds.unitID == nil { return "広告ユニット ID が入っていないので出さない" }
        if !sub.checked { return "購入の状態を確かめるまで待つ" }
        if sub.adFree { return "プランがあるので出さない" }
        return nil
    }

    var body: some View {
        content.task(id: skipReason ?? "") {
            if let r = skipReason { KoeAds.log(r) }
        }
    }

    @ViewBuilder private var content: some View {
        // 購入の状態を確かめ終えてから出す（プランを持つ人の端末で SDK を動かさない）
        if sub.checked, !sub.adFree, let unitID = KoeAds.unitID {
            let size = currentOrientationAnchoredAdaptiveBanner(width: max(width, 320))
            BannerContainer(unitID: unitID, size: size, loaded: $loaded)
                .frame(width: size.size.width, height: loaded ? size.size.height : 0)
                // 届くまでは見えないうえに触れないようにする。.clipped() は描画を切るだけで、タッチは切らない。
                // 届いていないバナーが高さ 0 の枠からはみ出して、すぐ上の「プランを見る」のタッチを奪っていた（1.1 ビルド 27 まで）
                .opacity(loaded ? 1 : 0)
                .allowsHitTesting(loaded)
                .frame(maxWidth: .infinity)
                .clipped()
                .padding(.top, loaded ? 10 : 0)  // 結果のコピー・共有のボタンと離す（押し間違いを誘わない）
                .background(GeometryReader { geo in Color.clear.onAppear { width = geo.size.width }.onChange(of: geo.size.width) { _, w in width = w } })
                .onAppear { KoeAds.startIfNeeded() }
        } else {
            Color.clear.frame(height: 0)  // 出さないときも .task が動くように、高さ 0 の場所を置く
        }
    }
}

private struct BannerContainer: UIViewRepresentable {
    let unitID: String
    let size: AdSize
    @Binding var loaded: Bool

    /// SwiftUI の枠の大きさに合わせる（広告の大きさ（intrinsicContentSize）で枠の外にはみ出さないように）
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: BannerView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? size.size.width, height: proposal.height ?? size.size.height)
    }

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: size)
        banner.adUnitID = unitID
        banner.delegate = context.coordinator
        KoeAds.log("読み込みを頼んだ（広告ユニット \(KoeAds.tail(unitID))、幅 \(Int(size.size.width))）")
        banner.load(KoeAds.request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {
        // 回転・画面分割で幅が変わったら、大きさを合わせ直す
        if !CGSizeEqualToSize(uiView.adSize.size, size.size) { uiView.adSize = size }
    }

    func makeCoordinator() -> Coordinator { Coordinator(loaded: $loaded) }

    final class Coordinator: NSObject, BannerViewDelegate {
        let loaded: Binding<Bool>
        init(loaded: Binding<Bool>) { self.loaded = loaded }

        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            loaded.wrappedValue = true
            Task { @MainActor in KoeAds.log("届いて表示した") }
        }
        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: any Error) {
            loaded.wrappedValue = false
            let message = KoeAds.describe(error)
            Task { @MainActor in KoeAds.log(message) }
        }
    }
}
#endif
