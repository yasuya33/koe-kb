//
//  KoeTemplatesView.swift
//  KoeStyle: 議事録などのテンプレートと追加の指示の設定（クラウドのプラン。個人版はいつでも）
//  1 枚目: 議事録・箇条書き・要約・メールの一覧と、追加の指示を「形ごと / 全部に共通」のどちらにするか。
//  2 枚目（形ごと）: 使うテンプレートの選択、その形のテンプレートの追加・編集、その形だけの追加の指示
//

import SwiftUI

/// KoeMinutes.Style の rawValue と表示名
private let koeStyles = [("minutes", "議事録"), ("bullets", "箇条書き"), ("summary", "要約"), ("email", "メール")]

/// テンプレートの画面どうしで共有する状態（変えたらすぐ保存する）
@MainActor
private final class KoeTemplatesModel: ObservableObject {
    @Published private(set) var templates = KoeTemplates.all
    @Published private(set) var selected = Dictionary(uniqueKeysWithValues: koeStyles.compactMap { s in KoeTemplates.selectedID(s.0).map { (s.0, $0) } })
    @Published private(set) var extras = Dictionary(uniqueKeysWithValues: koeStyles.map { ($0.0, KoeTemplates.ownExtra($0.0)) })
    @Published private(set) var commonExtra = KoeTemplates.commonExtra
    @Published var isCommon = KoeTemplates.extraIsCommon {
        didSet { KoeTemplates.extraIsCommon = isCommon }
    }

    func list(_ style: String) -> [KoeTemplate] { templates.filter { $0.style == style } }

    func selectedName(_ style: String) -> String {
        selected[style].flatMap { id in templates.first { $0.id == id }?.name } ?? KoeTemplates.basicName
    }

    func select(_ id: UUID?, style: String) {
        selected[style] = id
        KoeTemplates.select(id, style: style)
    }

    func setExtra(_ text: String, style: String) {
        extras[style] = String(text.prefix(KoeTemplates.maxExtra))
        KoeTemplates.setExtra(text, style: style)
    }

    func setCommonExtra(_ text: String) {
        commonExtra = String(text.prefix(KoeTemplates.maxExtra))
        KoeTemplates.setCommonExtra(text)
    }

    func template(_ id: UUID) -> KoeTemplate? { templates.first { $0.id == id } }

    func update(_ t: KoeTemplate) {
        guard let i = templates.firstIndex(where: { $0.id == t.id }) else { return }
        templates[i] = t
        save()
    }

    func add(style: String) {
        templates.append(KoeTemplate(style: style, name: "新しいテンプレート", body: KoeTemplates.starterBody(style)))
        save()
    }

    func remove(_ ids: [UUID]) {
        templates.removeAll { ids.contains($0.id) }
        save()
    }

    private func save() {
        KoeTemplates.all = templates
        // 削除・種類の変更で外れた選択は「基本の形」に戻す
        for (style, id) in selected where !templates.contains(where: { $0.id == id && $0.style == style }) {
            select(nil, style: style)
        }
    }
}

/// 追加の指示などを書いている間、キーボードの上に「完了」を出し、下にすべらせても閉じられるようにする
/// （複数行の欄は改行キーで閉じられないので）
private struct KoeDoneTyping: ViewModifier {
    var typing: FocusState<Bool>.Binding

    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    // この画面で書いているときだけ（前の画面の「完了」と重ならないように）
                    if typing.wrappedValue {
                        Spacer()
                        Button("完了") { typing.wrappedValue = false }
                            .fontWeight(.semibold)
                    }
                }
            }
    }
}

struct KoeTemplatesView: View {
    @StateObject private var model = KoeTemplatesModel()
    @FocusState private var typing: Bool

