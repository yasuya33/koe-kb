//
//  KoeBar.swift
//  koe: 何も入力していないときの上の段。標準キーボードの上に「音声入力・ペースト・履歴」が並ぶだけの見た目にする
//

import Foundation
import SwiftUI
import UIKit

/// koe の文字起こしの履歴（キーボードから読む分）
public enum KoeKeyboardHistory {
    public struct Item: Codable, Sendable, Equatable {
        public let text: String
        public let date: Date

        public init(text: String, date: Date) {
            self.text = text
            self.date = date
        }
    }

    /// 本体アプリが最近の履歴を置く名前付きペーストボード（同じ開発者のアプリ同士で読める。App Group が無い署名でも届く）。
    /// 本体の MainApp/Features/Koe/KoeHistory.swift と同じ名前
    static let pasteboardName = "com.yasuya.koekb.history"
    private static let localKey = "koe.keyboardHistory"

    /// 本体の履歴。読めなければ、このキーボードが入力欄に入れた分
    @MainActor public static func load() -> [Item] {
        if let s = UIPasteboard(name: UIPasteboard.Name(pasteboardName), create: false)?.string,
           let items = try? JSONDecoder().decode([Item].self, from: Data(s.utf8)) {
            // 名前付きペーストボードは koe が終了すると消えるので、読めた一覧を手元にも残しておく（空なら本体で消された）
            if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: localKey) }
            return items
        }
        return local()
    }

    /// koe の結果を入力欄に入れたときに覚えておく（本体の履歴が読めないときの予備）
    public static func remember(_ text: String) {
        let items = [Item(text: text, date: Date())] + local().prefix(29)
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: localKey)
        }
    }

    private static func local() -> [Item] {
        guard let data = UserDefaults.standard.data(forKey: localKey) else { return [] }
        return (try? JSONDecoder().decode([Item].self, from: data)) ?? []
    }
}

@MainActor
struct KoeBar<Extension: ApplicationSpecificKeyboardViewExtension>: View {
    @Environment(\.userActionManager) private var action
    @EnvironmentObject private var variableStates: VariableStates
    let buttonHeight: CGFloat
    let undoAction: VariableStates.UndoAction?

    var body: some View {
        HStack(spacing: 2) {
            Button {
                KeyboardFeedback<Extension>.click()
                // KeyboardViewController.openApp が受け取り、koe が待機中なら画面を切り替えずに録音 / 停止する
                action.registerAction(.openApp("azooKey://koe/record"), variableStates: variableStates)
            } label: {
                if variableStates.koeRecording {
                    Label("停止", systemImage: "stop.fill").foregroundStyle(.red)
                } else if variableStates.koeWaiting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("文字起こし中")
                    }
                } else {
                    Label("音声入力", systemImage: "mic")
                }
            }
            .buttonStyle(ResultButtonStyle<Extension>(height: buttonHeight))
            .accessibilityLabel(variableStates.koeRecording ? "録音を止める" : "koe で音声入力")
            Spacer(minLength: 0)
            if let undoAction {
                Button("取り消す", systemImage: "arrow.uturn.backward") {
                    KeyboardFeedback<Extension>.click()
                    action.registerAction(undoAction.action, variableStates: variableStates)
                }
                .buttonStyle(ResultButtonStyle<Extension>(height: buttonHeight))
            }
            Button("ペースト", systemImage: "doc.on.clipboard") {
                KeyboardFeedback<Extension>.click()
                action.registerAction(.paste, variableStates: variableStates)
            }
            .buttonStyle(ResultButtonStyle<Extension>(height: buttonHeight))
            Button("履歴", systemImage: "clock.arrow.circlepath") {
                KeyboardFeedback<Extension>.click()
                variableStates.koeHistory = KoeKeyboardHistory.load()
            }
            .buttonStyle(ResultButtonStyle<Extension>(height: buttonHeight))
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 4)
    }
}

/// 上の段の「履歴」で開く一覧。タップで入力欄に入れて閉じる
@MainActor
struct KoeHistoryPanel<Extension: ApplicationSpecificKeyboardViewExtension>: View {
    @Environment(Extension.Theme.self) private var theme
    @Environment(\.userActionManager) private var action
    @EnvironmentObject private var variableStates: VariableStates
    let items: [KoeKeyboardHistory.Item]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("koe の履歴").font(.headline)
                Spacer()
                Button("閉じる") {
                    variableStates.koeHistory = nil
                }
                .font(.body.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            if items.isEmpty {
                Text("まだありません。koe で文字起こしすると、ここからタップで入力できます")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .opacity(0.6)
                    .padding(24)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            Button {
                                KeyboardFeedback<Extension>.click()
                                action.registerAction(.input(item.text, simplyInsert: true), variableStates: variableStates)
                                variableStates.koeHistory = nil
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.text)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(item.date, format: .relative(presentation: .named))
                                        .font(.caption2)
                                        .opacity(0.55)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 16)
                        }
                    }
                }
            }
        }
        .foregroundStyle(theme.resultTextColor.color)
        .frame(height: variableStates.interfaceSize.height)
    }
}
