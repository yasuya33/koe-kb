//
//  KoeKeyboardSetup.swift
//  KoeStyle 1.1: キーボードを追加するまで、ホームに出す設定カードと、3 つの手順のガイド（シート）。
//  手順: 1 声を文字にしてみる（履歴が 1 件以上） / 2 キーボードに追加（activeInputModes） / 3 フルアクセス（キーボードが App Group に書いた印）。
//  カードはキーボードを追加すると消える。ガイドは設定アプリから戻ったときに追加済みなら自動で閉じる
//

import enum AzooKeyUtils.SharedStore
import SwiftUI
import UIKit

/// キーボードの設定がどこまで済んだか。画面に戻るたびに読み直す
@MainActor
final class KoeKeyboardSetup: ObservableObject {
    static let shared = KoeKeyboardSetup()

    @Published private(set) var keyboardAdded = SharedStore.checkKeyboardActivation()
    /// キーボードがフルアクセスありで一度でも開かれたか（無ければ未確認。フルアクセスが無いと App Group に書けない）
    @Published private(set) var fullAccessSeen = KoeKeys.defaults.bool(forKey: KoeKeys.keyboardFullAccess)

    func refresh() {
        let added = SharedStore.checkKeyboardActivation()
        if added != keyboardAdded { keyboardAdded = added }
        let seen = KoeKeys.defaults.bool(forKey: KoeKeys.keyboardFullAccess)
        if seen != fullAccessSeen { fullAccessSeen = seen }
    }

    /// 済んだ手順の数（3 つのうち）
    func doneCount(triedVoice: Bool) -> Int {
        [triedVoice, keyboardAdded, keyboardAdded && fullAccessSeen].filter { $0 }.count
    }

    static func openSettingsApp() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: ホームのカード

/// ホームの見出しの下に出す「キーボードを追加しましょう」。押すとガイドを開く
struct KoeSetupCard: View {
    let done: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    KoeIconTile(symbol: "keyboard", color: KoeTheme.idle, lit: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("キーボードを追加しましょう")
                            .font(.headline)
                            .foregroundStyle(KoeTheme.textPrimary)
                        Text("どのアプリでも、声で入力できるようになります")
                            .font(.footnote)
                            .foregroundStyle(KoeTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    ProgressView(value: Double(done), total: 3)
                        .tint(KoeTheme.idle)
                    Text("\(done) / 3 済み")
                        .font(.caption)
                        .foregroundStyle(KoeTheme.textSecondary)
                        .monospacedDigit()
                }
                Text("設定を続ける（1分）")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(KoeTheme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(KoeTheme.idle, in: Capsule())
            }
            .padding(16)
            .background(KoeTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(KoeTheme.idle.opacity(0.35), lineWidth: 1))
            .shadow(color: KoeTheme.idle.opacity(0.10), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("キーボードの追加の手順を開きます")
    }
}

// MARK: ガイド（シート）

/// 「キーボードを追加する」3 つの手順。設定アプリから戻って追加済みなら自動で閉じる
struct KoeKeyboardGuideSheet: View {
    let triedVoice: Bool
    @ObservedObject private var setup = KoeKeyboardSetup.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private enum StepState { case done, current, todo }

    private var states: [StepState] {
        let done = [triedVoice, setup.keyboardAdded, setup.keyboardAdded && setup.fullAccessSeen]
        let current = done.firstIndex(of: false)
        return done.indices.map { i -> StepState in done[i] ? .done : (i == current ? .current : .todo) }
    }

    /// 残りの手順の数
    private var remaining: Int { states.filter { $0 != .done }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(remaining == 0 ? "キーボードの設定は済みです" : "キーボードの設定があと\(remaining)つです")
                        .font(.title2.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(KoeTheme.textPrimary)
                    Text("3つ済ませると、LINE やメモなど、どのアプリでも声で入力できます。")
                        .font(.subheadline)
                        .foregroundStyle(KoeTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)

                    VStack(spacing: 10) {
                        step(1, states[0], "声を文字にしてみる",
                             "ホームの丸いボタンを押して話すと、文字になります。")
                        step(2, states[1], "KoeStyle をキーボードに追加",
                             "設定アプリの「キーボード」で KoeStyle をオンにします。")
                        step(3, states[2], "フルアクセスを許可",
                             "同じ画面で「フルアクセスを許可」をオンにします。文字にした結果を入力欄に入れるのに使います。")
                    }
                    .padding(.top, 22)

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(KoeTheme.idle)
                            .padding(.top, 2)
                        Text("追加したら、キーボードの上の段のマイクで録音できます。終わって戻ると、この画面は自動で閉じます。")
                            .font(.footnote)
                            .foregroundStyle(KoeTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .background(KoeTheme.idle.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.top, 18)
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    KoeKeyboardSetup.openSettingsApp()
                } label: {
                    Label("設定アプリを開く", systemImage: "arrow.up.forward.square")
                        .font(.body.weight(.bold))
                        .foregroundStyle(KoeTheme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(KoeTheme.idle, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(KoeTheme.background)
            }
            .scrollContentBackground(.hidden)
            .background(KoeTheme.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("あとで") { dismiss() }.tint(KoeTheme.idle)
                }
            }
        }
        .presentationBackground(KoeTheme.background)
        .presentationDragIndicator(.visible)
        // 設定アプリから戻ったら読み直し、追加済みなら閉じる
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            setup.refresh()
            if setup.keyboardAdded { dismiss() }
        }
        .onAppear { setup.refresh() }
    }

    private func step(_ number: Int, _ state: StepState, _ title: String, _ text: String) -> some View {
        HStack(alignment: state == .done ? .center : .top, spacing: 12) {
            ZStack {
                Circle().fill(state == .done ? KoeTheme.success : state == .current ? KoeTheme.idle : KoeTheme.textPrimary.opacity(0.07))
                if state == .done {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(KoeTheme.onAccent)
                } else {
                    Text("\(number)").font(.subheadline.weight(.bold))
                        .foregroundStyle(state == .current ? KoeTheme.onAccent : KoeTheme.textSecondary)
                }
            }
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(state == .done ? .medium : .bold))
                    .foregroundStyle(state == .done ? KoeTheme.textSecondary : KoeTheme.textPrimary)
                if state == .done {
                    Text("済み").font(.caption).foregroundStyle(KoeTheme.success)
                } else {
                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(KoeTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(state == .current ? KoeTheme.surface : KoeTheme.surface.opacity(0.8),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(state == .current ? KoeTheme.idle.opacity(0.45) : KoeTheme.stroke, lineWidth: state == .current ? 1 : 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("手順\(number)、\(title)、\(state == .done ? "済み" : text)")
    }
}
