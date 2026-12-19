//
//  KoeSettingsSheet.swift
//  koe: 右上のボタンから開く設定。1.1: 先頭に今のプラン（ストア版）、その下にまとまりごとの 6 行
//  （文字起こしと整え方 / 保存と待機 / キーボード / 見た目 / 使い方 / ヘルプとフィードバック）。各行は今の状態を 1 行で見せ、細かい項目と説明は行の先のページに置く。
//  ストア版は自宅 PC の項目を一切出さない（#if KOE_STORE）
//

#if KOE_STORE
import StoreKit
#endif
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct KoeSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var rec = KoeRecorder.shared
    @State private var pasted = ""
    @State private var note = ""
    @State private var noteOK = true
    @State private var configured = KoeSettings.hasServer
    @State private var usesDevice = KoeSettings.usesDevice
    @State private var place = KoeSettings.place
    @State private var cloudPasted = ""
    @State private var cloudNote = ""
    @State private var cloudOK = true
    @State private var cloudConfigured = KoeCloud.configured
    @State private var localModel = KoeSettings.localModel
    @ObservedObject private var downloads = KoeModelDownloads.shared
    @State private var confirmReset = false
    @State private var appearance = KoeSettings.appearance
    @State private var standbyMinutes = KoeSettings.standbyMinutes
    @State private var exportFolder = KoeExport.folderName
    @State private var exportFormat = KoeExport.format
    @State private var exportPending = KoeExport.pendingCount
    @State private var pickFolder = false
    @State private var exportNote = ""
    @State private var feedback: KoeSupport.Kind?
    @State private var confirmHelpReset = false
    @State private var helpNote = ""
    #if KOE_STORE
    @ObservedObject private var sub = KoeSubscription.shared
    @State private var cloudOn = KoeSettings.cloudOn
    @State private var storeUsage = ""
    @State private var buying = false
    /// 同意の画面のあとで買うクラウドのプラン（同意しなければ買わない）
    @State private var buyAfterConsent: Product?
    @State private var showManage = false
    /// クラウドの AI に送る前の同意の画面（出しているあいだは、何のための同意か）
    @State private var consentAsk: KoeCloudConsentPurpose?
    @State private var cloudConsent = KoeSettings.cloudConsent
    @State private var cloudAI = KoeSettings.cloudAI && KoeSettings.cloudConsent  // 整形・要約をクラウドで
    @State private var showManageHelp = false
    @State private var restoreNote = ""
    #endif

    var body: some View {
        NavigationStack {
            Form {
                #if KOE_STORE
                if KoeCloud.configured || KoeAds.enabled { planSummarySection }
                #endif
                Section {
                    row("文字起こしと整え方", symbol: "waveform", detail: transcribeSummary) { transcribePage }
                    row("保存と待機", symbol: "folder", detail: saveSummary) { savePage }
                    row("キーボード", symbol: "keyboard", detail: "入力方法・ライブ変換・フリック") { keyboardPage }
                    row("見た目", symbol: "circle.lefthalf.filled", detail: appearanceName) { appearancePage }
                    row("使い方", symbol: "questionmark.circle", detail: "キーボード・議事録・背面タップ") { guidePage }
                    row("ヘルプとフィードバック", symbol: "lifepreserver", detail: "よくある質問・お問い合わせ・リセット") { troublePage }
                }
            }
            .scrollContentBackground(.hidden)
            .background(KoeTheme.background.ignoresSafeArea())
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }.tint(KoeTheme.idle)
                }
            }
        }
        .tint(KoeTheme.idle)
        #if KOE_STORE
        // クラウドの AI に送る前の同意（どのページから頼んでも、ここから出す）
        .sheet(item: $consentAsk, onDismiss: buyAfterConsentIfAgreed) { purpose in
            KoeCloudConsentView(purpose: purpose) { _ in syncCloudState() }
        }
        #endif
        .presentationBackground(KoeTheme.background)
        .presentationDragIndicator(.visible)
    }

    #if KOE_STORE
    /// 同意の答えのあと、画面の状態を保存した値にそろえる
    private func syncCloudState() {
        cloudConsent = KoeSettings.cloudConsent
        cloudOn = KoeSettings.cloudOn
        cloudAI = KoeSettings.cloudAI && KoeSettings.cloudConsent
    }
    #endif

    // MARK: 1.1: まとまりの行と、その先のページ

    /// 設定の 1 行: 名前と今の状態。押すとそのまとまりのページへ
    private func row<Destination: View>(_ title: String, symbol: String, detail: String,
                                        @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(KoeTheme.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(KoeTheme.textPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(KoeTheme.textPrimary)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(KoeTheme.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 2)
        }
        .listRowBackground(KoeTheme.surface)
    }

    /// 行の先のページ（設定と同じ紙の背景）
    private func page<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        Form { content() }
            .scrollContentBackground(.hidden)
            .background(KoeTheme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    private var transcribePage: some View {
        page("文字起こしと整え方") {
            placeSection
            #if !KOE_STORE
            if !usesDevice { serverSection }
            if place == "cloud" { cloudSection }
            #endif
            if usesDevice { aiSection }
            if usesDevice { templateSection }
        }
    }

    private var savePage: some View {
        page("保存と待機") {
            exportSection
            standbySection
        }
    }

    private var keyboardPage: some View {
        page("キーボード") { layoutSection }
    }

    private var appearancePage: some View {
        page("見た目") { appearanceSection }
    }

    private var guidePage: some View {
        page("使い方") { guideSection }
    }

    /// 1.1: よくある質問 → お問い合わせ → このアプリについて → ライセンス。
    /// 動作ログと強制リセットは作り手の確かめ用で、TestFlight と Xcode のビルドだけに出す（本番では、固まったらアプリを終了して開き直せば戻る）
    private var troublePage: some View {
        page("ヘルプとフィードバック") {
            faqSection
            contactSection
            aboutSection
            licenseSection
            if KoeSupport.isTestBuild {
            Section {
                NavigationLink {
                    page("動作ログとリセット") { diagnosticsSection }
                } label: {
                    Label("動作ログとリセット", systemImage: "wrench.and.screwdriver")
                }
                .listRowBackground(KoeTheme.surface)
            } footer: {
                Text("TestFlight のビルドだけに出ます。")
            }
            }
        }
        .sheet(item: $feedback) { kind in
            KoeFeedbackSheet(kind: kind, logs: rec.logs)
        }
        #if KOE_STORE
        .manageSubscriptionsSheet(isPresented: $showManageHelp)
        #endif
    }

    /// 「文字起こしと整え方」の行に出す今の状態
    private var transcribeSummary: String {
        #if KOE_STORE
        var base = KoeSettings.usesCloud ? "クラウドで" : "この iPhone で"
        if KoeSettings.usesCloudAI, !KoeSettings.usesCloud { base += "・整形はクラウド" }
        #else
        let base = place == "cloud" ? "クラウドで" : usesDevice ? "この iPhone で" : "自宅 PC で"
        #endif
        return KoeTemplates.unlocked ? base + "・テンプレート" : base
    }

    /// 「保存と待機」の行に出す今の状態
    private var saveSummary: String {
        let folder = exportFolder.map { "「\($0)」に保存" } ?? "フォルダに保存しない"
        return folder + "・\(standbyMinutes) 分で待機を終える"
    }

    private var appearanceName: String {
        switch appearance {
        case "light": return "ライト"
        case "dark": return "ダーク"
        default: return "iPhone に合わせる"
        }
    }

    #if KOE_STORE
    /// 先頭の今のプラン。細かい項目（購入・復元・クラウドの切り替え）は「プランを見る」の先
    private var planSummarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(planTitle)
                    .font(.headline)
                    .foregroundStyle(KoeTheme.textPrimary)
                Text(planDetail)
                    .font(.footnote)
                    .foregroundStyle(KoeTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            .listRowBackground(KoeTheme.surface)
            NavigationLink {
                page("プラン") { storeCloudSection }
            } label: {
                Text("プランを見る").foregroundStyle(KoeTheme.idle)
            }
            .listRowBackground(KoeTheme.surface)
        }
        .task { await sub.refresh() }
    }

    private var planTitle: String {
        if sub.active { return "クラウドのプランを使っています" }
        if sub.adFree { return "広告なしのプランを使っています" }
        return "いまは無料で使っています"
    }

    private var planDetail: String {
        if sub.active {
            switch (cloudOn, cloudAI && KoeCloud.configured) {
            case (true, true): return "文字起こしも整形・要約もクラウドで行います。広告は出ません。"
            case (false, true): return "文字起こしはこの iPhone の中、整形・要約はクラウドで行います。広告は出ません。"
            case (true, false): return "文字起こしはクラウド、整形・要約はこの iPhone の中で行います。広告は出ません。"
            case (false, false): return "いまはこの iPhone の中で文字にしています。広告は出ません。"
            }
        }
        if sub.adFree { return "この iPhone の中で文字にしています。広告は出ません。" }
        return KoeAds.enabled ? "この iPhone の中で文字にしています。広告が出ます。" : "この iPhone の中で文字にしています。"
    }
    #endif

    // MARK: 文字起こし（ストア版: ローカルモデル / クラウド（準備中）、個人版: ローカルモデル / 自宅 PC）

    private static let localName = "この iPhone で（無料）"

    @ViewBuilder
    private var placeSection: some View {
        Section {
            #if KOE_STORE
            LabeledContent(Self.localName, value: KoeSettings.usesCloud ? "クラウドを使えないとき" : "使用中")
                .listRowBackground(KoeTheme.surface)
            if !KoeCloud.configured {
                LabeledContent("クラウドで（高精度・プラン）", value: "準備中")
                    .foregroundStyle(KoeTheme.textTertiary)
                    .listRowBackground(KoeTheme.surface)
            }
            #else
            if KoeSettings.deviceAvailable {
                Picker("文字起こし", selection: $place) {
                    Text(Self.localName).tag("device")
                    Text("クラウド（OpenAI・自分の中継）").tag("cloud")
                    Text("自宅 PC（koe-desk・上級者向け）").tag("pc")
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .onChange(of: place) { _, v in
                    KoeSettings.place = v
                    usesDevice = KoeSettings.usesDevice
                }
                .listRowBackground(KoeTheme.surface)
            } else {
                LabeledContent("自宅 PC（koe-desk）", value: "使用中")
                    .listRowBackground(KoeTheme.surface)
            }
            #endif
        } header: {
            Text("文字起こし")
        } footer: {
            #if KOE_STORE
            Text(KoeCloud.configured
                 ? "この iPhone で文字にするときは、音声も文章も iPhone の外に出ません。はじめに日本語の音声データを1回だけ取り込みます。より精度の高いクラウドは、プランで使えます。"
                 : "この iPhone で文字にするときは、音声も文章も iPhone の外に出ません。はじめに日本語の音声データを1回だけ取り込みます。より精度の高いクラウドは、今後追加する予定です。")
            #else
            Text(place == "cloud"
                 ? "録音を自分の中継（Cloudflare Workers）から OpenAI に送って文字起こしし、整形・要約もクラウドで行います。つながらない・月の上限に達したときは端末内に切り替えます。"
                 : usesDevice
                 ? "この iPhone で文字にするときは、音声も文章も iPhone の外に出ません。はじめに日本語の音声データを1回だけ取り込みます。"
                 : KoeSettings.deviceAvailable ? "自分の PC で動かす koe-desk に送って文字起こしします。" : "この iPhone での文字起こしは iOS 26 から使えます。")
            #endif
        }
    }

    // MARK: 整形・要約の AI（ローカルモデルのとき）

    /// Apple Intelligence が使えない理由（使えれば nil）
    private var appleReason: String? {
        if #available(iOS 26, *) { return KoeLLM.appleUnavailableReason }
        return "この iOS では Apple Intelligence を使えません。"
    }

    private var aiSection: some View {
        Section {
            #if KOE_STORE
            // クラウドのプランでは、整形・要約は標準でクラウド。端末内の AI にも戻せる
            if sub.active, KoeCloud.configured {
                Picker("整形・要約", selection: Binding(
                    get: { cloudAI },
                    set: { v in
                        if v, !KoeSettings.cloudConsent { consentAsk = .ai; return }  // 送る前に同意を取る
                        cloudAI = v
                        KoeSettings.cloudAI = v
                    })) {
                    Text("クラウド（高精度）").tag(true)
                    Text("この iPhone の中").tag(false)
                }
                .listRowBackground(KoeTheme.surface)
            } else if KoeCloud.configured {
                LabeledContent("クラウドで（高精度）", value: "クラウドのプラン")
                    .foregroundStyle(KoeTheme.textTertiary)
                    .listRowBackground(KoeTheme.surface)
            }
            #endif
            Picker("端末内の AI", selection: $localModel) {
                Text(appleReason == nil ? "Apple Intelligence（標準）" : "なし（原文のまま）").tag(KoeLocalModel?.none)
                ForEach(KoeLocalModel.allCases.filter { $0.fits || $0 == localModel }) { m in
                    Text(m.name).tag(Optional(m))
                }
            }
            .onChange(of: localModel) { _, v in KoeSettings.localModel = v }
            .listRowBackground(KoeTheme.surface)
            if let appleReason, localModel == nil {
                Text(appleReason + "このままでは整形・要約・議事録は原文のままになります。Qwen3 1.7B をダウンロードすると、この iPhone の中で使えます。")
                    .font(.footnote).foregroundStyle(KoeTheme.textSecondary)
                    .listRowBackground(KoeTheme.surface)
            }
            if let m = localModel {
                if let p = downloads.progress, downloads.model == m {
                    ProgressView(value: p) {
                        Text("ダウンロード中（\(Int(p * 100))%）。画面を開いたままにしてください")
                    }
                    .listRowBackground(KoeTheme.surface)
                } else if downloads.progress != nil {
                    Text("ほかのモデルをダウンロード中です").font(.footnote).foregroundStyle(KoeTheme.textSecondary)
                        .listRowBackground(KoeTheme.surface)
                } else if KoeModelStore.isDownloaded(m) {
                    LabeledContent("状態", value: "ダウンロード済み")
                        .listRowBackground(KoeTheme.surface)
                    Button("このモデルを削除", role: .destructive) { downloads.delete(m) }
                        .listRowBackground(KoeTheme.surface)
                } else {
                    Button {
                        downloads.start(m)
                    } label: {
                        Label("ダウンロードする（Wi-Fi で）", systemImage: "arrow.down.circle")
                    }
                    .tint(KoeTheme.idle)
                    .listRowBackground(KoeTheme.surface)
                }
                if !downloads.error.isEmpty {
                    Text(downloads.error).font(.footnote).foregroundStyle(KoeTheme.recording)
                        .listRowBackground(KoeTheme.surface)
                }
            }
        } header: {
            Text("整形・要約の AI")
        } footer: {
            Text(KoeSettings.usesCloudAI
                 ? "「おまかせ」の整形や、箇条書き・要約・議事録・メールを、クラウド（OpenAI）で行います。クラウドを使えないとき（つながらない・たくさん使われた月）は、代わりに端末内の AI を使います。端末内の AI は文章を外に出しません。"
                 : appleReason == nil
                 ? "「おまかせ」の整形や、箇条書き・要約・議事録・メールに使います。標準は Apple Intelligence です。Qwen3 は追加でダウンロードする高性能モデルで、KoeStyle の画面を開いているときだけ使います（ほかのときは Apple Intelligence）。どれも文章は端末の外に出しません。"
                 : "「おまかせ」の整形や、箇条書き・要約・議事録・メールに使います。Apple Intelligence が無い iPhone でも、Qwen3 をダウンロードすれば使えます。KoeStyle を開いていないとき（キーボードから録音したときなど）は、遅くなりますが CPU で動かします。文章は端末の外に出しません。")
        }
        .id(downloads.version)
    }

    // MARK: テンプレートと追加の指示（ストア版はクラウドのプラン）

    private var templateSection: some View {
        Section {
            if KoeTemplates.unlocked {
                NavigationLink("テンプレートと追加の指示") { KoeTemplatesView() }
                    .listRowBackground(KoeTheme.surface)
            } else {
                LabeledContent("テンプレートと追加の指示", value: "クラウドのプラン")
                    .foregroundStyle(KoeTheme.textTertiary)
                    .listRowBackground(KoeTheme.surface)
            }
        } footer: {
            Text("議事録・箇条書き・要約・メールの形を、自分の使い方に合わせて変えられます。")
        }
    }

    // MARK: クラウド（ストア版。サブスク）

    #if KOE_STORE
    private var storeCloudSection: some View {
        Section {
            if KoeCloud.configured {
                // 外部の AI（OpenAI）への送信の同意。プランが無くても見られて、いつでも取り消せる（審査ガイドライン 5.1.1(i)・5.1.2(i)）
                LabeledContent("クラウドの AI への送信", value: cloudConsent ? "同意済み" : "同意していない")
                    .listRowBackground(KoeTheme.surface)
                if cloudConsent {
                    Button("同意を取り消す（この iPhone の中で使う）", role: .destructive) {
                        KoeSettings.revokeCloudConsent()
                        syncCloudState()
                    }
                    .listRowBackground(KoeTheme.surface)
                } else {
                    Button("送る内容と送り先を見て同意する") { consentAsk = .all }
                        .tint(KoeTheme.idle)
                        .listRowBackground(KoeTheme.surface)
                }
            }
            if sub.active {
                Toggle("クラウドで文字起こしする", isOn: Binding(
                    get: { cloudOn },
                    set: { v in
                        if v, !KoeSettings.cloudConsent { consentAsk = .all; return }  // 送る前に同意を取る
                        cloudOn = v
                        KoeSettings.cloudOn = v
                    }))
                    .tint(KoeTheme.idle)
                    .listRowBackground(KoeTheme.surface)
                if let e = sub.expires, e < .distantFuture {
                    LabeledContent("次の更新日", value: e.formatted(date: .abbreviated, time: .omitted))
                        .listRowBackground(KoeTheme.surface)
                }
                if !storeUsage.isEmpty {
                    LabeledContent("今月のクラウド文字起こし", value: storeUsage)
                        .listRowBackground(KoeTheme.surface)
                }
                if let notice = KoeCloud.notice {
                    Text(notice).font(.footnote).foregroundStyle(KoeTheme.textSecondary)
                        .listRowBackground(KoeTheme.surface)
                }
            } else if sub.adFree {
                LabeledContent("広告なしプラン", value: "利用中")
                    .listRowBackground(KoeTheme.surface)
            }
            if sub.products.isEmpty, !sub.active {
                Text("読み込み中…").foregroundStyle(KoeTheme.textTertiary)
                    .listRowBackground(KoeTheme.surface)
            }
            ForEach(purchasable, id: \.id) { p in
                Button {
                    startBuying(p)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.displayName).foregroundStyle(KoeTheme.textPrimary)
                            Text(p.id == KoeSubscription.cloudID
                                 ? (sub.adFree ? "高精度のクラウド・テンプレートと指示（広告なしプランから乗り換え）" : "高精度のクラウド・テンプレートと指示。広告も消えます")
                                 : "広告を消します（文字起こしは端末内のまま）")
                                .font(.footnote).foregroundStyle(KoeTheme.textSecondary)
                        }
                        Spacer()
                        Text("\(p.displayPrice) / 月").foregroundStyle(KoeTheme.idle)
                    }
                }
                .disabled(buying)
                .listRowBackground(KoeTheme.surface)
            }
            if sub.active || sub.adFree {
                Button("サブスクを管理・解約") { showManage = true }
                    .tint(KoeTheme.idle)
                    .listRowBackground(KoeTheme.surface)
            }
            Button("購入を復元") {
                Task {
                    do {
                        try await sub.restore()
                        cloudOK = true
                        cloudNote = sub.adFree ? "復元しました" : "復元できる購入はありませんでした"
                    } catch {
                        cloudOK = false
                        cloudNote = "復元できませんでした: \(error.localizedDescription)"
                    }
                }
            }
            .tint(KoeTheme.idle)
            .listRowBackground(KoeTheme.surface)
            HStack {
                Link("利用規約", destination: KoeSubscription.termsURL)
                Spacer()
                Link("プライバシーポリシー", destination: KoeSubscription.privacyURL)
            }
            .font(.footnote)
            .tint(KoeTheme.idle)
            .listRowBackground(KoeTheme.surface)
            if !cloudNote.isEmpty {
                Text(cloudNote)
                    .font(.footnote)
                    .foregroundStyle(cloudOK ? KoeTheme.success : KoeTheme.recording)
                    .listRowBackground(KoeTheme.surface)
            }
        } header: {
            Text("プラン（クラウド・広告なし）")
        } footer: {
            Text("クラウドのプランは、同意したときだけ、録音と文字にした文章を OpenAI, L.L.C.（米国）の AI サービスに送って文字起こしし、整形・要約もクラウドで行います（KoeStyle の中継には録音も文章も残しません）。つながらないとき、またはたくさん使われた月・日は、止めずに端末内で文字起こしします。プランはどれも月額で、広告が消えます。\n\nお支払いは購入の確定時に Apple ID に請求されます。期間の終わる 24 時間前までに自動更新をオフにしない限り、同じ期間・料金で自動で更新されます。更新や解約は「サブスクを管理・解約」か、iPhone の設定のサブスクリプションからできます。")
        }
        .task {
            await sub.loadProducts()
            await sub.refresh()
            await loadStoreUsage()
        }
        .manageSubscriptionsSheet(isPresented: $showManage)
        .onChange(of: showManage) { _, shown in
            if !shown { Task { await sub.refresh() } }
        }
    }

    /// 買うボタン。クラウドで、まだ同意していなければ、先に送る内容と送り先を示して同意を取る（App Store の 5.1.1(i)・5.1.2(i)）
    private func startBuying(_ product: Product) {
        if product.id == KoeSubscription.cloudID, !KoeSettings.cloudConsent {
            KoeRecorder.shared.log("設定: クラウドを買う前に同意の画面を出す")
            buyAfterConsent = product
            consentAsk = .all
            return
        }
        buy(product)
    }

    /// 同意の画面が閉じたら: クラウドを買う途中なら、同意していれば買い、同意しなければ買わない
    private func buyAfterConsentIfAgreed() {
        guard let p = buyAfterConsent else { return }
        buyAfterConsent = nil
        if KoeSettings.cloudConsent {
            buy(p)
        } else {
            cloudOK = false
            cloudNote = "同意しなかったので、購入していません。無料のまま、この iPhone の中で使えます。"
        }
    }

    private func buy(_ product: Product) {
        buying = true
        Task {
            defer { buying = false }
            do {
                if try await sub.purchase(product) {
                    cloudOK = true
                    cloudNote = "ありがとうございます"
                    if sub.active, !KoeSettings.cloudConsent { consentAsk = .all }  // クラウドは、送る前に送る内容と送り先を示して同意を取る
                }
            } catch {
                cloudOK = false
                cloudNote = "購入できませんでした: \(error.localizedDescription)"
            }
        }
    }

    /// 買えるプラン（中継のホスト・広告の枠がビルドに入っているものだけ。持っているものと、クラウドからの格下げは出さない）
    private var purchasable: [Product] {
        sub.products.filter { p in
            p.id == KoeSubscription.cloudID ? !sub.active && KoeCloud.configured : !sub.adFree && KoeAds.enabled
        }
    }

    private func loadStoreUsage() async {
        guard sub.active, cloudOn, let u = try? await KoeCloudStore.usage() else { return }
        storeUsage = String(format: "%.1f 時間", u.month / 3600)
    }
    #endif

    // MARK: クラウドの接続先（個人版。自分の Cloudflare Workers）

    #if !KOE_STORE
    private var cloudSection: some View {
        Section {
            if cloudConfigured, let base = KoeCloud.base {
                Label {
                    Text(base).font(.footnote.monospaced()).lineLimit(1).truncationMode(.middle)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(KoeTheme.success)
                }
                .listRowBackground(KoeTheme.surface)
            }
            TextField("https://koe-cloud.…workers.dev/?k=…", text: $cloudPasted, axis: .vertical)
                .font(.footnote.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .listRowBackground(KoeTheme.surface)
            HStack {
                Button {
                    cloudPasted = UIPasteboard.general.string ?? ""
                } label: {
                    Label("貼り付け", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
                .tint(KoeTheme.textSecondary)
                Spacer()
                Button("保存") {
                    if KoeCloud.save(pasted: cloudPasted) {
                        cloudConfigured = true
                        cloudPasted = ""
                        Task { await loadUsage() }
                    } else {
                        cloudOK = false
                        cloudNote = "URL を読めませんでした（https:// で始まり k= の入った URL を貼ってください）"
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(KoeTheme.idle)
                .foregroundStyle(KoeTheme.onAccent)
                .disabled(cloudPasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .listRowBackground(KoeTheme.surface)
            if cloudConfigured {
                Button("今月の使用量を見る") { Task { await loadUsage() } }
                    .tint(KoeTheme.idle)
                    .listRowBackground(KoeTheme.surface)
            }
            if !cloudNote.isEmpty {
                Text(cloudNote)
                    .font(.footnote)
                    .foregroundStyle(cloudOK ? KoeTheme.success : KoeTheme.recording)
                    .listRowBackground(KoeTheme.surface)
            }
        } header: {
            Text(cloudConfigured ? "クラウドの接続先" : "クラウドの接続先（最初に設定）")
        } footer: {
            Text("リポジトリの cloud/koe-cloud/README.md の手順で、自分の Cloudflare に中継を置き、できた URL（合言葉入り）を貼ってください。合言葉が入っているので人に見せないでください。録音と文章は OpenAI に送られます（中継には残しません）。設定するまでは端末内で文字起こしします。")
        }
    }

    private func loadUsage() async {
        do {
            let u = try await KoeCloud.usage()
            cloudOK = true
            cloudNote = String(format: "今月の文字起こし: %.1f / %.0f 時間", u.used / 3600, u.limit / 3600)
        } catch {
            cloudOK = false
            cloudNote = error.localizedDescription
        }
    }
    #endif

    // MARK: 送り先（自宅 PC）

    private var serverSection: some View {
        Section {
            if configured, let server = KoeSettings.server {
                Label {
                    Text(server).font(.footnote.monospaced()).lineLimit(1).truncationMode(.middle)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(KoeTheme.success)
                }
                .listRowBackground(KoeTheme.surface)
            }
            TextField("https://…ts.net/transcribe?k=…", text: $pasted, axis: .vertical)
                .font(.footnote.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .listRowBackground(KoeTheme.surface)
            HStack {
                Button {
                    pasted = UIPasteboard.general.string ?? ""
                } label: {
                    Label("貼り付け", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
                .tint(KoeTheme.textSecondary)
                Spacer()
                Button("保存") { save() }
                    .buttonStyle(.borderedProminent)
                    .tint(KoeTheme.idle)
                    .foregroundStyle(KoeTheme.onAccent)
                    .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .listRowBackground(KoeTheme.surface)
            if !note.isEmpty {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(noteOK ? KoeTheme.success : KoeTheme.recording)
                    .listRowBackground(KoeTheme.surface)
            }
        } header: {
            Text(configured ? "送り先" : "送り先（最初に設定）")
        } footer: {
            Text("koe-desk のショートカット用 URL（Tailscale の https://…ts.net/transcribe?k=…）を貼ってください。LAN の http:// は iPhone が接続を拒否します。鍵が入っているので人に見せないでください。")
        }
    }

    private func save() {
        if KoeSettings.save(pasted: pasted) {
            configured = true
            pasted = ""
            noteOK = true
            note = "保存しました"
        } else {
            noteOK = false
            note = "URL を読めませんでした（k= の入った URL を貼ってください）"
        }
    }

    // MARK: 入力方法（azooKey の設定のうち、画面に残すのはこれだけ）

    private var layoutSection: some View {
        Section("入力方法") {
            LanguageLayoutSettingView(.japaneseKeyboardLayout, language: .japanese)
                .padding(.vertical)
                .listRowBackground(KoeTheme.surface)
            LanguageLayoutSettingView(.englishKeyboardLayout, language: .english)
                .padding(.vertical)
                .listRowBackground(KoeTheme.surface)
            // 純正のキーボードに近づける調整（ライブ変換は既定でオフ。フリックの効き方は好みで）
            BoolSettingView(.liveConversion)
                .listRowBackground(KoeTheme.surface)
            FlickSensitivitySettingView(.flickSensitivity)
                .listRowBackground(KoeTheme.surface)
        }
    }

    // MARK: ファイルにも保存（PC と共有しているフォルダなどに 1 件 1 ファイル）

    private var exportSection: some View {
        Section {
            Button { pickFolder = true } label: {
                LabeledContent("保存先フォルダ", value: exportFolder ?? "選んでいない")
            }
            .listRowBackground(KoeTheme.surface)
            if exportFolder != nil {
                Picker("ファイルの形式", selection: $exportFormat) {
                    Text("Markdown（.md）").tag("md")
                    Text("テキスト（.txt）").tag("txt")
                }
                .onChange(of: exportFormat) { _, v in KoeExport.format = v }
                .listRowBackground(KoeTheme.surface)
                if exportPending > 0 {
                    Button("保存できていない \(exportPending) 件を送り直す") {
                        KoeExport.flush()
                        Task { try? await Task.sleep(for: .seconds(2)); exportPending = KoeExport.pendingCount }
                    }
                    .listRowBackground(KoeTheme.surface)
                }
                Button("フォルダに保存しない", role: .destructive) {
                    KoeExport.clearFolder()
                    exportFolder = nil
                    exportPending = 0
                    exportNote = ""
                }
                .listRowBackground(KoeTheme.surface)
            }
            if !exportNote.isEmpty {
                Text(exportNote).font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(KoeTheme.surface)
            }
        } header: {
            Text("ファイルに保存")
        } footer: {
            Text("文字にするたびに、選んだフォルダへ1件ずつ保存します（例: 2026-12-05_143012_議事録.md）。iCloud Drive など「ファイル」アプリで選べる場所に置けます。あとから形を変えると同じファイルを書き直し、KoeStyle の履歴を消してもファイルは残ります。")
        }
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { result in
            do {
                try KoeExport.setFolder(try result.get())
                exportFolder = KoeExport.folderName
                exportPending = 0
                exportNote = "これからの文字起こしを「\(exportFolder ?? "")」に保存します。"
            } catch {
                exportNote = "このフォルダは使えませんでした: \(error.localizedDescription)"
            }
        }
    }

    // MARK: 待機（キーボードから画面を切り替えずに録音するためにマイクを開いて待つ）

    private var standbySection: some View {
        Section {
            Picker("何もしないと待機を終える", selection: $standbyMinutes) {
                ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) 分").tag($0) }
            }
            .onChange(of: standbyMinutes) { _, v in KoeSettings.standbyMinutes = v }
            .listRowBackground(KoeTheme.surface)
        } header: {
            Text("待機")
        } footer: {
            Text("キーボードからすぐ録れるよう、マイクを開いて待ちます（画面上部にオレンジの点）。何もしない時間がこの長さ続くと止まります。Dynamic Island からもいつでも止められ、KoeStyle を開くとまた待ちます。")
        }
    }

    // MARK: 見た目

    private var appearanceSection: some View {
        Section("見た目") {
            Picker("見た目", selection: $appearance) {
                Text("iPhone に合わせる").tag("system")
                Text("ライト").tag("light")
                Text("ダーク").tag("dark")
            }
            .pickerStyle(.segmented)
            .onChange(of: appearance) { _, v in
                KoeSettings.appearance = v
                KoeSettings.applyAppearance()
            }
            .listRowBackground(KoeTheme.surface)
        }
    }

    // MARK: 使い方

    private var guideSection: some View {
        Section("使い方") {
            KoeGuideRow(symbol: "keyboard", title: "キーボードから",
                        text: "上の段の右端の録音ボタンで録音、もう一度で停止すると入力欄に入ります。左の「モード」で整え方を選べます。iOS ではキーボードがマイクを使えないので、KoeStyle がマイクを開いて待っている間（画面上部にオレンジの点）だけ、画面を切り替えずに録音できます。待機が切れているときは KoeStyle が開くので、左上の「◀」で戻ってから話してください。「履歴」から過去の文字起こしをタップで入力できます。")
            KoeGuideRow(symbol: "person.2", title: "会議の議事録",
                        text: usesDevice
                            ? "モードで「議事録」を選び、中央のボタンで録音（最長 3 時間）。録音しながら区切りごとに要約を進め、止めると要点・決まったこと・やることにまとめます。左へめくった履歴の「形を変える」で、あとから箇条書き・要約・メールにしたり、原文に戻したりできます。"
                            : "モードで「議事録」を選び、中央のボタンで録音（最長 3 時間）。止めると PC が議事録にまとめます。そのまま録っておき、あとで履歴の「形を変える」から議事録にもできます。共有は履歴から。")
            KoeGuideRow(symbol: "rectangle.on.rectangle", title: "履歴",
                        text: "最初のページは最新の文字起こしだけです。左へめくると履歴が出て、検索・コピー・共有・形を変える（長押しでメニュー）ができます。")
            KoeGuideRow(symbol: "hand.tap", title: "背面タップ",
                        text: "設定 → アクセシビリティ → タッチ → 背面タップ →「KoeStyle で録音 / 停止」。結果はクリップボードと通知に届きます。")
            KoeGuideRow(symbol: "capsule.portrait", title: "Dynamic Island",
                        text: "長押しで停止・待機の終了ができます。ロック画面にも同じボタンが出ます。")
            KoeGuideRow(symbol: "lock.open", title: "キーボードの追加とフルアクセス",
                        text: "下のボタンで設定アプリを開き、「キーボード」で KoeStyle と「フルアクセスを許可」をオンにします。フルアクセスは、文字にした結果を入力欄に入れるのに使います。")
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("設定アプリを開く", systemImage: "gear")
            }
            .tint(KoeTheme.idle)
            .listRowBackground(KoeTheme.surface)
        }
    }

    // MARK: ライセンス（azooKey は MIT。表記を残す義務がある）

    private var licenseSection: some View {
        Section {
            FallbackLink("azooKey のライセンス（MIT License）", destination: "https://github.com/yasuya33/koe-kb/blob/main/LICENSE")
                .listRowBackground(KoeTheme.surface)
            NavigationLink("そのほかのオープンソースのライセンス") {
                OpenSourceSoftwaresLicenseView()
            }
            .listRowBackground(KoeTheme.surface)
        } footer: {
            Text(verbatim: "キーボードと変換は azooKey（Copyright (c) 2020-2023 Keita Miwa (ensan)、MIT License）をもとにしています。")
        }
    }

    // MARK: 診断

    private var diagnosticsSection: some View {
        Section {
            Button {
                UIPasteboard.general.string = rec.logs.joined(separator: "\n")
            } label: {
                Label("動作ログをコピー", systemImage: "doc.on.doc")
            }
            .tint(KoeTheme.idle)
            .listRowBackground(KoeTheme.surface)
            Button(role: .destructive) {
                confirmReset = true
            } label: {
                Label("強制リセット", systemImage: "arrow.counterclockwise")
            }
            .listRowBackground(KoeTheme.surface)
            .confirmationDialog("録音・待機・表示をまとめて片付けます", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("リセット", role: .destructive) { rec.forceReset() }
            }
            DisclosureGroup("動作ログ") {
                ForEach(Array(rec.logs.prefix(30).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption2.monospaced()).foregroundStyle(KoeTheme.textSecondary)
                }
            }
            .tint(KoeTheme.textSecondary)
            .listRowBackground(KoeTheme.surface)
            #if KOE_STORE
            // ビルドに入った中継・広告の値（空ならリリースの Variables が入っていない）。TestFlight と Xcode のビルドだけ
            if KoeSupport.isTestBuild {
            LabeledContent("中継", value: (Bundle.main.object(forInfoDictionaryKey: "KoeCloudHost") as? String).map { $0.isEmpty ? "（空）" : $0 } ?? "（なし）")
                .font(.footnote).listRowBackground(KoeTheme.surface)
            LabeledContent("広告枠", value: (Bundle.main.object(forInfoDictionaryKey: "KoeAdUnitID") as? String).map { $0.isEmpty ? "（空）" : $0 } ?? "（なし）")
                .font(.footnote).listRowBackground(KoeTheme.surface)
            }
            #endif
        } header: {
            Text("診断")
        } footer: {
            Text("動作ログは操作の記録で、話した内容や文字にした文章は含みません。強制リセットは、録音中の音声を消して、録音・待機・表示をはじめの状態に戻します。")
        }
    }

    // MARK: ヘルプとフィードバック（1.1）

    /// よくある質問の 1 行。開くと答えと、必要ならその場で試せるボタン
    private func faq<Extra: View>(_ question: String, _ answer: String, @ViewBuilder extra: () -> Extra) -> some View {
        let more = extra()
        return DisclosureGroup {
            Text(answer)
                .font(.footnote)
                .foregroundStyle(KoeTheme.textSecondary)
                .padding(.vertical, 2)
                .listRowBackground(KoeTheme.surface)
            more
        } label: {
            Text(question).foregroundStyle(KoeTheme.textPrimary)
        }
        .tint(KoeTheme.textSecondary)
        .listRowBackground(KoeTheme.surface)
    }

    private func faq(_ question: String, _ answer: String) -> some View {
        faq(question, answer) { EmptyView() }
    }

    private var faqSection: some View {
        Section {
            faq("キーボードの録音ボタンで KoeStyle が開いてしまう",
                "iOS ではキーボードがマイクを使えないため、KoeStyle がマイクを開いて待っている間（画面の上にオレンジの点が出ている間）だけ、画面を切り替えずに録音できます。待機が切れていると KoeStyle が開くので、左上の「◀」で元のアプリに戻ってから話してください。待つ長さは「保存と待機」で変えられます。")
            faq("キーボードに出てこない・文字が入力欄に入らない",
                "下のボタンで設定アプリを開き、「キーボード」で KoeStyle と「フルアクセスを許可」をオンにしてください。フルアクセスは、文字にした結果を入力欄に入れるのに使います。") {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("設定アプリを開く", systemImage: "gear")
                }
                .tint(KoeTheme.idle)
                .listRowBackground(KoeTheme.surface)
            }
            faq("録音が止まらない・ボタンが反応しない",
                "アプリを切り替える画面で KoeStyle を上にスワイプして終了し、もう一度開いてください。録音・待機・ロック画面の表示がはじめの状態に戻ります。直らないときは、下の「不具合を報告する」から動作ログを添えて送ってください。") {
                if KoeSupport.isTestBuild {
                Button(role: .destructive) {
                    confirmHelpReset = true
                } label: {
                    Label("強制リセット", systemImage: "arrow.counterclockwise")
                }
                .listRowBackground(KoeTheme.surface)
                .confirmationDialog("録音・待機・表示をまとめて片付けます", isPresented: $confirmHelpReset, titleVisibility: .visible) {
                    Button("リセット", role: .destructive) {
                        rec.forceReset()
                        helpNote = "リセットしました。"
                    }
                }
                if !helpNote.isEmpty {
                    Text(helpNote)
                        .font(.footnote)
                        .foregroundStyle(KoeTheme.success)
                        .listRowBackground(KoeTheme.surface)
                }
                }
            }
            #if KOE_STORE
            faq("整形や要約がうまくいかない・時間がかかる",
                "整形・要約は、クラウドのプランではクラウドの AI、そのほかは Apple Intelligence か端末内の AI で行います。使う AI は「文字起こしと整え方」で確かめられます。Apple Intelligence は iPhone の設定でオンにしておく必要があり、端末内の AI ははじめにダウンロードが要ります。長い議事録は数分かかることがあります。")
            #else
            faq("整形や要約がうまくいかない・時間がかかる",
                "整形・要約は、Apple Intelligence か端末内の AI、または設定した自宅 PC・クラウドで行います。使う AI は「文字起こしと整え方」で確かめられます。長い議事録は数分かかることがあります。")
            #endif
            faq("整形中にほかの画面に移っても大丈夫？",
                "はい。履歴の「形を変える」や「やり直す」は、ほかの画面に移っても続きます。KoeStyle を閉じている間に終わると、通知でお知らせします。長く閉じたままだと iOS に止められることがあるので、そのときはもう一度やり直してください。")
            #if KOE_STORE
            faq("サブスクの解約・購入の復元",
                "解約は下の「サブスクを管理・解約」か、iPhone の設定のサブスクリプションからできます。機種を変えたなどでプランが消えたときは「購入を復元」を押してください。") {
                Button("サブスクを管理・解約") { showManageHelp = true }
                    .tint(KoeTheme.idle)
                    .listRowBackground(KoeTheme.surface)
                Button("購入を復元") {
                    Task {
                        do {
                            try await sub.restore()
                            restoreNote = sub.active || sub.adFree ? "復元しました。" : "復元できる購入はありませんでした。"
                        } catch {
                            restoreNote = "復元できませんでした: \(error.localizedDescription)"
                        }
                    }
                }
                .tint(KoeTheme.idle)
                .listRowBackground(KoeTheme.surface)
                if !restoreNote.isEmpty {
                    Text(restoreNote)
                        .font(.footnote)
                        .foregroundStyle(KoeTheme.textSecondary)
                        .listRowBackground(KoeTheme.surface)
                }
            }
            faq("話した内容はどこかに送られますか",
                "標準では、録音も文字にした文章も iPhone の中だけで扱います。クラウドのプランで、送る内容と送り先を確かめて同意したときだけ、KoeStyle の中継を通して OpenAI, L.L.C.（米国）の AI サービスに送ります（中継には残しません）。同意は、設定 →「プランを見る」→「クラウドの AI への送信」でいつでも取り消せます。くわしくはプライバシーポリシーをご覧ください。") {
                Link("プライバシーポリシー", destination: KoeSubscription.privacyURL)
                    .tint(KoeTheme.idle)
                    .listRowBackground(KoeTheme.surface)
            }
            #endif
        } header: {
            Text("よくある質問")
        }
    }

    private var contactSection: some View {
        Section {
            Button {
                feedback = .idea
            } label: {
                Label("ご意見・ご要望を送る", systemImage: "bubble.left")
            }
            .tint(KoeTheme.idle)
            .listRowBackground(KoeTheme.surface)
            Button {
                feedback = .bug
            } label: {
                Label("不具合を報告する", systemImage: "ladybug")
            }
            .tint(KoeTheme.idle)
            .listRowBackground(KoeTheme.surface)
            Button {
                feedback = .question
            } label: {
                Label("質問する", systemImage: "questionmark.bubble")
            }
            .tint(KoeTheme.idle)
            .listRowBackground(KoeTheme.surface)
        } header: {
            Text("お問い合わせ")
        } footer: {
            Text("送る前に、いっしょに送る情報を確かめられます。うまく動かないときは、動作ログを添えて送ってください（話した内容は含みません）。")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("バージョン", value: KoeSupport.version)
                .listRowBackground(KoeTheme.surface)
            #if KOE_STORE
            Link("利用規約", destination: KoeSubscription.termsURL)
                .tint(KoeTheme.idle)
                .listRowBackground(KoeTheme.surface)
            Link("プライバシーポリシー", destination: KoeSubscription.privacyURL)
                .tint(KoeTheme.idle)
                .listRowBackground(KoeTheme.surface)
            #endif
        } header: {
            Text("このアプリについて")
        }
    }
}

private struct KoeGuideRow: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(KoeTheme.idle)
                .frame(width: 28, height: 28)
                .background(KoeTheme.idle.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(KoeTheme.textSecondary)
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(KoeTheme.surface)
    }
}
