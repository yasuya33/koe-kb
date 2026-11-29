//
//  KoeBar.swift
//  KoeStyle: 何も入力していないときの上の段（superwhisper と同じ並び）。
//  左にモード選択、その隣に履歴・ペースト、右端に録音ボタン（録音中は声の大きさの波と停止、文字起こし中は進行表示）
//

import Foundation
import SwiftUI
import UIKit

/// 本体アプリと共有する中身（履歴・モード一覧・いまのモード）と、キーボードで選んだモード
public enum KoeKeyboardStore {
    public struct Item: Codable, Sendable, Equatable {
        public let text: String
        public let date: Date

        public init(text: String, date: Date) {
            self.text = text
            self.date = date
        }
    }

    public struct Mode: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    struct Shared: Codable {
        var history: [Item]
        var modes: [Mode]
        var mode: String?
        var modeAt: Date?  // 本体でモードが最後に変わった時刻（キーボードで選んだものより新しければ本体が勝つ）
    }

    /// 本体 → キーボード: 名前付きペーストボード（同じ開発者のアプリ同士で読める。App Group が無い署名でも届く）。
    /// 本体の MainApp/Features/Koe/KoeHistory.swift と同じ名前・形
    static let sharedPasteboard = "com.yasuya.koekb.history"
    /// キーボード → 本体: 選んだモード。待機中の本体はバックグラウンドでペーストボードを読めないので、
    /// ID を Darwin 通知の名前の後ろに付けて送る（本体の KoeShared/KoeShared.swift の KoeDarwin.modePrefix と同じ）
    static let modePrefix = "com.yasuya.koekb.mode."
    private static let cacheKey = "koe.keyboardShared"
    private static let chosenKey = "koe.keyboardMode"
    private static let chosenAtKey = "koe.keyboardModeAt"

    /// 本体が置いた中身。名前付きペーストボードは本体が終了すると消えるので、読めた分を手元にも残しておく
    @MainActor static func shared() -> Shared {
        if let s = UIPasteboard(name: UIPasteboard.Name(sharedPasteboard), create: false)?.string,
           let v = try? JSONDecoder().decode(Shared.self, from: Data(s.utf8)) {
            save(v)
            let d = UserDefaults.standard
            // 選んだモードが本体に届いた、または後から本体で別のモードが選ばれた
            if d.string(forKey: chosenKey) == v.mode || (v.modeAt ?? .distantPast) > Date(timeIntervalSince1970: d.double(forKey: chosenAtKey)) {
                d.removeObject(forKey: chosenKey)
            }
            return v
        }
        return cached() ?? Shared(history: [], modes: [], mode: nil)
    }

    /// いまのモード（キーボードで選んだものが本体に届くまではそちらを出す）。まだ何も分からなければ nil
    @MainActor public static func currentMode() -> Mode? {
        let s = shared()
        guard let id = UserDefaults.standard.string(forKey: chosenKey) ?? s.mode else { return nil }
        return s.modes.first { $0.id == id } ?? Mode(id: id, name: id == "auto" ? "おまかせ" : id)
    }

    @MainActor static func choose(_ m: Mode) {
        UserDefaults.standard.set(m.id, forKey: chosenKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: chosenAtKey)
        sendMode(m.id)
    }

    /// 選んだモードを本体に渡す（待機中ならすぐ反映される。録音を始めるときにも渡し直す）
    public static func sendMode(_ id: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName((modePrefix + id) as CFString), nil, nil, true)
    }

    /// koe の結果を入力欄に入れたときに覚えておく（本体の履歴が読めないときの予備）
    public static func remember(_ text: String) {
        var s = cached() ?? Shared(history: [], modes: [], mode: nil)
        s.history = [Item(text: text, date: Date())] + s.history.prefix(29)
        save(s)
    }

    private static func cached() -> Shared? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(Shared.self, from: data)
    }

    private static func save(_ s: Shared) {
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }
}

/// 上の段から開く一覧
public enum KoePanel: Equatable {
    case history([KoeKeyboardStore.Item])
    case modes([KoeKeyboardStore.Mode], selected: String)
    case notice(title: String, text: String)
}

