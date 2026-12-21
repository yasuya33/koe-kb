//
//  KoeLaunchGuide.swift
//  KoeStyle: アプリを開かずに録音を始める設定（背面タップ / アクションボタン）の案内。
//  どちらも KoeToggleRecordingIntent（「KoeStyle で録音 / 停止」）を呼ぶ。設定アプリの奥の画面へは直接飛べないので、手順を順に見せる
//

import SwiftUI
import UIKit

enum KoeLaunchGuide {
    /// 「KoeStyle で録音 / 停止」が一度でも動いたか（背面タップ・アクションボタン・ショートカットのどれか）
    static let usedKey = "koe.launch.used"

    static func markUsed() { UserDefaults.standard.set(true, forKey: usedKey) }

    static func openShortcutsApp() {
        if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
    }
}

struct KoeLaunchGuideView: View {
    /// backTap / actionButton
    @AppStorage("koe.launch.method") private var method = "backTap"
    @AppStorage(KoeLaunchGuide.usedKey) private var used = false

    private var steps: [(String, String)] {
        if method == "actionButton" {
            return [
                ("「設定」アプリを開く", "ホーム画面の歯車のアイコンです。"),
                ("「アクションボタン」を開く", "設定の一覧の、上のほうにあります。"),
                ("「ショートカット」を表示する", "画面を左右にスワイプして、「ショートカット」の絵に合わせます。"),
                ("「KoeStyle で録音 / 停止」を選ぶ", "「ショートカットを選択」をタップし、「KoeStyle」の「録音 / 停止」を選びます。"),
            ]
        }
        return [
            ("「設定」アプリを開く", "ホーム画面の歯車のアイコンです。"),
            ("「アクセシビリティ」→「タッチ」と進む", "設定の一覧を少し下へ進むと「アクセシビリティ」があります。"),
            ("いちばん下の「背面タップ」を開く", "「タッチ」の画面の最後にあります。"),
            ("「ダブルタップ」か「トリプルタップ」を選ぶ", "たたく回数です。うっかり動かしたくなければ、3 回の「トリプルタップ」がおすすめです。"),
            ("「KoeStyle で録音 / 停止」を選ぶ", "一覧を下へ進み、「ショートカット」の中から選びます。"),
        ]
    }

    private var howToUse: String {
        method == "actionButton"
            ? "側面のアクションボタンを長押しすると録音が始まり、もう一度長押しすると止まります。"
            : "iPhone の背中を指で 2 回（トリプルタップなら 3 回）たたくと録音が始まり、もう一度たたくと止まります。"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("ワンタッチで録音を始める")
                    .font(.title2.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(KoeTheme.textPrimary)
                Text("KoeStyle を開かなくても、iPhone の背中をたたくか、アクションボタンを押すだけで録音できます。文字にした結果はクリップボードに入り、通知でも知らせます。")
                    .font(.subheadline)
                    .foregroundStyle(KoeTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                Text("どちらで始めますか")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KoeTheme.textPrimary)
                    .padding(.top, 22)
                Picker("始め方", selection: $method) {
                    Text("背面タップ").tag("backTap")
                    Text("アクションボタン").tag("actionButton")
                }
                .pickerStyle(.segmented)
                .padding(.top, 8)
                Text(method == "actionButton"
                     ? "アクションボタンは、本体の左側面のいちばん上にあるボタンです（iPhone 15 Pro 以降など）。無い機種では背面タップを使います。"
                     : "背面タップは、iPhone 8 以降のほとんどの機種で使えます。厚いケースを付けていると反応しにくいことがあります。")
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

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(KoeTheme.idle)
                            .padding(.top, 2)
                        Text("一覧に「KoeStyle で録音 / 停止」が見つからないときは、ショートカットアプリで右上の「＋」をタップし、「KoeStyle」を検索して「KoeStyle で録音 / 停止」を追加して保存します。そのあと、もう一度同じ一覧を開くと出てきます。")
                            .font(.footnote)
                            .foregroundStyle(KoeTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        KoeLaunchGuide.openShortcutsApp()
                    } label: {
                        Label("ショートカットアプリを開く", systemImage: "arrow.up.forward.square")
                            .font(.footnote.weight(.semibold))
                    }
                    .tint(KoeTheme.idle)
                    .padding(.leading, 26)
                }
                .padding(14)
                .background(KoeTheme.idle.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .background(KoeTheme.background.ignoresSafeArea())
        .navigationTitle("ワンタッチ録音")
        .navigationBarTitleDisplayMode(.inline)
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
