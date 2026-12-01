//
//  KoeHostReturn.swift
//  KoeStyle: キーボードのマイクで KoeStyle が開いたとき、録音を始めたら元のアプリ（キーボードを使っていたアプリ）へ自動で戻る。
//  iOS に公式の方法が無いので、UIKit の非公開オブジェクト _UIRemoteKeyboards の currentState.sourceBundleIdentifier から
//  元のアプリを知り、そのアプリの URL スキームで開き直す（OpenWhispr と同じ方法。2026-09 時点で iOS 26 で動作報告あり）。
//  shortcut: 非公開 API なので iOS の更新で読めなくなりうる。読めない・URL スキームが分からないアプリでは戻らず、今までどおり「◀」で戻ってもらう
//  ストア版（KOE_STORE）ではファイルごと外す: 実行時に呼ばないだけでは、非公開のクラス名の文字列がバイナリに残り、審査の検査で見つかりうる
//

#if !KOE_STORE
import Foundation
import UIKit

@MainActor
final class KoeHostReturn: NSObject {
    static let shared = KoeHostReturn()

    private var target: NSObject?
    private var lastHost: (id: String, at: Date)?

    /// 元のアプリの手がかりを受け取り始める（アプリの起動時。キーボードから開かれて 1 秒ほどで届く）
    func start() {
        guard target == nil, let cls = NSClassFromString("_UIRemoteKeyboards") else { return }
        let sharedSel = NSSelectorFromString("sharedRemoteKeyboards")
        let obj = cls as AnyObject
        guard obj.responds(to: sharedSel),
              let remote = obj.perform(sharedSel)?.takeUnretainedValue() as? NSObject,
              remote.responds(to: NSSelectorFromString("currentState")) else { return }
        target = remote
        remote.addObserver(self, forKeyPath: "currentState", options: [.new, .initial], context: nil)
    }

    nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                                           change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard let state = change?[.newKey] as? NSObject,
              state.responds(to: NSSelectorFromString("sourceBundleIdentifier")),
              let id = state.value(forKey: "sourceBundleIdentifier") as? String,
              !id.isEmpty, !id.hasPrefix("com.yasuya.koekb") else { return }
        Task { @MainActor in KoeHostReturn.shared.lastHost = (id, Date()) }
    }

    /// 元のアプリへ戻る。戻れたら true
    @discardableResult
    func returnToHost(since: Date) async -> Bool {
        // 手がかりは URL を受けてから 1 秒ほどで届く。それより前のものは別の操作のものなので使わない（最大 2 秒待つ）
        let from = since.addingTimeInterval(-1)
        for _ in 0..<20 {
            if let h = lastHost, h.at >= from { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let h = lastHost, h.at >= from else {
            KoeRecorder.shared.log("元のアプリが分からないので戻らない")
            return false
        }
        lastHost = nil
        guard let scheme = Self.schemes[h.id], let url = URL(string: scheme) else {
            KoeRecorder.shared.log("元のアプリ（\(h.id)）の開き方が分からないので戻らない")
            return false
        }
        // 起動した直後は開けないことがあるので、一度だけやり直す
        for attempt in 0..<2 {
            if await UIApplication.shared.open(url) {
                KoeRecorder.shared.log("元のアプリ（\(h.id)）に戻った")
                return true
            }
            if attempt == 0 { try? await Task.sleep(for: .milliseconds(600)) }
        }
        KoeRecorder.shared.log("元のアプリ（\(h.id)）を開けなかった")
        return false
    }

    /// よく使うアプリの URL スキーム（ここに無いアプリでは戻らない）
    private static let schemes: [String: String] = [
        "jp.naver.line": "line://",
        "com.apple.MobileSMS": "sms://",
        "com.apple.mobilemail": "message://",
        "com.apple.mobilenotes": "mobilenotes://",
        "com.apple.reminders": "x-apple-reminderkit://",
        "com.apple.mobilesafari": "x-web-search://",
        "com.google.chrome.ios": "googlechrome://",
        "com.google.Gmail": "googlegmail://",
        "com.google.GoogleMobile": "google://",
        "com.tinyspeck.chatlyio": "slack://",
        "com.hammerandchisel.discord": "discord://",
        "com.microsoft.skype.teams": "msteams://",
        "com.microsoft.Office.Outlook": "ms-outlook://",
        "net.whatsapp.WhatsApp": "whatsapp://",
        "com.facebook.Messenger": "fb-messenger://",
        "com.burbn.instagram": "instagram://",
        "com.atebits.Tweetie2": "twitter://",
        "notion.id": "notion://",
        "com.openai.chat": "chatgpt://",
        "com.anthropic.claude": "claude://",
        "md.obsidian": "obsidian://",
        "com.agiletortoise.Drafts5": "drafts://",
    ]
}
#endif
