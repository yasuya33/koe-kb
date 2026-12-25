//
//  KoeHomeView.swift
//  koe: 「声」タブ。目線は 上（いまの状態）→ 中央（録音ボタン）→ 下（最新の結果・履歴）の順に流れる。
//  よく触るもの（録音ボタン・結果のコピーと共有・履歴）は親指が届く中央〜下に、
//  ときどきしか触らない設定（送り先・診断）は右上のボタンからシートに逃がしている
//

import SwiftUI
import UIKit
import UserNotifications

struct KoeHomeView: View {
    @EnvironmentObject private var keyboardConfiguration: KeyboardConfigurationState  // 設定シートの入力方法の切り替えが使う
    @ObservedObject private var rec = KoeRecorder.shared
    @ObservedObject private var history = KoeHistory.shared
    @State private var configured = KoeSettings.isConfigured
    @State private var modes: [KoeSettings.Mode] = KoeSettings.usesDevice ? KoeSettings.deviceModes : []
    @State private var mode = KoeSettings.mode
    @State private var showSettings = false
    /// 履歴のページへめくる（AppTabView が左右のページにしている）
    var openHistory: () -> Void = {}
    @State private var copied = false
    @State private var expanded = false
    // 1.1: キーボードを追加するまでの設定カードとガイド、プランの画面
    @ObservedObject private var setup = KoeKeyboardSetup.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showGuide = false
    @State private var showLaunchGuide = false
    @AppStorage(KoeLaunchGuide.usedKey) private var launchUsed = false
    @AppStorage(KoeLaunchGuide.cardClosedKey) private var launchCardClosed = false
    #if KOE_STORE
    @State private var showPlans = false
    /// クラウドのプランを持っていて、まだ送信の同意に答えていない人に、送る前の同意の画面を出す（復元・ほかの端末での購入・前の版から）
    @State private var askCloudConsent = false
    @ObservedObject private var subscription = KoeSubscription.shared
    #endif

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    header
                    if !setup.keyboardAdded {
                        KoeSetupCard(done: setup.doneCount(triedVoice: !history.items.isEmpty)) { showGuide = true }
                            .padding(.top, 16)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    } else if !launchUsed, !launchCardClosed {
                        KoeLaunchCard { showLaunchGuide = true } close: { launchCardClosed = true }
                            .padding(.top, 16)
                            .transition(.opacity)
                    }
                    modeChips.padding(.top, 18)
                    // ボタンの上は固定の余白: 結果カードが出ても、押す位置が動かない
                    Color.clear.frame(height: max(16, geo.size.height * 0.06))
                    KoeOrb(phase: rec.phase, level: { rec.audioLevel }) {
                        Task { await rec.toggle() }
                    }
                    .disabled(!configured)
                    .opacity(configured ? 1 : 0.45)
                    statusBlock.padding(.top, 14)
                    Spacer(minLength: 20)
                    VStack(spacing: 12) {
                        if !configured {
                            setupCard
                        } else if let latest = history.items.first {
                            latestCard(latest)
                        }
                        #if KOE_STORE
                        KoePlansEntry {
                            rec.log("プラン: 画面を開く")
                            showPlans = true
                        }
                        #endif
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .frame(minHeight: geo.size.height)
            }
            .scrollIndicators(.hidden)
            // 中身を上へ送ったときに、時計や電池の表示と重ならないようにぼかして消す（動かしていないときは背景と同じ色で見えない）
            .overlay(alignment: .top) {
                LinearGradient(stops: [.init(color: KoeTheme.background, location: 0.75), .init(color: KoeTheme.background.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: geo.safeAreaInsets.top)
                    .offset(y: -geo.safeAreaInsets.top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        #if KOE_STORE
        .safeAreaInset(edge: .bottom, spacing: 0) { KoeAdBanner() }  // 広告（プランを買った人には出さない）
        #endif
        .background(KoeBackdrop(phase: rec.phase))
        .animation(.spring(duration: 0.45), value: rec.phase)
        .animation(.spring(duration: 0.45), value: history.items.first)
        .onChange(of: history.items.first?.id) { expanded = false }
        .sensoryFeedback(.impact(weight: .heavy), trigger: rec.isRecording) { _, now in now }
        .sensoryFeedback(.impact(weight: .light), trigger: rec.isRecording) { _, now in !now }
        .sheet(isPresented: $showSettings, onDismiss: {
            configured = KoeSettings.isConfigured
            Task {
                await loadModes()
                await rec.resumeStandbyIfWanted()  // 送り先を設定した直後にも待機を始める（キーボードのマイクで画面を切り替えずに済むように）
                await rec.prepareDeviceSpeech()
            }
        }) {
            KoeSettingsSheet()
                .environmentObject(keyboardConfiguration)
        }
        .sheet(isPresented: $showGuide) {
            KoeKeyboardGuideSheet(triedVoice: !history.items.isEmpty)
        }
        .sheet(isPresented: $showLaunchGuide) {
            NavigationStack {
                KoeLaunchGuideView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("閉じる") { showLaunchGuide = false }.tint(KoeTheme.idle)
                        }
                    }
            }
            .presentationBackground(KoeTheme.background)
        }
        #if KOE_STORE
        .sheet(isPresented: $showPlans) { KoePlansView() }
        .sheet(isPresented: $askCloudConsent) { KoeCloudConsentView(purpose: .all) { _ in } }
        .onReceive(subscription.$active) { active in askCloudConsentIfNeeded(active: active) }
        .onChange(of: showSettings) { _, shown in if !shown { askCloudConsentIfNeeded() } }
        .onChange(of: showPlans) { _, shown in if !shown { askCloudConsentIfNeeded() } }
        .onChange(of: showLaunchGuide) { _, shown in if !shown { askCloudConsentIfNeeded() } }
        #endif
        .animation(.spring(duration: 0.45), value: setup.keyboardAdded)
        .animation(.spring(duration: 0.45), value: launchCardClosed)
        // 設定アプリでキーボードを追加して戻ってきたら、カードを消す
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { setup.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .koeModeChanged)) { _ in mode = KoeSettings.mode }
        .task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await loadModes()
        }
    }

    #if KOE_STORE
    /// プランを持っていて、クラウドの AI への送信にまだ答えていなければ、同意の画面を出す（ほかのシートが閉じきってから）
    private func askCloudConsentIfNeeded(active: Bool = KoeSubscription.cachedActive) {
        guard active, KoeCloud.configured, !KoeSettings.cloudConsentAsked else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard !KoeSettings.cloudConsentAsked, !showSettings, !showPlans, !showGuide, !showLaunchGuide, !askCloudConsent else { return }
            askCloudConsent = true
        }
    }
    #endif

    // MARK: 上: いまの状態と設定

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image("KoeStyleMark")
                .resizable()
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("KoeStyle")
                    .font(.largeTitle.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .fontDesign(.rounded)
                    .foregroundStyle(KoeTheme.textPrimary)
                Text("話して、整えて、入力する")
                    .font(.caption)
                    .foregroundStyle(KoeTheme.textTertiary)
            }
            Spacer()
            KoeStatusPill(phase: rec.phase, configured: configured)
            Button {
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(KoeTheme.textPrimary)
                    .frame(width: 40, height: 40)
                    .koeGlass(radius: 20)
            }
            .accessibilityLabel("設定")
        }
    }

    /// 文字起こしの整え方。決めたら触らないので、目立たせすぎない
    @ViewBuilder
    private var modeChips: some View {
        if modes.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "sparkles").font(.caption)
                Text(KoeSettings.modeName).font(.subheadline.weight(.medium))
                Text("一覧は PC と接続したときに出ます").font(.caption2).foregroundStyle(KoeTheme.textTertiary)
            }
            .foregroundStyle(KoeTheme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .koeGlass(radius: 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(modes) { m in
                        let selected = m.id == mode
                        Button {
                            mode = m.id
                            KoeSettings.setMode(id: m.id, name: m.name)
                        } label: {
                            Text(m.name)
                                .font(.subheadline.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? KoeTheme.textPrimary : KoeTheme.textSecondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(selected ? KoeTheme.idle.opacity(0.16) : KoeTheme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(selected ? KoeTheme.idle.opacity(0.55) : KoeTheme.stroke, lineWidth: 0.8))
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .sensoryFeedback(.selection, trigger: mode)
        }
    }

    // MARK: 中央: 録音ボタンの下の一言

    private var statusBlock: some View {
        VStack(spacing: 6) {
            switch rec.phase {
            case "recording":
                Text(rec.startedAt, style: .timer)
                    .font(.largeTitle.weight(.light))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(KoeTheme.textPrimary)
                Text(rec.recordingFromKeyboard ? "左上の ◀ で元のアプリに戻れます。そのまま話してください" : "止めると文字になります")
                    .font(.footnote)
                    .foregroundStyle(KoeTheme.textSecondary)
            case "processing":
                Text("文字にしています")
                    .font(.title2.weight(.medium))
                    .fontDesign(.rounded)
                    .foregroundStyle(KoeTheme.textPrimary)
                Text("このまま次も録れます")
                    .font(.footnote)
                    .foregroundStyle(KoeTheme.textSecondary)
            default:
                Text(configured ? "タップして話す" : "送り先が未設定です")
                    .font(.title2.weight(.medium))
                    .fontDesign(.rounded)
                    .foregroundStyle(KoeTheme.textPrimary)
                if configured, !rec.status.isEmpty, rec.status != "待機中" {
                    Text(rec.status)
                        .font(.footnote)
                        .foregroundStyle(KoeTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // クラウドを端末内に切り替えている理由（たくさん使われた月・日など）
                if KoeSettings.usesCloud || KoeSettings.usesCloudAI, let notice = KoeCloud.notice {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(KoeTheme.textTertiary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .contentTransition(.opacity)
    }

    // MARK: 下: 結果・最初の設定

    private var setupCard: some View {
        Button {
            showSettings = true
        } label: {
            HStack(spacing: 14) {
                KoeIconTile(symbol: "link", color: KoeTheme.idle, lit: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("送り先を設定する").font(.headline).foregroundStyle(KoeTheme.textPrimary)
                    Text("koe-desk の URL を貼るだけ").font(.footnote).foregroundStyle(KoeTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(KoeTheme.textTertiary)
            }
            .padding(16)
            .koeGlass()
        }
        .buttonStyle(.plain)
    }

    /// 最新の結果。コピーと共有はその場で、過去の分は下の「履歴」から
    private func latestCard(_ e: KoeEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(e.meta)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KoeTheme.textTertiary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !e.text.isEmpty {
                    ShareLink(item: e.text, subject: Text(e.shareTitle)) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KoeTheme.idle)
                            .frame(width: 30, height: 28)
                            .background(KoeTheme.idle.opacity(0.12), in: Capsule())
                    }
                    .accessibilityLabel("共有")
                    Button {
                        UIPasteboard.general.string = e.text
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Label(copied ? "コピー済み" : "コピー", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(copied ? KoeTheme.success : KoeTheme.idle)
                            .contentTransition(.symbolEffect(.replace))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background((copied ? KoeTheme.success : KoeTheme.idle).opacity(0.12), in: Capsule())
                    }
                    .sensoryFeedback(.success, trigger: copied) { _, now in now }
                }
            }
            Text(e.audio != nil ? "文字にできませんでした。履歴からやり直せます" : e.text)
                .font(.body)
                .foregroundStyle(KoeTheme.textPrimary)
                .lineLimit(expanded ? nil : 4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onTapGesture { expanded.toggle() }
            Divider().overlay(KoeTheme.stroke)
            Button {
                openHistory()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("履歴")
                    Text("\(history.items.count) 件").foregroundStyle(KoeTheme.textTertiary)
                    Spacer()
                    Text("左へめくっても開けます").font(.caption).foregroundStyle(KoeTheme.textTertiary)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(KoeTheme.textTertiary)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(KoeTheme.textPrimary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .koeGlass()
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func loadModes() async {
        modes = await KoeSettings.fetchModes()
        defer { KoeRecorder.shared.observeKeyboardModes() }  // キーボードのモード選択を受けられるように
        // PC 側でいまのモードが消えていたら先頭に切り替えて保存する（画面と送信のモードをそろえる）
        if !modes.contains(where: { $0.id == mode }), let first = modes.first {
            mode = first.id
            KoeSettings.setMode(id: first.id, name: first.name)
        }
    }
}

/// 右上の状態の札。点の色だけで状態が分かる
private struct KoeStatusPill: View {
    let phase: String
    let configured: Bool

    private var text: String {
        switch phase {
        case "recording": return "録音中"
        case "processing": return "処理中"
        case "standby": return "待機中"
        default: return configured ? "準備OK" : "未設定"
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(KoeTheme.accent(phase))
                .frame(width: 7, height: 7)
                .shadow(color: KoeTheme.accent(phase), radius: 4)
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(KoeTheme.textPrimary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .koeGlass(radius: 15)
        .accessibilityElement(children: .combine)
    }
}

/// カードの左の角丸アイコン。オンのときだけ光る
struct KoeIconTile: View {
    let symbol: String
    let color: Color
    let lit: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(lit ? color : KoeTheme.textTertiary)
            .frame(width: 42, height: 42)
            .background((lit ? color : KoeTheme.textPrimary).opacity(lit ? 0.14 : 0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .shadow(color: lit ? color.opacity(0.45) : .clear, radius: 10)
    }
}

/// 背景: 状態の色の光をひとつ。細かい点の格子で奥行きを出す
struct KoeBackdrop: View {
    let phase: String

    var body: some View {
        ZStack {
            KoeTheme.background
            RadialGradient(colors: [KoeTheme.accent(phase).opacity(0.10), .clear],  // 1.1: 紙の色を活かして光は控えめに
                           center: UnitPoint(x: 0.5, y: 0.45), startRadius: 10, endRadius: 380)
            Canvas { ctx, size in
                let step: CGFloat = 22
                var y: CGFloat = step / 2
                while y < size.height {
                    var x: CGFloat = step / 2
                    while x < size.width {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 0.7, y: y - 0.7, width: 1.4, height: 1.4)),
                                 with: .color(KoeTheme.textPrimary.opacity(0.05)))
                        x += step
                    }
                    y += step
                }
            }
            LinearGradient(colors: [.clear, KoeTheme.background.opacity(0.9)], startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: phase)
    }
}
