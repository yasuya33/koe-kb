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
                Task { await KoeRecorder.shared.toggleFromKeyboard() }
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
