//
//  KoeHistorySheet.swift
//  koe: 履歴。日ごとに新しい順で並べ、検索できる。
//  長押しでコピー・共有・削除、左へスワイプで削除、タップで全文（コピー・共有・あとから議事録などに形を変える）。
//  右へのスワイプは、最新の文字起こしのページへ戻るのに使う（AppTabView）
//

import SwiftUI
import UIKit

struct KoeHistorySheet: View {
    /// 最新の文字起こしのページへ戻る（ホームと左右にめくるページの片方として出す）
    var onBack: () -> Void = {}
    @ObservedObject private var history = KoeHistory.shared
    @State private var query = ""
    @State private var toast: String?

    private var filtered: [KoeEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return history.items }
        return history.items.filter { $0.text.localizedCaseInsensitiveContains(q) || $0.mode.localizedCaseInsensitiveContains(q) }
    }

    private struct Day: Identifiable {
        let day: Date
        var items: [KoeEntry]
        var id: Date { day }
    }

    /// 日ごとのまとまり（新しい日が上）
    private var days: [Day] {
        var out: [Day] = []
        for e in filtered {
            let d = Calendar.current.startOfDay(for: e.date)
            if out.last?.day == d {
                out[out.count - 1].items.append(e)
            } else {
                out.append(Day(day: d, items: [e]))
            }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(days) { group in
                    Section(Self.dayTitle(group.day)) {
                        ForEach(group.items) { e in
                            NavigationLink(value: e.id) {
                                KoeHistoryRow(entry: e)
                            }
                            .listRowBackground(KoeTheme.surface)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {  // 会議の議事録を指の勢いで消さない
                                Button(role: .destructive) {
                                    history.delete(e.id)
                                } label: {
                                    Label("削除", systemImage: "trash")
                                }
                            }
                            .contextMenu {
                                if !e.text.isEmpty {
                                    Button {
                                        copy(e.text)
                                    } label: {
                                        Label("コピー", systemImage: "doc.on.doc")
                                    }
                                    ShareLink(item: e.text, subject: Text(e.shareTitle)) {
                                        Label("共有", systemImage: "square.and.arrow.up")
                                    }
                                }
                                Button(role: .destructive) {
                                    history.delete(e.id)
                                } label: {
                                    Label("削除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(KoeTheme.background.ignoresSafeArea())
            .overlay {
                if history.items.isEmpty {
                    ContentUnavailableView("まだ履歴がありません", systemImage: "clock.arrow.circlepath",
                                           description: Text("文字起こしした内容がここにたまります"))
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "履歴を検索")
            .navigationTitle("履歴")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                KoeEntryDetail(id: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        onBack()
                    } label: {
                        Label("最新", systemImage: "chevron.left")
                    }
                    .tint(KoeTheme.idle)
                }
            }
        }
        .overlay(alignment: .bottom) { KoeToast(text: toast) }
        .animation(.spring(duration: 0.3), value: toast)
        .sensoryFeedback(.success, trigger: toast) { _, new in new != nil }
        .presentationBackground(KoeTheme.background)
        .presentationDragIndicator(.visible)
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        toast = "コピーしました"
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            toast = nil
        }
    }

    static func dayTitle(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "今日" }
        if Calendar.current.isDateInYesterday(d) { return "昨日" }
        return d.formatted(.dateTime.month().day().weekday(.abbreviated))
    }
}

private struct KoeHistoryRow: View {
    let entry: KoeEntry
    @ObservedObject private var jobs = KoeJobs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(entry.audio != nil ? "文字にできませんでした（タップしてやり直す）" : entry.text)
                .font(.body)
                .foregroundStyle(entry.audio != nil ? KoeTheme.recording : KoeTheme.textPrimary)
                .lineLimit(2)
            if let working = jobs.working[entry.id] {
                // 形を変えている途中（全文の画面を離れても続いている）
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini).tint(KoeTheme.processing)
                    Text(working)
                        .font(.caption)
                        .foregroundStyle(KoeTheme.processing)
                        .lineLimit(1)
                }
            } else {
                Text(entry.meta)
                    .font(.caption)
                    .foregroundStyle(KoeTheme.textTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}

/// 全文。下のバー（親指の届く位置）にコピー・共有・形を変える
private struct KoeEntryDetail: View {
    let id: UUID
    @ObservedObject private var history = KoeHistory.shared
    @ObservedObject private var jobs = KoeJobs.shared
    @State private var modes: [KoeSettings.Mode] = []
    @State private var copied = false

    private var entry: KoeEntry? { history.items.first { $0.id == id } }
    /// 形を変えている・やり直している最中の案内（KoeJobs が持つので、画面を離れて戻っても見える）
    private var working: String? { jobs.working[id] }
    private var failure: String? { jobs.failures[id] }

    var body: some View {
        Group {
            if let e = entry {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Label(e.mode, systemImage: "sparkles")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(KoeTheme.idle)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(KoeTheme.idle.opacity(0.12), in: Capsule())
                            Text(e.meta)
                                .font(.caption)
                                .foregroundStyle(KoeTheme.textTertiary)
                                .lineLimit(1)
                        }
                        if let working {
                            HStack(spacing: 10) {
                                ProgressView().tint(KoeTheme.processing)
                                Text(working)
                                    .font(.footnote)
                                    .foregroundStyle(KoeTheme.textSecondary)
                            }
                        }
                        if let failure {
                            Text(failure)
                                .font(.footnote)
                                .foregroundStyle(KoeTheme.recording)
                        }
                        if e.audio != nil {
                            Label("文字にできませんでした。\(KoeSettings.usesDevice ? "" : "PC の koe-desk と Tailscale がオンになったら")やり直してください。音声ファイルのまま共有（AirDrop など）もできます。",
                                  systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                                .font(.footnote)
                                .foregroundStyle(KoeTheme.textSecondary)
                        }
                        Text(e.text)
                            .font(.body)
                            .lineSpacing(5)
                            .foregroundStyle(KoeTheme.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(20)
                }
                .safeAreaInset(edge: .bottom) {
                    if let name = e.audio {
                        unsentBar(e, audio: KoeHistory.audioURL(name))
                    } else {
                        actionBar(e)
                    }
                }
                .navigationTitle(e.date.formatted(.dateTime.month().day().hour().minute()))
            } else {
                ContentUnavailableView("削除されました", systemImage: "trash")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .background(KoeTheme.background.ignoresSafeArea())
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
        .task { modes = await KoeSettings.pcModes().filter { $0.id != "auto" } }
    }

    private func actionBar(_ e: KoeEntry) -> some View {
        HStack(spacing: 10) {
            Button {
                UIPasteboard.general.string = e.text
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            } label: {
                Label(copied ? "コピー済み" : "コピー", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderedProminent)
            .tint(copied ? KoeTheme.success : KoeTheme.idle)
            .foregroundStyle(KoeTheme.onAccent)
            ShareLink(item: e.text, subject: Text(e.shareTitle)) {
                Label("共有", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(KoeTheme.textPrimary)
            // この iPhone で: 形を変える（原文から、箇条書き・要約・議事録・メールに）。整える前の文に戻すのは、場所に関係なく
            if (KoeSettings.usesDevice && !e.text.isEmpty) || (e.raw != nil && e.raw != e.text) {
                Menu {
                    if KoeSettings.usesDevice {
                        ForEach(KoeSettings.deviceModes.filter { $0.id != "auto" && $0.id != "raw" && $0.name != e.mode }) { m in
                            Button(m.name) { restyle(e, m) }
                        }
                    }
                    if let raw = e.raw, raw != e.text {
                        Button("原文に戻す") { history.update(e.id, text: raw, mode: "原文") }
                    }
                } label: {
                    Label("形を変える", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(KoeTheme.processing)
                .disabled(working != nil)
            }
            // koe-desk に原文があるときだけ（Tailscale 経由でつながっているとモード一覧が取れる）
            if e.serverID != nil, !modes.isEmpty {
                Menu {
                    ForEach(modes) { m in
                        Button(m.name) { reformat(e, m) }
                    }
                } label: {
                    Label("形を変える", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(KoeTheme.processing)
                .disabled(working != nil)
            }
        }
        .font(.subheadline.weight(.semibold))
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    /// 送れなかった録音: 送り直すか、音声のまま共有する
    private func unsentBar(_ e: KoeEntry, audio: URL) -> some View {
        HStack(spacing: 10) {
            Button {
                KoeJobs.shared.start(e.id, message: "文字起こしをやり直しています…（長い録音は数分かかります。ほかの画面に移っても続きます）",
                                     done: "文字起こしができました") {
                    do {
                        try await KoeRecorder.shared.resend(e)
                        return nil
                    } catch {
                        return "まだ文字起こしできませんでした: \(error.localizedDescription)"
                    }
                }
            } label: {
                Label("やり直す", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(KoeTheme.idle)
            .foregroundStyle(KoeTheme.onAccent)
            .disabled(working != nil)
            ShareLink(item: audio) {
                Label("音声を共有", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(KoeTheme.textPrimary)
        }
        .font(.subheadline.weight(.semibold))
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    /// この iPhone の AI で別の形にする（整える前の文があればそちらから。元の文は「原文に戻す」で戻せる）
    private func restyle(_ e: KoeEntry, _ m: KoeSettings.Mode) {
        guard #available(iOS 26, *), let style = KoeMinutes.Style(rawValue: m.id) else { return }
        let source = e.raw ?? e.text
        let id = e.id
        // KoeJobs で動かすので、ほかの画面に移っても止まらない（KoeStyle を閉じると、少しして止まることがある）
        KoeJobs.shared.start(id, message: "「\(style.name)」にしています…（長い話は数分かかります。ほかの画面に移っても続きます）",
                             done: "「\(style.name)」ができました") {
            guard let text = await KoeMinutes.make(from: source, style: style) else {
                return "「\(style.name)」にできませんでした。Apple Intelligence がオンか確かめて、KoeStyle を開いたままもう一度試してください"
            }
            KoeHistory.shared.update(id, text: text, mode: style.name, raw: source)
            return nil
        }
    }

    private func reformat(_ e: KoeEntry, _ m: KoeSettings.Mode) {
        guard let sid = e.serverID else { return }
        let id = e.id
        KoeJobs.shared.start(id, message: "PC で「\(m.name)」に整えています…（長い会議は数分かかります。ほかの画面に移っても続きます）",
                             done: "「\(m.name)」ができました") {
            do {
                let r = try await KoeSettings.reformat(id: sid, mode: m.id)
                KoeHistory.shared.update(id, text: r.text, mode: r.mode)
                return nil
            } catch {
                return "形を変えられませんでした。PC の koe-desk と Tailscale がオンか確認してください"
            }
        }
    }
}

/// 下に少しだけ出る「コピーしました」
struct KoeToast: View {
    let text: String?

    var body: some View {
        if let text {
            Label(text, systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KoeTheme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(KoeTheme.stroke, lineWidth: 0.5))
                .padding(.bottom, 28)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
