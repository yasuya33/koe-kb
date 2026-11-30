import SwiftUI

@MainActor
struct AppRootView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var keyboardConfiguration: KeyboardConfigurationState

    var body: some View {
        ZStack {
            // KoeStyle: azooKey の初回チュートリアル・カスタマイズの案内・データ更新のお知らせは出さない
            // （キーボードの追加は「声」の設定シートの「使い方」で案内する）
            AppTabView()
                .task {
                    await AppLaunchTasks.performMaintenance()
                }
                .onOpenURL(perform: router.open)
            if router.importedFileURL != nil {
                URLImportCustardView(
                    manager: $keyboardConfiguration.custardManager,
                    url: $router.importedFileURL
                )
            }
        }
    }
}
