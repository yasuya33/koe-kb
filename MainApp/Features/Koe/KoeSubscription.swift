//
//  KoeSubscription.swift
//  KoeStyle（ストア版）: サブスク（StoreKit 2）。購入・復元・状態。
//  商品は App Store Connect の「KoeStyle プラン」グループの 2 つ（docs/store/app_store_connect_subscription.md）:
//    クラウド（月額。高精度のクラウド文字起こし＋広告なし）と、広告なし（月額。広告を消すだけ）。
//  同じグループなので、同時に持つのはどちらか 1 つ（乗り換えは Apple が扱う）
//

#if KOE_STORE
import Foundation
import StoreKit

@MainActor
final class KoeSubscription: ObservableObject {
    static let shared = KoeSubscription()
    nonisolated static let cloudID = "com.koestyle.cloud.monthly"
    nonisolated static let adFreeID = "com.koestyle.adfree.monthly"
    nonisolated static let productIDs = [cloudID, adFreeID]
    nonisolated private static let activeKey = "koe.subActive"
    nonisolated private static let adFreeKey = "koe.subAdFree"
    // 購入画面に出す規約（App Store の審査で、自動更新のサブスクには両方のリンクが要る）。main に入ってから有効になる
    static let termsURL = URL(string: "https://github.com/yasuya33/koe-kb/blob/main/docs/store/terms.md")!
    static let privacyURL = URL(string: "https://github.com/yasuya33/koe-kb/blob/main/docs/store/privacy.md")!

    /// 最後に確かめたときにクラウドが有効だったか（KoeSettings.usesCloud が同期で読む。本当に使えるかは中継が JWS で確かめる）
    nonisolated static var cachedActive: Bool { UserDefaults.standard.bool(forKey: activeKey) }

    @Published private(set) var products: [Product] = []
    /// クラウドのプラン
    @Published private(set) var active = KoeSubscription.cachedActive
    /// 広告を出さないか（クラウドか広告なしのプラン）。起動の直後に広告が一瞬出ないよう、前回の値から始める
    @Published private(set) var adFree = UserDefaults.standard.bool(forKey: KoeSubscription.adFreeKey)
    /// 起動してから一度でも購入の状態を確かめたか。確かめるまでは広告を出さない（入れ直した直後のプランを持つ人に SDK を動かさない）
    @Published private(set) var checked = false
    @Published private(set) var expires: Date?
    private var updates: Task<Void, Never>?

    /// アプリの起動時に呼ぶ。別の端末での購入・更新・返金を受け取る
    func start() {
        guard updates == nil else { return }
        updates = Task {
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self.refresh()
            }
        }
        Task { await refresh() }
    }

    func loadProducts() async {
        guard products.isEmpty else { return }
        products = ((try? await Product.products(for: Self.productIDs)) ?? []).sorted { $0.price < $1.price }
    }

    /// 買う。買えたら true（取り消し・保留（承認待ち）は false）
    func purchase(_ product: Product) async throws -> Bool {
        switch try await product.purchase() {
        case .success(let verification):
            guard case .verified(let t) = verification else { return false }
            await t.finish()
            await refresh()
            return true
        case .pending, .userCancelled:
            return false
        @unknown default:
            return false
        }
    }

    /// 購入を復元する（App Store にサインインを求めることがある）
    func restore() async throws {
        try await AppStore.sync()
        await refresh()
    }

    func refresh() async {
        var cloud: Date?
        var any = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.productIDs.contains(t.productID), t.revocationDate == nil else { continue }
            any = true
            if t.productID == Self.cloudID { cloud = max(cloud ?? .distantPast, t.expirationDate ?? .distantFuture) }
        }
        expires = cloud
        active = cloud != nil
        adFree = any
        checked = true
        UserDefaults.standard.set(active, forKey: Self.activeKey)
        UserDefaults.standard.set(adFree, forKey: Self.adFreeKey)
    }

    /// 中継に送る、有効なサブスクの署名付きの取引（JWS）。無ければ nil
    nonisolated static func signedTransaction() async -> String? {
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == cloudID, t.revocationDate == nil {
                return result.jwsRepresentation
            }
        }
        return nil
    }
}
#endif
