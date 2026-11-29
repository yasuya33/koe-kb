import Foundation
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
        if url.scheme?.lowercased() == "azookey" {
            let host = url.host?.lowercased()
            let lastPathComponent = url.lastPathComponent.lowercased()
            // koe: キーボードのマイク（azooKey://koe/record）から。待機を始めて録音する（録音中なら止める）。
            // 以後キーボードのマイクは本体を開かずに録音 / 停止を伝える
            if host == "koe", lastPathComponent == "record" {
                selectedTab = .koe
                // キーボードの上の段で選んだモード（mode=）で録る
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let mode = items.first { $0.name == "mode" }?.value
                let token = items.first { $0.name == "t" }?.value
                let openedAt = Date()
                KoeHostReturn.shared.start()
                Task { @MainActor in
                    if let token, !token.isEmpty { KoeSettings.keyboardToken = token }  // キーボード用の窓口の合言葉
                    KoeLocalServer.shared.start()
                    if let mode { KoeRecorder.shared.setModeFromKeyboard(mode) }
                    await KoeRecorder.shared.toggleFromKeyboard()
                    // 録音が始まったら、キーボードを使っていたアプリへ自動で戻る（録音は裏で続く）
                    if KoeRecorder.shared.isRecording { await KoeHostReturn.shared.returnToHost(since: openedAt) }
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