/// KoeStyle のアイコンの図柄（左の音の波 → 右の文字の行）。アプリアイコン（1024 角の x 218〜796, y 322〜702）と同じ形
public struct KoeStyleGlyph: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let s: CGFloat = min(rect.width / 578, rect.height / 380)
        let ox: CGFloat = rect.midX - 289 * s - 218 * s
        let oy: CGFloat = rect.midY - 190 * s - 322 * s
        var p = Path()
        let bars: [(CGFloat, CGFloat)] = [(250, 190), (352, 380), (454, 260)]  // 縦の棒の中心 x と高さ
        for (cx, h) in bars {
            let r = CGRect(x: ox + (cx - 32) * s, y: oy + (512 - h / 2) * s, width: 64 * s, height: h * s)
            p.addRoundedRect(in: r, cornerSize: CGSize(width: 32 * s, height: 32 * s))
        }
        let lines: [(CGFloat, CGFloat)] = [(404, 250), (512, 250), (620, 160)]  // 横線の中心 y と長さ
        for (cy, len) in lines {
            let r = CGRect(x: ox + 546 * s, y: oy + (cy - 29) * s, width: len * s, height: 58 * s)
            p.addRoundedRect(in: r, cornerSize: CGSize(width: 29 * s, height: 29 * s))
        }
        return p
    }
}

@MainActor
struct KoeBar<Extension: ApplicationSpecificKeyboardViewExtension>: View {
    @Environment(Extension.Theme.self) private var theme
    @Environment(\.userActionManager) private var action
    @EnvironmentObject private var variableStates: VariableStates
    let undoAction: VariableStates.UndoAction?

    /// 録音ボタンの色（アプリのアイコンと同じグラデーション）
    static var brand: LinearGradient {
        LinearGradient(colors: [Color(red: 0.20, green: 0.70, blue: 1.00), Color(red: 0.40, green: 0.30, blue: 0.95)],
                       startPoint: .top, endPoint: .bottom)
    }

    private var textColor: Color { theme.resultTextColor.color }
    /// 分からないうちは「おまかせ」と出すが、本体には送らない（本体のモードを勝手に変えない）
    private var mode: KoeKeyboardStore.Mode { variableStates.koeMode ?? .init(id: "auto", name: "おまかせ") }
    /// ボタンの高さ（段の高さに合わせる）
    private var h: CGFloat {
        min(38, Design.keyboardBarHeight(interfaceHeight: variableStates.interfaceSize.height,
                                         context: variableStates.layoutContext) * 0.8)
    }

