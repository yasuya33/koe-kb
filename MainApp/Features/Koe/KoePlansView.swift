//
//  KoePlansView.swift
//  KoeStyle 1.1（ストア版）: プランの画面。クラウド（月額）と広告なし（月額）を並べ、選んだほうを買う。
//  ホームの「高精度・広告なしのプラン」から開く。設定シートのプランの欄（KoeSettingsSheet.storeCloudSection）は今までどおり残す。
//  値段は App Store の商品（Product.displayPrice）から出す（国・税で変わるので、画面に数字を書かない）
//

#if KOE_STORE
import StoreKit
import SwiftUI

struct KoePlansView: View {
    @ObservedObject private var sub = KoeSubscription.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picked = KoeSubscription.cloudID
    @State private var buying = false
    @State private var note = ""
    @State private var noteOK = true
    /// クラウドの AI に送る前の同意の画面（クラウドを買う前と、同意せずに持っている人が買ったあと）
    @State private var askConsent = false
    /// 同意の画面のあとで買うクラウドのプラン（同意しなければ買わない）
    @State private var buyAfterConsent: Product?
    @State private var showManage = false
    /// App Store からプランを読み込めなかった（「読み込み中…」のまま止まって見えないように、やり直しを出す）
    @State private var loadFailed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("KoeStyle プラン")
                        .font(.title.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(KoeTheme.textPrimary)
                    Text("無料のままでも、端末内で文字起こしと整形ができます。")
                        .font(.subheadline)
                        .foregroundStyle(KoeTheme.textSecondary)
                        .padding(.top, 6)

                    VStack(spacing: 10) {
                        if sub.active {
                            ownedRow("クラウド文字起こし", "利用中")
                        } else if let cloud = product(KoeSubscription.cloudID), KoeCloud.configured {
                            cloudCard(cloud)
                        }
                        if sub.adFree, !sub.active {
                            ownedRow("広告なし", "利用中")
                        } else if !sub.adFree, let adFree = product(KoeSubscription.adFreeID), KoeAds.enabled {
                            adFreeCard(adFree)
                        }
                        if sub.products.isEmpty, !sub.adFree {
                            if loadFailed {
                                VStack(spacing: 8) {
                                    Text("プランを読み込めませんでした。通信を確かめて、もう一度お試しください。")
                                        .font(.footnote)
                                        .foregroundStyle(KoeTheme.textSecondary)
                                        .multilineTextAlignment(.center)
                                    Button("もう一度読み込む") { Task { await load() } }
                                        .font(.subheadline.weight(.semibold))
                                        .tint(KoeTheme.idle)
                                }
                                .frame(maxWidth: .infinity, minHeight: 80)
                            } else {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("読み込み中…").foregroundStyle(KoeTheme.textTertiary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 80)
                            }
                        }
                    }
                    .padding(.top, 18)

                    if KoeCloud.configured, !sub.active {
                        Text("クラウドは、録音と文字にした文章を OpenAI, L.L.C. と Groq, Inc.（どちらも米国）の AI サービスに送って、文字起こしと整形・要約をします。購入する前に、送る内容と送り先を示して同意を確かめます。同意しなければ購入も送信もせず、無料のまま、この iPhone の中で使えます。")
                            .font(.caption)
                            .foregroundStyle(KoeTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 14)
                            .padding(.horizontal, 2)
                    }
                    if !note.isEmpty {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(noteOK ? KoeTheme.success : KoeTheme.recording)
                            .padding(.top, 12)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .scrollContentBackground(.hidden)
            .background(KoeTheme.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .tint(KoeTheme.textSecondary)
                    .accessibilityLabel("閉じる")
                }
            }
        }
        .presentationBackground(KoeTheme.background)
        .presentationDragIndicator(.visible)
        .task {
            KoeRecorder.shared.log("プラン: 画面を表示")
            await load()
            await sub.refresh()
            fixPick()
        }
        .onChange(of: sub.products) { _, _ in fixPick() }
        .manageSubscriptionsSheet(isPresented: $showManage)
        .onChange(of: showManage) { _, shown in
            if !shown { Task { await sub.refresh() } }
        }
        // App Store の 5.1.1(i)・5.1.2(i): 外部の AI に送る前に、送る内容と送り先を示して同意を取る
        // クラウドは、買う前に同意の画面を出す（審査で買わずに見ても、許可を求める画面にたどり着けるように）
        .sheet(isPresented: $askConsent, onDismiss: buyAfterConsentIfAgreed) {
            KoeCloudConsentView(purpose: .all) { _ in }
        }
    }

    // MARK: プランのカード

    private func cloudCard(_ p: Product) -> some View {
        let selected = picked == p.id
        return Button {
            picked = p.id
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("クラウド文字起こし").font(.headline)
                    Spacer()
                    Text("おすすめ")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(KoeTheme.onAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(KoeTheme.processing, in: Capsule())
                }
                price(p, size: .title2)
                VStack(alignment: .leading, spacing: 6) {
                    check("高精度のクラウドで文字起こし・整形（月30時間まで）")
                    check("議事録・メールのテンプレートと追加の指示")
                    check(sub.adFree ? "広告なし（広告なしプランから乗り換え）" : "広告なし")
                }
            }
            .foregroundStyle(KoeTheme.textPrimary)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(PlanCardStyle(selected: selected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func adFreeCard(_ p: Product) -> some View {
        let selected = picked == p.id
        return Button {
            picked = p.id
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("広告なし").font(.headline)
                    Text("広告を消します。文字起こしは端末内のまま")
                        .font(.footnote)
                        .foregroundStyle(KoeTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                price(p, size: .headline)
            }
            .foregroundStyle(KoeTheme.textPrimary)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(PlanCardStyle(selected: selected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func ownedRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.headline).foregroundStyle(KoeTheme.textPrimary)
            Spacer()
            Label(value, systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KoeTheme.success)
        }
        .padding(16)
        .modifier(PlanCardStyle(selected: false))
    }

    private func price(_ p: Product, size: Font) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(p.displayPrice).font(size.weight(.bold))
            Text("/ 月").font(.footnote).foregroundStyle(KoeTheme.textSecondary)
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func check(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark")
                .font(.caption.weight(.heavy))
                .foregroundStyle(KoeTheme.success)
                .padding(.top, 3)
            Text(text)
                .font(.footnote)
                .foregroundStyle(KoeTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 下: 購入ボタンと規約

    private var footer: some View {
        VStack(spacing: 8) {
            if let p = pickedProduct {
                Button {
                    startBuying(p)
                } label: {
                    Group {
                        if buying {
                            ProgressView().tint(KoeTheme.onAccent)
                        } else {
                            Text(p.id == KoeSubscription.cloudID
                                 ? "クラウドを \(p.displayPrice)/月 で始める"
                                 : "広告なしを \(p.displayPrice)/月 で始める")
                        }
                    }
                    .font(.body.weight(.bold))
                    .foregroundStyle(KoeTheme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(KoeTheme.idle, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(buying)
            } else if sub.active || sub.adFree {
                Button("サブスクを管理・解約") { showManage = true }
                    .font(.body.weight(.semibold))
                    .tint(KoeTheme.idle)
                    .frame(minHeight: 44)
            }
            Text("お支払いは購入の確定時に Apple ID に請求されます。期間の終わる24時間前までに自動更新をオフにしない限り、同じ料金で自動で更新されます。解約は iPhone の設定のサブスクリプションからできます。")
                .font(.caption2)
                .foregroundStyle(KoeTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                Button("購入を復元") { restore() }
                Link("利用規約", destination: KoeSubscription.termsURL)
                Link("プライバシーポリシー", destination: KoeSubscription.privacyURL)
            }
            .font(.footnote)
            .tint(KoeTheme.idle)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(KoeTheme.background)
    }

    // MARK: 動き

    /// 買えるプラン（設定シートの purchasable と同じ条件: ビルドに入っているもので、持っているものと格下げは出さない）
    private var purchasable: [Product] {
        sub.products.filter { p in
            p.id == KoeSubscription.cloudID ? !sub.active && KoeCloud.configured : !sub.adFree && KoeAds.enabled
        }
    }

    private var pickedProduct: Product? { purchasable.first { $0.id == picked } }

    private func product(_ id: String) -> Product? { sub.products.first { $0.id == id } }

    /// 選んでいるプランが買えなければ、買えるほうに合わせる（クラウドが無いビルド・広告なしを持っている人など）
    private func fixPick() {
        if pickedProduct == nil, let first = purchasable.first(where: { $0.id == KoeSubscription.cloudID }) ?? purchasable.first {
            picked = first.id
        }
    }

    private func load() async {
        loadFailed = false
        await sub.loadProducts()
        loadFailed = sub.products.isEmpty
        KoeRecorder.shared.log(loadFailed ? "プラン: App Store から読み込めなかった" : "プラン: \(sub.products.count) 件読み込んだ")
    }

    /// 買うボタン。クラウドで、まだ同意していなければ、先に送る内容と送り先を示して同意を取る（App Store の 5.1.1(i)・5.1.2(i)）
    private func startBuying(_ product: Product) {
        if product.id == KoeSubscription.cloudID, !KoeSettings.cloudConsent {
            KoeRecorder.shared.log("プラン: 買う前に同意の画面を出す")
            buyAfterConsent = product
            askConsent = true
            return
        }
        buy(product)
    }

    /// 同意の画面が閉じたら: 同意していれば買う。同意しなければ買わない
    private func buyAfterConsentIfAgreed() {
        guard let p = buyAfterConsent else { return }
        buyAfterConsent = nil
        if KoeSettings.cloudConsent {
            buy(p)
        } else {
            noteOK = false
            note = "同意しなかったので、購入していません。無料のまま、この iPhone の中で使えます。"
        }
    }

    private func buy(_ product: Product) {
        buying = true
        Task {
            defer { buying = false }
            do {
                if try await sub.purchase(product) {
                    noteOK = true
                    note = "ありがとうございます"
                    if sub.active, !KoeSettings.cloudConsent { askConsent = true }  // クラウドは、送る前に送る内容と送り先を示して同意を取る
                    fixPick()
                }
            } catch {
                noteOK = false
                note = "購入できませんでした: \(error.localizedDescription)"
            }
        }
    }

    private func restore() {
        Task {
            do {
                try await sub.restore()
                noteOK = true
                note = sub.adFree ? "復元しました" : "復元できる購入はありませんでした"
            } catch {
                noteOK = false
                note = "復元できませんでした: \(error.localizedDescription)"
            }
        }
    }
}

/// プランのカードの見た目。選んだほうだけ太い枠
private struct PlanCardStyle: ViewModifier {
    let selected: Bool

    func body(content: Content) -> some View {
        content
            .background(KoeTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(selected ? KoeTheme.idle : KoeTheme.stroke, lineWidth: selected ? 2 : 1))
    }
}

/// ホームの下に出す「高精度・広告なしのプラン」の入口。買えるプランがあるときだけ出す
struct KoePlansEntry: View {
    @ObservedObject private var sub = KoeSubscription.shared
    let action: () -> Void

    static var hasOffer: Bool { KoeCloud.configured || KoeAds.enabled }

    var body: some View {
        if sub.checked, !sub.adFree, Self.hasOffer {
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: "star")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KoeTheme.processing)
                    Text(KoeCloud.configured ? "高精度・広告なしのプラン" : "広告なしのプラン")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(KoeTheme.textPrimary)
                    Spacer()
                    Text("プランを見る").font(.caption).foregroundStyle(KoeTheme.textSecondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(KoeTheme.textTertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .koeGlass(radius: 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
#endif
