//
//  KoeTemplatesView.swift
//  KoeStyle: 議事録などのテンプレートと追加の指示の設定（クラウドのプラン。個人版はいつでも）
//

import SwiftUI

/// KoeMinutes.Style の rawValue と表示名
private let koeStyles = [("minutes", "議事録"), ("bullets", "箇条書き"), ("summary", "要約"), ("email", "メール")]

struct KoeTemplatesView: View {
    @State private var templates = KoeTemplates.all
    @State private var selected = Dictionary(uniqueKeysWithValues: koeStyles.compactMap { s in KoeTemplates.selectedID(s.0).map { (s.0, $0) } })
    @State private var extras = Dictionary(uniqueKeysWithValues: koeStyles.map { ($0.0, KoeTemplates.extra($0.0)) })

    var body: some View {
        Form {
            ForEach(koeStyles, id: \.0) { id, name in
                Section {
                    Picker("テンプレート", selection: Binding(
                        get: { selected[id] },
                        set: { v in selected[id] = v; KoeTemplates.select(v, style: id) })) {
                        Text("標準").tag(UUID?.none)
                        ForEach(templates.filter { $0.style == id }) { t in
                            Text(t.name).tag(Optional(t.id))
                        }
                    }
                    TextField("追加の指示（例: 丁寧な言い方で。専門用語はそのまま）", text: Binding(
                        get: { extras[id] ?? "" },
                        set: { v in
                            extras[id] = String(v.prefix(KoeTemplates.maxExtra))
                            KoeTemplates.setExtra(v, style: id)
                        }), axis: .vertical)
                        .lineLimit(1...5)
                } header: {
                    Text(name)
                }
                .listRowBackground(KoeTheme.surface)
            }
            Section {
                ForEach($templates) { $t in
                    NavigationLink {
                        KoeTemplateEditor(template: $t)
                    } label: {
                        LabeledContent(t.name, value: koeStyles.first { $0.0 == t.style }?.1 ?? "")
                    }
                }
                .onDelete { templates.remove(atOffsets: $0) }
                Button("テンプレートを追加") {
                    templates.append(KoeTemplate(style: "minutes", name: "新しいテンプレート", body: "■ 要点\n■ 決まったこと\n■ やること"))
                }
                .tint(KoeTheme.idle)
            } header: {
                Text("テンプレート")
            } footer: {
                Text("テンプレートは、出力の見出しと順番を決めるものです。端末内の AI で長い話にするとき、追加の指示は主に概要と拾う内容に効きます。左にすべらせると削除できます。端末内の AI は小さいので、指示や形を守らないことがあります。クラウドで整形するときは、指示とテンプレートも OpenAI に送ります。")
            }
            .listRowBackground(KoeTheme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(KoeTheme.background.ignoresSafeArea())
        .navigationTitle("テンプレートと指示")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: templates) { _, v in
            KoeTemplates.all = v
            // 削除・種類の変更で外れた選択は「標準」に戻す
            for (style, id) in selected where !v.contains(where: { $0.id == id && $0.style == style }) {
                selected[style] = nil
                KoeTemplates.select(nil, style: style)
            }
        }
    }
}

private struct KoeTemplateEditor: View {
    @Binding var template: KoeTemplate

    var body: some View {
        Form {
            Section("名前と種類") {
                TextField("名前", text: $template.name)
                Picker("種類", selection: $template.style) {
                    ForEach(koeStyles, id: \.0) { id, name in Text(name).tag(id) }
                }
            }
            .listRowBackground(KoeTheme.surface)
            Section {
                TextEditor(text: Binding(
                    get: { template.body },
                    set: { template.body = String($0.prefix(KoeTemplates.maxBody)) }))
                    .frame(minHeight: 220)
            } header: {
                Text("出力の形")
            } footer: {
                Text("見出しを 1 行ずつ書きます（\(template.body.count)/\(KoeTemplates.maxBody) 字）")
            }
            .listRowBackground(KoeTheme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(KoeTheme.background.ignoresSafeArea())
        .navigationTitle("テンプレート")
        .navigationBarTitleDisplayMode(.inline)
    }
}
