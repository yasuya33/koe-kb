//
//  KoeSupport.swift
//  koe: 1.1 設定の「ヘルプとフィードバック」から送るご意見・不具合の報告。
//  送り先はメール（mailAddress。空のあいだはメールの行を出さない）と GitHub Issues（誰でも読める公開の場）。
//  添えるのはアプリの版・iOS・機種・使っている AI と、選んだときだけ動作ログ（話した内容は含まない）。送る前に中身を見せる。
//

import SwiftUI
import UIKit

@MainActor
enum KoeSupport {
    /// お問い合わせのメールの宛先。空のあいだは「メールで送る」を出さない
    static let mailAddress = ""
    static let issuesURL = URL(string: "https://github.com/yasuya33/koe-kb/issues")!

    enum Kind: String, CaseIterable, Identifiable {
        case bug, idea, question
        var id: String { rawValue }
        var title: String {
            switch self {
            case .bug: "不具合"
            case .idea: "ご意見・ご要望"
            case .question: "質問"
            }
        }
        var prompt: String {
            switch self {
            case .bug: "どの画面で、何をしたら、どうなったか"
            case .idea: "あったらうれしい機能や、使いにくいところ"
            case .question: "分からないこと"
            }
        }
        /// GitHub のラベル（権限のない人が開いたときは GitHub が無視する）
        var label: String {
            switch self {
            case .bug: "bug"
            case .idea: "enhancement"
            case .question: "question"
            }
        }
    }

    struct Detail: Identifiable {
        let name: String
        let value: String
        var id: String { name }
    }

