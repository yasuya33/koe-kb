import Foundation
import KeyboardViews
import SwiftUI

@MainActor
final class AppRouter: ObservableObject {
    enum Tab: Hashable {
        case koe
        case tips
        case theme
        case customization
        case settings
    }

    @Published var selectedTab: Tab = .koe
    @Published var settingsPath: [SettingsRoute] = []
    @Published var importedFileURL: URL?

    func open(_ url: URL) {
        // KoeStyle: スキームは個人版が azooKey、ストア版が koestyle（Info.plist の KoeURLScheme）
        if url.scheme?.lowercased() == KoeKeyboardStore.urlScheme.lowercased() {
            let host = url.host?.lowercased()
            let lastPathComponent = url.lastPathComponent.lowercased()
            // koe: キーボードのマイク（azooKey://koe/record）から。待機を始めて録音する（録音中なら止める）。
            // 以後キーボードのマイクは本体を開かずに録音 / 停止を伝える
            if host == "koe", lastPathComponent == "record" {
                selectedTab = .koe
                // キーボードの上の段で選んだモード（mode=）で録る
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let mode = items.first { $0.name == "mode" }?.value
                #if !KOE_STORE
                let token = items.first { $0.name == "t" }?.value
                let openedAt = Date()
                KoeHostReturn.shared.start()
                #endif
                Task { @MainActor in
                    #if !KOE_STORE
                    if let token, !token.isEmpty { KoeSettings.keyboardToken = token }  // キーボード用の窓口の合言葉
                    #endif
                    KoeLocalServer.shared.start()
                    if let mode { KoeRecorder.shared.setModeFromKeyboard(mode) }
                    await KoeRecorder.shared.toggleFromKeyboard()
                    // 録音が始まったら、キーボードを使っていたアプリへ自動で戻る（録音は裏で続く）。
                    // ストア版は非公開 API を使えないので戻らない（画面の「◀ で戻って話せます」で利用者に戻ってもらう）
                    #if !KOE_STORE
                    if KoeRecorder.shared.isRecording { await KoeHostReturn.shared.returnToHost(since: openedAt) }
                    #endif
                }
                return
            }
            if host == "settings", lastPathComponent == "zenzai" {
                selectedTab = .settings
                settingsPath.append(.zenzai)
            }
            return
        }

        importedFileURL = url
    }
}
