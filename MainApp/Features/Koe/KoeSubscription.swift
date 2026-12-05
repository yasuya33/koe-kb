//
//  KoeSubscription.swift
//  KoeStyle（ストア版）: クラウド文字起こしのサブスク（StoreKit 2）。購入・復元・状態。
//  商品は App Store Connect の「KoeStyle クラウド」グループの 2 つ（docs/store/app_store_connect_subscription.md）
//

#if KOE_STORE
import Foundation
import StoreKit

@MainActor
final class KoeSubscription: ObservableObject {
    static let shared = KoeSubscription()
    nonisolated static let productIDs = ["com.koestyle.cloud.monthly", "com.koestyle.cloud.yearly"]
    nonisolated private static let activeKey = "koe.subActive"
    // 購入画面に出す規約（App Store の審査で、自動更新のサブスクには両方のリンクが要る）。main に入ってから有効になる
    static let termsURL = URL(string: "https://github.com/yasuya33/koe-kb/blob/main/docs/store/terms.md")!
    static let privacyURL = URL(string: "https://github.com/yasuya33/koe-kb/blob/main/docs/store/privacy.md")!

    /// 最後に確かめたときに有効だったか（KoeSettings.usesCloud が同期で読む。本当に使えるかは中継が JWS で確かめる）
    nonisolated static var cachedActive: Bool { UserDefaults.standard.bool(forKey: activeKey) }

    @Published private(set) var products: [Product] = []
    @Published private(set) var active = KoeSubscription.cachedActive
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
        var latest: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.productIDs.contains(t.productID), t.revocationDate == nil else { continue }
            latest = max(latest ?? .distantPast, t.expirationDate ?? .distantFuture)
        }
        expires = latest
        active = latest != nil
        UserDefaults.standard.set(active, forKey: Self.activeKey)
    }

    /// 中継に送る、有効なサブスクの署名付きの取引（JWS）。無ければ nil
    nonisolated static func signedTransaction() async -> String? {
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, productIDs.contains(t.productID), t.revocationDate == nil {
                return result.jwsRepresentation
            }
        }
        return nil
    }
}
#endif
