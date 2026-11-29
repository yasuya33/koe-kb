import SwiftUI

struct AppTabView: View {
    @EnvironmentObject private var router: AppRouter
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $router.selectedTab) {
            KoeHomeView()
                .tabItem {
                    AppTabItem(title: "声", systemImage: "mic.fill")
                }
                .tag(AppRouter.Tab.koe)
            TipsHomeView()
                .tabItem {
                    AppTabItem(title: "使い方", systemImage: "lightbulb.fill")
                }
                .tag(AppRouter.Tab.tips)
            ThemeHomeView()
                .tabItem {
                    AppTabItem(title: "着せ替え", systemImage: "photo")
                }
                .tag(AppRouter.Tab.theme)
            CustomizationHomeView()
                .tabItem {
                    AppTabItem(title: "拡張", systemImage: "gearshape.2.fill")
                }
                .tag(AppRouter.Tab.customization)
            SettingsHomeView()
                .tabItem {
                    AppTabItem(title: "設定", systemImage: "wrench.fill")
                }
                .tag(AppRouter.Tab.settings)
        }
        .onAppear {
            KoeSettings.applyAppearance()
            KoeHostReturn.shared.start()  // キーボードから開かれたときに、元のアプリへ戻れるように
            KoeLocalServer.shared.start()  // キーボードが結果・履歴・モードを取りに来る窓口
        }
        // 「キーボードから直接録音」がオンなら、アプリを開いたときに待機を始め直す（iOS に止められていた場合など）
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                Task { await KoeRecorder.shared.resumeStandbyIfWanted() }
            }
        }
    }
}

private struct AppTabItem: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        VStack {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(.systemGray2)
            Text(title)
        }
    }
}
