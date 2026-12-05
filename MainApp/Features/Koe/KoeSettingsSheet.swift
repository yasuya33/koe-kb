//
//  KoeSettingsSheet.swift
//  koe: 右上のボタンから開く設定。最初に一度だけ・困ったときだけ触るもの（送り先・入力方法・見た目・使い方・診断・ライセンス）をまとめた
//

import SwiftUI
import UIKit

struct KoeSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var rec = KoeRecorder.shared
    @State private var pasted = ""
    @State private var note = ""
    @State private var noteOK = true
    @State private var configured = KoeSettings.hasServer
    @State private var usesDevice = KoeSettings.usesDevice
    @State private var localModel = KoeSettings.localModel
    @ObservedObject private var downloads = KoeModelDownloads.shared
    @State private var confirmReset = false
    @State private var appearance = KoeSettings.appearance

    var body: some View {
        NavigationStack {
            Form {
                #if KOE_STORE
                placeSection
                #else
                if KoeSettings.deviceAvailable { engineSection }
                #endif
                if usesDevice { aiSection }
                #if !KOE_STORE
                if !usesDevice { serverSection }
                #endif
                layoutSection
                appearanceSection
                guideSection
                diagnosticsSection
                licenseSection
            }
            .scrollContentBackground(.hidden)
            .background(KoeTheme.background.ignoresSafeArea())
            .navigationTitle("KoeStyle の設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }.tint(KoeTheme.idle)
                }
            }
        }
        .presentationBackground(KoeTheme.background)
        .presentationDragIndicator(.visible)
    }

    // MARK: 文字起こしの場所

    /// ストア版: 自宅 PC は無し。クラウドは今後
    private var placeSection: some View {
        Section {
            LabeledContent("この iPhone", value: "使用中")
                .listRowBackground(KoeTheme.surface)
            LabeledContent("クラウド", value: "準備中")
                .foregroundStyle(KoeTheme.textTertiary)
                .listRowBackground(KoeTheme.surface)
        } header: {
            Text("文字起こしの場所")
        } footer: {
            Text("声も文章も、この iPhone の外に出ません。初回だけ日本語のモデルをダウンロードします。より高い精度のクラウドは、今後追加する予定です。")
        }
    }

    private var engineSection: some View {
        Section {
            Picker("文字起こしの場所", selection: $usesDevice) {
                Text("この iPhone").tag(true)
                Text("自宅 PC").tag(false)
            }
            .pickerStyle(.segmented)
            .onChange(of: usesDevice) { _, v in KoeSettings.usesDevice = v }
            .listRowBackground(KoeTheme.surface)
        } header: {
            Text("文字起こしの場所")
        } footer: {
            Text(usesDevice
                 ? "声も文章も、この iPhone の外に出ません。初回だけ日本語のモデルをダウンロードします。「おまかせ」で「えー」などを除いて整えるのは、Apple Intelligence が使える iPhone だけです。"
                 : "自分の PC で動かす koe-desk に送ります（上級者向け）。")
        }
    }

    // MARK: 整形・議事録の AI（この iPhone）

    private var aiSection: some View {
        Section {
            Picker("AI", selection: $localModel) {
                Text("Apple Intelligence（標準）").tag(KoeLocalModel?.none)
                ForEach(KoeLocalModel.allCases) { m in
                    Text(m.name).tag(Optional(m))
                }
            }
            .onChange(of: localModel) { _, v in KoeSettings.localModel = v }
            .listRowBackground(KoeTheme.surface)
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
            Text("整形・議事録の AI")
        } footer: {
            Text("標準は Apple Intelligence（iPhone 15 Pro 以降で、設定でオンのとき）。高性能モデルは、選んだ人だけダウンロードして使います（iPhone 15 Pro 以降・メモリ 8 GB 向け）。高性能モデルを使うのは KoeStyle の画面を開いているときだけで、裏では標準の AI を使います。どちらも文章は iPhone の外に出ません。")
        }
        .id(downloads.version)
    }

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
                            ? "モードで「議事録」を選び、中央のボタンで録音（最長 3 時間）。録音しながら 3 分ごとに文字にして要約を進め、止めると要点・決まったこと・やることにまとめます。画面を開いたままだと、高性能モデルも使えます。全文は「元の言葉」で見られ、履歴の「議事録」からあとで作り直せます。"
                            : "モードで「議事録」を選び、中央のボタンで録音（最長 3 時間）。止めると PC が議事録にまとめます。そのまま録っておき、あとで履歴の「形を変える」から議事録にもできます。共有は履歴から。")
            KoeGuideRow(symbol: "hand.tap", title: "背面タップ",
                        text: "設定 → アクセシビリティ → タッチ → 背面タップ →「KoeStyle で録音 / 停止」。結果はクリップボードと通知に届きます。")
            KoeGuideRow(symbol: "capsule.portrait", title: "Dynamic Island",
                        text: "長押しで停止・待機の終了ができます。ロック画面にも同じボタンが出ます。")
            KoeGuideRow(symbol: "lock.open", title: "キーボードの追加とフルアクセス",
                        text: "下のボタンで設定アプリを開き、「キーボード」で KoeStyle と「フルアクセスを許可」をオン。フルアクセスは結果を入力欄に入れるのに使います。")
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
            LabeledContent("キーボード連携", value: KoeKeys.groupAvailable ? "App Group" : "クリップボード経由")
                .listRowBackground(KoeTheme.surface)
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
        } header: {
            Text("診断")
        } footer: {
            Text("うまく動かないときは、動作ログをコピーして送ってください（話した内容と鍵は含みません）。")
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
