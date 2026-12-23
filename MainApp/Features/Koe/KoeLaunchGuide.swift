//
//  KoeLaunchGuide.swift
//  KoeStyle: アプリを開かずに録音を始める設定（アクションボタン / 背面タップ / コントロールセンター）の案内。
//  どれも「KoeStyle で録音 / 停止」を動かす。この項目はアプリを入れると iOS が用意する（背面タップの一覧に、追加しなくても出るかは実機で未確認）。
//  設定アプリの奥の画面へ直接飛ぶ公開の方法は無いので、検索する言葉をコピーして設定を開き、続きの手順を通知で上に出す
//

import SwiftUI
import UIKit
import UserNotifications

enum KoeLaunchGuide {
    /// 「KoeStyle で録音 / 停止」が一度でも動いたか（どの始め方でも）
    static let usedKey = "koe.launch.used"
    /// ホームのカードを「あとで」で閉じたか
    static let cardClosedKey = "koe.launch.cardClosed"
    private static let hintID = "koe.launch.hint"

    /// 「KoeStyle で録音 / 停止」だけを入れたショートカットの共有リンク（https://www.icloud.com/shortcuts/…）。1 タップで追加できる。
    /// shortcut: まだ無い（作れるのは iPhone か Mac のショートカットアプリだけ）。リンクを作ったらここに入れる
    static let sharedShortcut: URL? = nil

    static func markUsed() { UserDefaults.standard.set(true, forKey: usedKey) }

    /// 側面にアクションボタンがある機種か（iPhone 15 Pro / Pro Max と、16 以降）。始め方の最初の選択に使うだけ
    static let hasActionButton: Bool = {
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        guard machine.hasPrefix("iPhone"), let major = machine.dropFirst(6).split(separator: ",").first.flatMap({ Int($0) }) else { return false }
        return major >= 17 || machine == "iPhone16,1" || machine == "iPhone16,2"
    }()

    /// 検索する言葉をコピーして設定アプリを開く。少しあとに、続きの手順を通知で設定アプリの上に出す
    @MainActor static func openSettings(search: String, hint: String) {
        UIPasteboard.general.string = search
        let c = UNMutableNotificationContent()
        c.title = "設定の検索に「\(search)」を貼り付け"
        c.body = hint
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: hintID, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)))
        KoeKeyboardSetup.openSettingsApp()
    }

    static func clearHint() {
        let nc = UNUserNotificationCenter.current()
        nc.removePendingNotificationRequests(withIdentifiers: [hintID])
        nc.removeDeliveredNotifications(withIdentifiers: [hintID])
    }

    /// ショートカットを追加する画面（共有リンクが無ければショートカットアプリ）
    @MainActor static func openShortcuts() {
        if let url = sharedShortcut ?? URL(string: "shortcuts://") { UIApplication.shared.open(url) }
    }
}

/// ホームに出す「ワンタッチ録音」の案内（キーボードの設定が済み、まだ一度も使っていないとき）
struct KoeLaunchCard: View {
    let action: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 12) {
                    KoeIconTile(symbol: "hand.tap", color: KoeTheme.idle, lit: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("アプリを開かずに録音する")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(KoeTheme.textPrimary)
                        Text("ボタンや背面タップで始められます（設定は1分）")
                            .font(.footnote)
                            .foregroundStyle(KoeTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KoeTheme.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("この案内を閉じる")
        }
        .padding(.leading, 16)
        .padding(.vertical, 10)
        .background(KoeTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(KoeTheme.idle.opacity(0.35), lineWidth: 1))
    }
}

struct KoeLaunchGuideView: View {
    /// actionButton / backTap / control
    @AppStorage("koe.launch.method") private var method = KoeLaunchGuide.hasActionButton ? "actionButton" : "control"
    @AppStorage(KoeLaunchGuide.usedKey) private var used = false
    @Environment(\.scenePhase) private var scenePhase

    /// 設定アプリの検索に入れる言葉（コントロールセンターは設定アプリを使わないので nil）
    private var search: String? {
        switch method {
        case "actionButton": "アクションボタン"
        case "backTap": "背面タップ"
        default: nil
        }
    }

    /// 設定アプリの上に出す通知の本文
    private var hint: String {
        method == "actionButton"
            ? "「ショートカット」までスワイプ → 「ショートカットを選択」 → KoeStyle の「録音 / 停止」"
            : "「トリプルタップ」→ 下の「ショートカット」の欄の「KoeStyle で録音 / 停止」"
    }

