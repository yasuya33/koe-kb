//
//  KoeHomeView.swift
//  koe: 「声」タブ。録音ボタン・モード・送り先の設定・使い方・動作ログ
//

import SwiftUI
import UIKit
import UserNotifications

struct KoeHomeView: View {
    @ObservedObject private var rec = KoeRecorder.shared
    @State private var pasted = ""
    @State private var configured = KoeSettings.isConfigured
    @State private var modes: [KoeSettings.Mode] = []
    @State private var mode = KoeSettings.mode
    @State private var note = ""
    @State private var minutes = KoeSettings.sessionMinutes

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        Task { await rec.toggle() }
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: rec.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                                .font(.system(size: 72))
                                .foregroundStyle(rec.isRecording ? .red : .orange)
                            Spacer()
                        }
                    }
                    .disabled(!configured)
                    Text(rec.status).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    if !rec.lastText.isEmpty {
                        Text(rec.lastText).textSelection(.enabled)
                    }
                }

                Section {
                    if rec.inSession {
                        Label("待機中: キーボードのマイクで、画面を切り替えずに録音 / 停止できます", systemImage: "waveform")
                            .foregroundStyle(.green)
                        Text("左上の「◀」で元のアプリに戻ってください。").foregroundStyle(.secondary)
                        Button("待機を終える（マイクを閉じる）", role: .destructive) { rec.endSession() }
                    } else {
                        Button("待機を始める") {
                            Task {
                                do {
                                    try await rec.startSessionForKeyboard()
                                } catch {
                                    rec.status = error.localizedDescription
                                }
                            }
                        }
                        .disabled(!configured)
                    }
                    Picker("使わなければ終える", selection: $minutes) {
                        ForEach([1, 5, 15, 30], id: \.self) { Text("\($0) 分").tag($0) }
                    }
                    .onChange(of: minutes) { _, m in KoeSettings.sessionMinutes = m }
                } header: {
                    Text("キーボードから録音（待機）")
                } footer: {
                    Text("キーボードのマイクを初めて押すと koe-kb が開き、待機に入ります。待機中はマイクを開いたまま（画面上部にオレンジの点）なので、電池を少し使います。")
                }

                Section("モード") {
                    if modes.isEmpty {
                        Text("いまのモード: \(KoeSettings.modeName)（一覧は Tailscale 経由のときに出ます）").foregroundStyle(.secondary)
                    } else {
                        Picker("モード", selection: $mode) {
                            ForEach(modes) { Text($0.name).tag($0.id) }
                        }
                        .onChange(of: mode) { _, id in
                            KoeSettings.setMode(id: id, name: modes.first { $0.id == id }?.name ?? id)
                        }
                    }
                }

                Section {
                    TextField("https://…ts.net/transcribe?k=…&mode=auto", text: $pasted, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("クリップボードから貼る") { pasted = UIPasteboard.general.string ?? "" }
                    Button("保存") {
                        if KoeSettings.save(pasted: pasted) {
                            configured = true
                            pasted = ""
                            note = "保存しました"
                            Task { await loadModes() }
                        } else {
                            note = "URL を読めませんでした（k= の入った URL を貼ってください）"
                        }
                    }
                    if !note.isEmpty { Text(note).foregroundStyle(.secondary) }
                } header: {
                    Text(configured ? "送り先（設定済み: \(KoeSettings.server ?? "")）" : "送り先（最初に設定）")
                } footer: {
                    Text("koe-desk のショートカット用 URL（https://…ts.net/transcribe?k=… の形。Tailscale の https の URL）を貼ってください。LAN の http:// の URL は iPhone が接続を拒否します。鍵が入っているので人に見せないでください。")
                }

                Section("使い方") {
                    Text("背面タップ: 設定 → アクセシビリティ → タッチ → 背面タップ →「koe で録音 / 停止」。1 回目で録音、2 回目で停止して送信。")
                    Text("停止は Dynamic Island を長押し、またはロック画面の「停止」でもできます。")
                    Text("キーボード: タブバーのマイクを押すと録音、もう一度押すと停止して、結果が入力欄に自動で入ります。待機していないときだけ koe-kb が開くので、左上の「◀」で戻ってから話してください。")
                    Text(KoeKeys.groupAvailable ? "キーボードとの連携: App Group あり"
                                                : "キーボードとの連携: App Group なし（無料署名）。結果はクリップボード経由で入力欄に入ります")
                        .foregroundStyle(.secondary)
                    Text("キーボードはクリップボードを読むので、設定 → 一般 → キーボード → koe-kb で「フルアクセスを許可」をオンにしてください。")
                }

                Section {
                    Button("強制リセット（録音と表示をまとめて片付ける）", role: .destructive) { rec.forceReset() }
                    Button("動作ログをコピー") { UIPasteboard.general.string = rec.logs.joined(separator: "\n") }
                    ForEach(Array(rec.logs.prefix(20).enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("動作ログ（うまく動かないとき、この画面のスクショを送ってください）")
                }
            }
            .navigationTitle("koe")
            .task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                await loadModes()
            }
        }
    }

    private func loadModes() async {
        modes = await KoeSettings.fetchModes()
        if !modes.contains(where: { $0.id == mode }), let first = modes.first { mode = first.id }
    }
}