    var body: some View {
        HStack(spacing: 4) {
            modePill
            if variableStates.koeNoFullAccess {
                // フルアクセスが無いと、文字起こしの結果（クリップボード経由）を読めず入力欄に入れられない
                Button {
                    KeyboardFeedback<Extension>.click()
                    variableStates.koePanel = .notice(
                        title: "フルアクセスをオンにしてください",
                        text: "文字起こしの結果はクリップボード経由で受け取るので、キーボードの「フルアクセス」が必要です。\n\n設定 → 一般 → キーボード → キーボード → KoeStyle →「フルアクセスを許可」をオンにしてください。"
                    )
                } label: {
                    Label("フルアクセスが必要", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            iconButton("clock.arrow.circlepath", "履歴") {
                variableStates.koePanel = .history(KoeKeyboardStore.shared().history)
            }
            iconButton("doc.on.clipboard", "ペースト") {
                action.registerAction(.paste, variableStates: variableStates)
            }
            if let undoAction {
                iconButton("arrow.uturn.backward", "取り消す") {
                    action.registerAction(undoAction.action, variableStates: variableStates)
                }
            }
            Spacer(minLength: 4)
            recordControl
        }
        .foregroundStyle(textColor)
        .padding(.horizontal, 8)
        .animation(.spring(duration: 0.3), value: variableStates.koeRecording)
        .animation(.spring(duration: 0.3), value: variableStates.koeWaiting)
    }

    /// 左: いまのモード。タップで一覧
    private var modePill: some View {
        Button {
            KeyboardFeedback<Extension>.click()
            let s = KoeKeyboardStore.shared()
            variableStates.koePanel = .modes(s.modes.isEmpty ? [mode] : s.modes, selected: mode.id)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 12, weight: .semibold))
                Text(mode.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(0.55)
            }
            .padding(.horizontal, 12)
            .frame(height: h)
            .background(Capsule().fill(textColor.opacity(0.09)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("モード: \(mode.name)")
    }

    private func iconButton(_ symbol: String, _ label: String, run: @escaping () -> Void) -> some View {
        Button {
            KeyboardFeedback<Extension>.click()
            run()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: h, height: h)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// 右端: 録音 / 停止。録音中は声の大きさの波、文字起こし中は進行表示
    private var recordControl: some View {
        Button {
            KeyboardFeedback<Extension>.click()
            // KeyboardViewController.openApp が受け取り、KoeStyle が待機中なら画面を切り替えずに録音 / 停止する。
            // 待機が切れていれば KoeStyle が開く（URL のモードで録音を始める）
            var url = "azooKey://koe/record"
            if let id = variableStates.koeMode?.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
                url += "?mode=\(id)"
            }
            action.registerAction(.openApp(url), variableStates: variableStates)
        } label: {
            Group {
                if variableStates.koeRecording {
                    HStack(spacing: 8) {
                        KoeLevelBars()
                            .frame(width: 66, height: h * 0.55)
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: h - 8, height: h - 8)
                            .background(Circle().fill(Color.red))
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 4)
                    .frame(height: h)
                    .background(Capsule().fill(Color.red.opacity(0.14)))
                } else if variableStates.koeWaiting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("文字起こし中").font(.footnote.weight(.medium))
                    }
                    .padding(.horizontal, 12)
                    .frame(height: h)
                    .background(Capsule().fill(textColor.opacity(0.09)))
                } else {
                    KoeStyleGlyph()
                        .fill(Color.white)
                        .frame(width: h * 0.56, height: h * 0.38)
                        .frame(width: h, height: h)
                        .background(Circle().fill(Self.brand))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(variableStates.koeRecording ? "録音を止める" : "KoeStyle で音声入力")
    }
}

/// 録音中の声の大きさ。1 秒に 10 回変わるので VariableStates とは分ける（キーボード全体を描き直さないように）
@MainActor
public final class KoeLevelMeter: ObservableObject {
    public static let shared = KoeLevelMeter()
    @Published public var levels: [Double] = []  // 0〜1、新しいものが後ろ
}

/// 録音中の声の大きさ（新しいものが右）
private struct KoeLevelBars: View {
    @ObservedObject private var meter = KoeLevelMeter.shared
    private static let count = 12

    var body: some View {
        let levels = meter.levels
        let padded = Array(repeating: 0.0, count: max(0, Self.count - levels.count)) + levels.suffix(Self.count)
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 2) {
                ForEach(Array(padded.enumerated()), id: \.offset) { _, v in
                    Capsule()
                        .fill(Color.red)
                        .frame(height: max(3, geo.size.height * (0.15 + 0.85 * v)))
                }
            }
            .frame(maxHeight: .infinity)
        }
        .animation(.linear(duration: 0.1), value: levels)
    }
}

/// 上の段の「履歴」「モード」で開く一覧
@MainActor
struct KoePanelView<Extension: ApplicationSpecificKeyboardViewExtension>: View {
    @Environment(Extension.Theme.self) private var theme
    @Environment(\.userActionManager) private var action
    @EnvironmentObject private var variableStates: VariableStates
    let panel: KoePanel
    @State private var copied: Int?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("閉じる") {
                    variableStates.koePanel = nil
                }
                .font(.body.weight(.semibold))
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            switch panel {
            case let .history(items):
                if items.isEmpty {
                    note("まだありません。KoeStyle で文字起こしすると、ここからタップで入力できます")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                                historyRow(i, item)
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                }
            case let .modes(modes, selected):
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(modes) { m in
                            Button {
                                KeyboardFeedback<Extension>.click()
                                KoeKeyboardStore.choose(m)
                                variableStates.koeMode = m
                                variableStates.koePanel = nil
                            } label: {
                                HStack {
                                    Text(m.name)
                                    Spacer()
                                    if m.id == selected {
                                        Image(systemName: "checkmark").font(.body.weight(.semibold))
                                    }
                                }
                                .padding(.horizontal, 16)
                                .frame(height: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 16)
                        }
                        if modes.count <= 1 {
                            note("モードの一覧は、KoeStyle アプリを PC とつながった状態で一度開くと出ます")
                        }
                    }
                }
            case let .notice(_, text):
                ScrollView {
                    Text(text)
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
        }
        .foregroundStyle(theme.resultTextColor.color)
        .frame(height: variableStates.interfaceSize.height)
    }

    private var title: String {
        switch panel {
        case .history: "履歴（タップで入力）"
        case .modes: "モード"
        case let .notice(title, _): title
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .multilineTextAlignment(.center)
            .opacity(0.6)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// タップで入力欄に入れて閉じる。右のボタンでコピーだけもできる
    private func historyRow(_ i: Int, _ item: KoeKeyboardStore.Item) -> some View {
        HStack(spacing: 8) {
            Button {
                KeyboardFeedback<Extension>.click()
                action.registerAction(.input(item.text, simplyInsert: true), variableStates: variableStates)
                variableStates.koePanel = nil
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
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                UIPasteboard.general.string = item.text
                copied = i
                Task {
                    try? await Task.sleep(for: .seconds(1.2))
                    if copied == i { copied = nil }
                }
            } label: {
                Image(systemName: copied == i ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("コピー")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
    }
}