    private var steps: [(String, String)] {
        switch method {
        case "actionButton":
            return [
                ("設定で「アクションボタン」を開く", "下のボタンを押すと「アクションボタン」をコピーして設定が開きます。設定の一覧まで戻り、検索に貼り付けます。一覧の上のほうにもあります。"),
                ("KoeStyle の「録音 / 停止」を選ぶ", "左右にスワイプして「ショートカット」に合わせ、「ショートカットを選択」から選びます。"),
            ]
        case "backTap":
            return [
                ("設定で「背面タップ」を開く", "下のボタンを押すと「背面タップ」をコピーして設定が開きます。設定の一覧まで戻り、検索に貼り付けます。「アクセシビリティ」→「タッチ」のいちばん下にもあります。"),
                ("「KoeStyle で録音 / 停止」を選ぶ", "「トリプルタップ」（3 回たたく）を選び、下のほうの「ショートカット」の欄から選びます。"),
            ]
        default:
            return [
                ("コントロールセンターを開く", "画面の右上から下へ（ホームボタンのある機種は下端から上へ）スワイプし、左上の「＋」を押します。"),
                ("KoeStyle の「録音 / 停止」を足す", "「コントロールを追加」を押し、「KoeStyle」を検索して選びます。"),
            ]
        }
    }

    private var howToUse: String {
        switch method {
        case "actionButton": "側面のアクションボタンを長押しすると録音が始まり、もう一度長押しすると止まります。"
        case "backTap": "iPhone の背中を指で 3 回たたくと録音が始まり、もう一度たたくと止まります。"
        default: "コントロールセンターの「録音 / 停止」を押すと録音が始まり、もう一度押すと止まります。"
        }
    }

    private var about: String {
        switch method {
        case "actionButton": "本体の左側面のいちばん上のボタンです（iPhone 15 Pro・16 以降）。"
        case "backTap": "iPhone の背中をたたきます。厚いケースを付けていると反応しにくいことがあります。"
        default: "設定アプリもショートカットも使わずに足せます。ロック画面にも置けます。"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("ワンタッチで録音を始める")
                    .font(.title2.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(KoeTheme.textPrimary)
                Text("KoeStyle を開かなくても録音できます。文字にした結果はクリップボードに入り、通知でも知らせます。")
                    .font(.subheadline)
                    .foregroundStyle(KoeTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                Picker("始め方", selection: $method) {
                    if KoeLaunchGuide.hasActionButton || method == "actionButton" { Text("ボタン").tag("actionButton") }
                    Text("コントロール").tag("control")
                    Text("背面タップ").tag("backTap")
                }
                .pickerStyle(.segmented)
                .padding(.top, 18)
                Text(about)
                    .font(.footnote)
                    .foregroundStyle(KoeTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                VStack(spacing: 10) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                        step(i + 1, s.0, s.1)
                    }
                    step(steps.count + 1, "ためしてみる", used ? howToUse : howToUse + "はじめての時は、マイクと通知の許可を聞かれたら「許可」を選びます。", done: used)
                }
                .padding(.top, 18)

                if method != "control" { missingNote.padding(.top, 18) }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let search {
                Button {
                    KoeLaunchGuide.openSettings(search: search, hint: hint)
                } label: {
                    Label("「\(search)」をコピーして設定を開く", systemImage: "arrow.up.forward.square")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(KoeTheme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(KoeTheme.idle, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(KoeTheme.background)
            }
        }
        .scrollContentBackground(.hidden)
        .background(KoeTheme.background.ignoresSafeArea())
        .navigationTitle("ワンタッチ録音")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { KoeLaunchGuide.clearHint() }
        }
    }

    /// 一覧に出てこないとき（iOS がまだ項目を読み込んでいない・背面タップが追加済みのものしか出さない、など）
    private var missingNote: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle")
                    .foregroundStyle(KoeTheme.idle)
                    .padding(.top, 2)
                Text(KoeLaunchGuide.sharedShortcut != nil
                     ? "一覧に「KoeStyle で録音 / 停止」が見つからないときは、下のボタンで追加してから、同じ一覧をもう一度開きます。"
                     : "一覧に「KoeStyle で録音 / 停止」が見つからないときは、ショートカットアプリの「＋」で「KoeStyle」を検索し、「KoeStyle で録音 / 停止」を追加してから、同じ一覧をもう一度開きます。")
                    .font(.footnote)
                    .foregroundStyle(KoeTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                KoeLaunchGuide.openShortcuts()
            } label: {
                Label(KoeLaunchGuide.sharedShortcut != nil ? "ショートカットを追加する" : "ショートカットアプリを開く", systemImage: "arrow.up.forward.square")
                    .font(.footnote.weight(.semibold))
            }
            .tint(KoeTheme.idle)
            .padding(.leading, 26)
        }
        .padding(14)
        .background(KoeTheme.idle.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func step(_ number: Int, _ title: String, _ text: String, done: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(done ? KoeTheme.success : KoeTheme.idle)
                if done {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(KoeTheme.onAccent)
                } else {
                    Text("\(number)").font(.subheadline.weight(.bold)).foregroundStyle(KoeTheme.onAccent)
                }
            }
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(KoeTheme.textPrimary)
                Text(done ? "動くのを確かめました。" + text : text)
                    .font(.footnote)
                    .foregroundStyle(done ? KoeTheme.success : KoeTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(KoeTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(KoeTheme.stroke, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("手順\(number)、\(title)、\(done ? "済み" : text)")
    }
}