    var body: some View {
        Form {
            Section {
                ForEach(koeStyles, id: \.0) { id, name in
                    NavigationLink {
                        KoeStyleTemplateView(model: model, style: id, name: name)
                    } label: {
                        LabeledContent(name, value: model.selectedName(id))
                    }
                }
            } header: {
                Text("形ごとの設定")
            } footer: {
                Text("それぞれの形で使うテンプレートと、形ごとの追加の指示を決められます。")
            }
            .listRowBackground(KoeTheme.surface)
            Section {
                Picker("追加の指示", selection: $model.isCommon) {
                    Text("形ごとに別々").tag(false)
                    Text("全部に共通").tag(true)
                }
                .pickerStyle(.segmented)
                if model.isCommon {
                    TextField("共通の指示（例: 丁寧な言い方で。専門用語はそのまま）", text: Binding(
                        get: { model.commonExtra },
                        set: { model.setCommonExtra($0) }), axis: .vertical)
                        .lineLimit(1...5)
                        .focused($typing)
                }
            } header: {
                Text("追加の指示")
            } footer: {
                Text(model.isCommon
                     ? "議事録・箇条書き・要約・メールのすべてに、この指示を使います。形ごとに書いた指示は消さずに残すので、「形ごとに別々」に戻すとまた使います。"
                     : "議事録・箇条書き・要約・メールのページで、それぞれ別の指示を書けます。")
            }
            .listRowBackground(KoeTheme.surface)
            Section {
            } footer: {
                Text("テンプレートは、出力の見出しと順番を決めるものです。端末内の AI で長い話にするとき、追加の指示は主に概要と拾う内容に効きます。端末内の AI は小さいので、指示や形を守らないことがあります。クラウドで整形するときは、指示とテンプレートも OpenAI に送ります。")
            }
        }
        .modifier(KoeDoneTyping(typing: $typing))
        .scrollContentBackground(.hidden)
        .background(KoeTheme.background.ignoresSafeArea())
        .navigationTitle("テンプレートと指示")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 1 つの形（議事録など）のテンプレートの選択と追加の指示
private struct KoeStyleTemplateView: View {
    @ObservedObject var model: KoeTemplatesModel
    let style: String
    let name: String
    @FocusState private var typing: Bool

    var body: some View {
        let list = model.list(style)
        let current = model.selected[style]
        Form {
            Section {
                choice(nil, title: KoeTemplates.basicName, current: current)
                ForEach(list) { t in choice(t.id, title: t.name, current: current) }
            } header: {
                Text("使うテンプレート")
            } footer: {
                Text("テンプレートは、出力の見出しと順番を決めるものです。選ばないときは「\(KoeTemplates.basicName)」で書きます。")
            }
            .listRowBackground(KoeTheme.surface)
            Section {
                Text(KoeTemplates.basicShape(style))
                    .font(.footnote)
                    .foregroundStyle(KoeTheme.textSecondary)
            } header: {
                Text("\(KoeTemplates.basicName)の中身")
            }
            .listRowBackground(KoeTheme.surface)
            Section {
                ForEach(list) { t in
                    NavigationLink(t.name) { KoeTemplateEditor(model: model, id: t.id) }
                }
                .onDelete { offsets in model.remove(offsets.map { list[$0].id }) }
                Button("テンプレートを追加") { model.add(style: style) }
                    .tint(KoeTheme.idle)
            } header: {
                Text("\(name)のテンプレート")
            } footer: {
                Text("左にすべらせると削除できます。")
            }
            .listRowBackground(KoeTheme.surface)
            Section {
                if model.isCommon {
                    Text(model.commonExtra.isEmpty ? "（共通の指示はまだありません）" : model.commonExtra)
                        .foregroundStyle(KoeTheme.textSecondary)
                } else {
                    TextField("\(name)への指示（例: 丁寧な言い方で。専門用語はそのまま）", text: Binding(
                        get: { model.extras[style] ?? "" },
                        set: { model.setExtra($0, style: style) }), axis: .vertical)
                        .lineLimit(1...5)
                        .focused($typing)
                }
            } header: {
                Text("追加の指示")
            } footer: {
                Text(model.isCommon
                     ? "いまは全部に共通の指示を使っています。\(name)だけの指示を書くには、前の画面で「形ごとに別々」にします。"
                     : "\(name)にするときだけ使う指示です。")
            }
            .listRowBackground(KoeTheme.surface)
        }
        .modifier(KoeDoneTyping(typing: $typing))
        .scrollContentBackground(.hidden)
        .background(KoeTheme.background.ignoresSafeArea())
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choice(_ id: UUID?, title: String, current: UUID?) -> some View {
        Button {
            model.select(id, style: style)
        } label: {
            HStack {
                Text(title).foregroundStyle(KoeTheme.textPrimary)
                Spacer()
                if current == id {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(KoeTheme.idle)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(current == id ? .isSelected : [])
    }
}

private struct KoeTemplateEditor: View {
    @ObservedObject var model: KoeTemplatesModel
    let id: UUID
    @FocusState private var typing: Bool

    var body: some View {
        Form {
            if let t = model.template(id) {
                Section("名前と種類") {
                    TextField("名前", text: field(\.name))
                        .focused($typing)
                    Picker("種類", selection: field(\.style)) {
                        ForEach(koeStyles, id: \.0) { id, name in Text(name).tag(id) }
                    }
                }
                .listRowBackground(KoeTheme.surface)
                Section {
                    TextEditor(text: field(\.body, limit: KoeTemplates.maxBody))
                        .frame(minHeight: 220)
                        .focused($typing)
                } header: {
                    Text("出力の形")
                } footer: {
                    Text("見出しを 1 行ずつ書きます（\(t.body.count)/\(KoeTemplates.maxBody) 字）")
                }
                .listRowBackground(KoeTheme.surface)
            }
        }
        .modifier(KoeDoneTyping(typing: $typing))
        .scrollContentBackground(.hidden)
        .background(KoeTheme.background.ignoresSafeArea())
        .navigationTitle("テンプレート")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 1 つの欄を書き換えて、すぐ保存する
    private func field(_ key: WritableKeyPath<KoeTemplate, String>, limit: Int? = nil) -> Binding<String> {
        Binding(get: { model.template(id)?[keyPath: key] ?? "" },
                set: { v in
                    guard var n = model.template(id) else { return }
                    n[keyPath: key] = limit.map { String(v.prefix($0)) } ?? v
                    model.update(n)
                })
    }
}
