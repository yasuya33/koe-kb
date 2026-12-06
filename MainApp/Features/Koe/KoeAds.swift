//
//  KoeAds.swift
//  KoeStyle（ストア版）: ホーム画面の下の広告（AdMob のバナー）。プラン（クラウド・広告なし）を買った人には出さない。
//  パーソナライズしない広告だけを頼む（npa=1）。IDFA を使わないので、トラッキングの許可（ATT）は出さない。
//  キーボードの中には出さない（App Store の審査ガイドライン 4.4: 拡張機能に広告を入れない）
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
        MobileAds.shared.start()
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

    var body: some View {
        if !sub.adFree, let unitID = KoeAds.unitID {
            GeometryReader { geo in
                let size = currentOrientationAnchoredAdaptiveBanner(width: geo.size.width)
                BannerContainer(unitID: unitID, size: size, loaded: $loaded)
                    .frame(width: size.size.width, height: size.size.height)
                    .frame(maxWidth: .infinity)
            }
            .frame(height: loaded ? currentOrientationAnchoredAdaptiveBanner(width: UIScreen.main.bounds.width).size.height : 0)
            .clipped()
            .onAppear { KoeAds.startIfNeeded() }
        }
    }
}

private struct BannerContainer: UIViewRepresentable {
    let unitID: String
    let size: AdSize
    @Binding var loaded: Bool

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: size)
        banner.adUnitID = unitID
        banner.delegate = context.coordinator
        banner.load(KoeAds.request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(loaded: $loaded) }

    final class Coordinator: NSObject, BannerViewDelegate {
        let loaded: Binding<Bool>
        init(loaded: Binding<Bool>) { self.loaded = loaded }

        func bannerViewDidReceiveAd(_ bannerView: BannerView) { loaded.wrappedValue = true }
        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: any Error) { loaded.wrappedValue = false }
    }
}
#endif
