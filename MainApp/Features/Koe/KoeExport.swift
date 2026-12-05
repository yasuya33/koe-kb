//
//  KoeExport.swift
//  koe: 文字起こしを、設定で選んだフォルダ（OneDrive・iCloud Drive・Dropbox など「ファイル」アプリの場所）にも 1 件 1 ファイルで書き出す。
//  PC と共有しているフォルダを選べば、仕事の議事録などを PC でそのまま開ける。本体の履歴（KoeHistory）はこれと関係なく残る
//

import Foundation

@MainActor
enum KoeExport {
    // 本体だけで使う設定なので App Group ではなく本体の UserDefaults に置く
    private static let folderKey = "koe.exportFolder"    // 選んだフォルダへの許可（security-scoped bookmark）
    private static let formatKey = "koe.exportFormat"    // md / txt
    private static let nameKey = "koe.exportFolderName"  // フォルダの名前（設定画面に出す。毎回 bookmark を解く代わり）
    private static let pendingKey = "koe.exportPending"  // まだ書き出せていない履歴の ID（アプリを開いたときに送り直す）
    private static let defaults = UserDefaults.standard

    private static var flushing = false
    private static var again = false

    static var format: String {
        get { defaults.string(forKey: formatKey) ?? "md" }
        set { defaults.set(newValue, forKey: formatKey) }
    }

    /// 選んだフォルダの名前（選んでいなければ nil）
    static var folderName: String? {
        defaults.data(forKey: folderKey) == nil ? nil : (defaults.string(forKey: nameKey) ?? "選んだフォルダ")
    }

    static var pendingCount: Int { (defaults.stringArray(forKey: pendingKey) ?? []).count }

    /// 「ファイル」アプリのフォルダ選択（fileImporter）で選ばれたフォルダを覚える
    static func setFolder(_ url: URL) throws {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        defaults.set(try url.bookmarkData(), forKey: folderKey)
        defaults.set(url.lastPathComponent, forKey: nameKey)
        defaults.removeObject(forKey: pendingKey)  // 前のフォルダ向けの送り残しは新しいフォルダに混ぜない
    }

    static func clearFolder() {
        defaults.removeObject(forKey: folderKey)
        defaults.removeObject(forKey: nameKey)
        defaults.removeObject(forKey: pendingKey)
    }

    /// 履歴に入った・書き換わったものを書き出す（フォルダを選んでいなければ何もしない）
    static func save(_ id: UUID) {
        guard defaults.data(forKey: folderKey) != nil else { return }
        var p = defaults.stringArray(forKey: pendingKey) ?? []
        if !p.contains(id.uuidString) { p.append(id.uuidString) }
        defaults.set(p, forKey: pendingKey)
        flush()
    }

    /// 送り残しを順に書き出す。失敗したら残して止める（OneDrive などの同期が動いていないとき。次に開いたときにまた試す）
    static func flush() {
        if flushing { again = true; return }
        guard let bookmark = defaults.data(forKey: folderKey) else { return }
        flushing = true
        Task {
            defer {
                flushing = false
                if again { again = false; flush() }
            }
            var current = bookmark
            while let idText = (defaults.stringArray(forKey: pendingKey) ?? []).first {
                // 書く前に外す: 書いている間に形を変えられたら save がもう一度積むので、次の周で新しい中身を書き直す
                defaults.set((defaults.stringArray(forKey: pendingKey) ?? []).filter { $0 != idText }, forKey: pendingKey)
                guard let entry = UUID(uuidString: idText).flatMap({ id in KoeHistory.shared.items.first { $0.id == id } }),
                      !entry.text.isEmpty else { continue }  // 消された・中身が無い
                let name = entry.file ?? fileName(entry)
                let data = Data(content(entry, markdown: name.hasSuffix(".md")).utf8)
                let first = entry.file == nil
                let folder = current
                let result = await Task.detached { Result { try write(data, name: name, unique: first, bookmark: folder) } }.value
                guard defaults.data(forKey: folderKey) == current else { return }  // 書いている間にフォルダを替えた・やめた
                switch result {
                case .success(let (written, fresh)):
                    if let fresh { current = fresh; defaults.set(fresh, forKey: folderKey) }
                    if first { KoeHistory.shared.setFile(entry.id, name: written) }
                case .failure(let error):
                    var p = defaults.stringArray(forKey: pendingKey) ?? []
                    if !p.contains(idText) { p.insert(idText, at: 0) }
                    defaults.set(p, forKey: pendingKey)
                    KoeRecorder.shared.log("フォルダに保存できませんでした（あとで送り直します）: \(error.localizedDescription)")
                    return
                }
            }
        }
    }

    /// 「2026-12-05_143012_議事録.md」。名前は最初に書き出したときに決めて履歴に覚える（形を変えても同じファイルを上書きする）
    static func fileName(_ e: KoeEntry) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let mode = String(String(e.mode.unicodeScalars.filter { !bad.contains($0) }).prefix(40))
        return "\(f.string(from: e.date))_\(mode).\(format)"
    }

    static func content(_ e: KoeEntry, markdown md: Bool) -> String {
        var title = "\(e.mode)（\(e.date.formatted(date: .numeric, time: .shortened))"
        if e.seconds >= 1 {
            title += "・" + Duration.seconds(e.seconds.rounded()).formatted(
                .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
        }
        title += "）"
        var s = md ? "# \(title)\n\n\(e.text)\n" : "\(title)\n\n\(e.text)\n"
        if let raw = e.raw, !raw.isEmpty, raw != e.text {
            s += md ? "\n---\n\n## 原文\n\n\(raw)\n" : "\n―― 原文 ――\n\n\(raw)\n"
        }
        return s
    }

    /// 書き出す。ほかのアプリ（OneDrive など）の場所でも壊れないよう NSFileCoordinator を通す。
    /// unique（初めて書く）なら、同じ名前のファイルがあれば「_2」などを付けて別のファイルにする（共有フォルダのほかのファイルを上書きしない）。
    /// 書いた名前と、許可が古くなっていたら新しい許可を返す
    nonisolated private static func write(_ data: Data, name: String, unique: Bool, bookmark: Data) throws -> (String, Data?) {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
        guard folder.startAccessingSecurityScopedResource() else { throw CocoaError(.fileWriteNoPermission) }
        defer { folder.stopAccessingSecurityScopedResource() }
        var written = name
        if unique {
            let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
            var n = 2
            while FileManager.default.fileExists(atPath: folder.appending(path: written).path(percentEncoded: false)) {
                written = "\(base)_\(n).\(ext)"
                n += 1
            }
        }
        var coordinatorError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder.appending(path: written), options: .forReplacing, error: &coordinatorError) { url in
            do { try data.write(to: url) } catch { writeError = error }
        }
        if let e = coordinatorError ?? writeError { throw e }
        return (written, stale ? try? folder.bookmarkData() : nil)  // 書けたなら、許可の作り直しに失敗しても書けたことにする
    }
}
