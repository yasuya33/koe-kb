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
        guard let b = defaults.data(forKey: folderKey) else { return nil }
        var stale = false
        return (try? URL(resolvingBookmarkData: b, bookmarkDataIsStale: &stale))?.lastPathComponent ?? "（見つかりません）"
    }

    static var pendingCount: Int { (defaults.stringArray(forKey: pendingKey) ?? []).count }

    /// 「ファイル」アプリのフォルダ選択（fileImporter）で選ばれたフォルダを覚える
    static func setFolder(_ url: URL) throws {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        defaults.set(try url.bookmarkData(), forKey: folderKey)
        defaults.removeObject(forKey: pendingKey)  // 前のフォルダ向けの送り残しは新しいフォルダに混ぜない
    }

    static func clearFolder() {
        defaults.removeObject(forKey: folderKey)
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
            while let idText = (defaults.stringArray(forKey: pendingKey) ?? []).first {
                let entry = UUID(uuidString: idText).flatMap { id in KoeHistory.shared.items.first { $0.id == id } }
                if let entry, !entry.text.isEmpty {
                    let name = entry.file ?? fileName(entry)
                    let data = Data(content(entry).utf8)
                    let result = await Task.detached { Result { try write(data, name: name, bookmark: bookmark) } }.value
                    switch result {
                    case .success(let fresh):
                        if let fresh, defaults.data(forKey: folderKey) == bookmark { defaults.set(fresh, forKey: folderKey) }
                        if entry.file == nil { KoeHistory.shared.setFile(entry.id, name: name) }
                    case .failure(let error):
                        KoeRecorder.shared.log("フォルダに保存できませんでした（あとで送り直します）: \(error.localizedDescription)")
                        return
                    }
                }
                // 書き出せた・消された・中身が無いもの: 送り残しから外す（途中でフォルダを替えていたら触らない）
                guard defaults.data(forKey: folderKey) == bookmark else { return }
                defaults.set((defaults.stringArray(forKey: pendingKey) ?? []).filter { $0 != idText }, forKey: pendingKey)
            }
        }
    }

    /// 「2026-12-05_143012_議事録.md」。名前は最初に書き出したときに決めて履歴に覚える（形を変えても同じファイルを上書きする）
    static func fileName(_ e: KoeEntry) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        let mode = String(e.mode.unicodeScalars.filter { !"/\\:*?\"<>|\n".unicodeScalars.contains($0) })
        return "\(f.string(from: e.date))_\(mode).\(format)"
    }

    static func content(_ e: KoeEntry) -> String {
        let md = (e.file ?? fileName(e)).hasSuffix(".md")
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

    /// 書き出す。ほかのアプリ（OneDrive など）の場所でも壊れないよう NSFileCoordinator を通す。許可が古くなっていたら新しいものを返す
    nonisolated private static func write(_ data: Data, name: String, bookmark: Data) throws -> Data? {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
        guard folder.startAccessingSecurityScopedResource() else { throw CocoaError(.fileWriteNoPermission) }
        defer { folder.stopAccessingSecurityScopedResource() }
        var coordinatorError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder.appending(path: name), options: .forReplacing, error: &coordinatorError) { url in
            do { try data.write(to: url) } catch { writeError = error }
        }
        if let e = coordinatorError ?? writeError { throw e }
        return stale ? try folder.bookmarkData() : nil
    }
}