    /// 「1.1.0（11）」
    static var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v)（\(b)）"
    }

    /// 機種の識別子（例: iPhone17,1）
    static var model: String {
        var s = utsname()
        uname(&s)
        let id = withUnsafeBytes(of: s.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        return id.isEmpty ? UIDevice.current.model : id
    }

    /// TestFlight か Xcode から入れたビルド（中継・広告枠の値など、作り手向けの行を出す）
    static var isTestBuild: Bool {
        #if DEBUG
        return true
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }

    /// いっしょに送る情報
    static var details: [Detail] {
        var rows = [
            Detail(name: "アプリ", value: "KoeStyle \(version)"),
            Detail(name: "iOS", value: UIDevice.current.systemVersion),
            Detail(name: "機種", value: model),
        ]
        #if KOE_STORE
        rows.append(Detail(name: "文字起こし", value: KoeSettings.usesCloud ? "クラウド" : "この iPhone"))
        #else
        rows.append(Detail(name: "文字起こし", value: KoeSettings.place == "cloud" ? "クラウド" : KoeSettings.usesDevice ? "この iPhone" : "自宅 PC"))
        #endif
        rows.append(Detail(name: "整形・要約", value: !KoeSettings.usesDevice ? "自宅 PC" : KoeSettings.usesCloudAI ? "クラウド" : "この iPhone"))
        #if KOE_STORE
        let sub = KoeSubscription.shared
        rows.append(Detail(name: "プラン", value: sub.active ? "クラウド" : sub.adFree ? "広告なし" : "なし"))
        #endif
        return rows
    }

    static func subject(_ kind: Kind) -> String { "KoeStyle \(kind.title)（\(version)）" }

    /// 送る本文。logs が nil なら動作ログは付けない
    static func body(_ kind: Kind, text: String, logs: [String]?) -> String {
        var s = "【\(kind.title)】\n\(text.trimmingCharacters(in: .whitespacesAndNewlines))\n\n― いっしょに送る情報 ―\n"
        s += details.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
        if let logs, !logs.isEmpty {
            s += "\n\n― 動作ログ（新しい順。話した内容は含みません） ―\n" + logs.joined(separator: "\n")
        }
        return s
    }

    /// & や = も含めて割る（mailto と GitHub の問い合わせ文字列用）
    private static func encode(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    /// メールのアプリで開く下書き。宛先が無ければ nil
    static func mailURL(_ kind: Kind, text: String, logs: [String]?) -> URL? {
        guard !mailAddress.isEmpty else { return nil }
        return URL(string: "mailto:\(mailAddress)?subject=\(encode(subject(kind)))&body=\(encode(body(kind, text: text, logs: logs)))")
    }

    /// GitHub の新しい Issue の下書き。長すぎると開けないので、動作ログを古い方から削って収める
    static func issueURL(_ kind: Kind, text: String, logs: [String]?) -> URL? {
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").first.map(String.init) ?? ""
        let title = "\(kind.title): \(first.prefix(40))"
        var kept = logs.map { Array($0.prefix(20)) }
        while true {
            let q = "title=\(encode(title))&body=\(encode(body(kind, text: text, logs: kept)))&labels=\(kind.label)"
            let url = URL(string: issuesURL.absoluteString + "/new?" + q)
            if q.utf8.count <= 7000 || kept?.isEmpty != false { return url }
            kept?.removeLast()
        }
    }
}

/// ご意見・不具合を書いて、送る前に中身を見せるシート
struct KoeFeedbackSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var kind: KoeSupport.Kind
    @State private var text = ""
    @State private var attachLog: Bool
    @State private var note = ""
    @State private var noteOK = true
    private let logs: [String]

    init(kind: KoeSupport.Kind, logs: [String]) {
        _kind = State(initialValue: kind)
        _attachLog = State(initialValue: kind == .bug)
        self.logs = logs
    }

    private var sentLogs: [String]? { attachLog ? Array(logs.prefix(30)) : nil }
    private var ready: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var hasMail: Bool { !KoeSupport.mailAddress.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("種類", selection: $kind) {
                        ForEach(KoeSupport.Kind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(KoeTheme.surface)
                }
                Section {
                    TextField(kind.prompt, text: $text, axis: .vertical)
                        .lineLimit(6...14)
                        .listRowBackground(KoeTheme.surface)
                } header: {
                    Text("内容")
                }
                Section {
                    Toggle("動作ログを添える", isOn: $attachLog)
                        .tint(KoeTheme.idle)
                        .listRowBackground(KoeTheme.surface)
                    DisclosureGroup("いっしょに送る情報") {
                        ForEach(KoeSupport.details) { d in
                            LabeledContent(d.name, value: d.value).font(.footnote)
                        }
                        if let sentLogs {
                            ForEach(Array(sentLogs.enumerated()), id: \.offset) { _, line in
                                Text(line).font(.caption2.monospaced()).foregroundStyle(KoeTheme.textSecondary)
                            }
                        }
                    }
                    .tint(KoeTheme.textSecondary)
                    .listRowBackground(KoeTheme.surface)
                } footer: {
                    Text("アプリの版・iOS・機種・使っている AI を添えます。動作ログは操作の記録で、話した内容や文字にした文章は含みません。")
                }
                Section {
                    if hasMail {
                        Button { open(mail: true) } label: { Label("メールで送る", systemImage: "envelope") }
                            .disabled(!ready)
                            .listRowBackground(KoeTheme.surface)
                    }
                    Button { open(mail: false) } label: { Label("GitHub に書く（公開）", systemImage: "globe") }
                        .disabled(!ready)
                        .listRowBackground(KoeTheme.surface)
                    Button { copy() } label: { Label("内容をコピー", systemImage: "doc.on.doc") }
                        .disabled(!ready)
                        .listRowBackground(KoeTheme.surface)
                    if !note.isEmpty {
                        Text(note)
                            .font(.footnote)
                            .foregroundStyle(noteOK ? KoeTheme.success : KoeTheme.recording)
                            .listRowBackground(KoeTheme.surface)
                    }
                } footer: {
                    Text(hasMail
                         ? "メールは KoeStyle の作り手にだけ届きます。GitHub は誰でも読める公開の場で、GitHub のアカウントが要ります。名前や連絡先は書かないでください。"
                         : "GitHub は誰でも読める公開の場で、GitHub のアカウントが要ります。名前や連絡先は書かないでください。")
                }
            }
            .scrollContentBackground(.hidden)
            .background(KoeTheme.background.ignoresSafeArea())
            .navigationTitle("フィードバック")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .tint(KoeTheme.idle)
        .presentationBackground(KoeTheme.background)
        .presentationDragIndicator(.visible)
    }

    /// 全文をコピーしてから、メールのアプリか GitHub を開く（開けなかったとき・長くて削ったときは貼ってもらう）
    private func open(mail: Bool) {
        UIPasteboard.general.string = KoeSupport.body(kind, text: text, logs: sentLogs)
        let url = mail
            ? KoeSupport.mailURL(kind, text: text, logs: sentLogs)
            : KoeSupport.issueURL(kind, text: text, logs: sentLogs)
        Task {
            let opened: Bool
            if let url { opened = await UIApplication.shared.open(url) } else { opened = false }
            noteOK = opened
            if opened {
                note = mail
                    ? "メールのアプリを開きました。送ってくださると届きます。ありがとうございます。"
                    : "GitHub を開きました。足りない部分は、コピーしておいた全文を貼ってください。"
            } else {
                note = mail
                    ? "メールのアプリを開けませんでした。全文をコピーしたので、\(KoeSupport.mailAddress) 宛てのメールに貼ってください。"
                    : "GitHub を開けませんでした。全文をコピーしたので、あとで貼ってください。"
            }
        }
    }

    private func copy() {
        UIPasteboard.general.string = KoeSupport.body(kind, text: text, logs: sentLogs)
        noteOK = true
        note = "全文をコピーしました。"
    }
}
