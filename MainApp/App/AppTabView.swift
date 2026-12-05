import SwiftUI

/// KoeStyle: 本体アプリは「声」の画面だけ（azooKey の使い方・着せ替え・拡張・設定のタブは出さない。入力方法の切り替えは声の設定シートにある）
struct AppTabView: View {
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        KoeHomeView()
            .onAppear {
                KoeSettings.applyAppearance()
                #if !KOE_STORE
                KoeHostReturn.shared.start()  // キーボードから開かれたときに、元のアプリへ戻れるように（非公開 API。ストア版には無い）
                #endif
                KoeLocalServer.shared.start()  // キーボードが結果・履歴・モードを取りに来る窓口（ストア版は App Group に置く）
            }
            // アプリを開いたときにキーボード用の待機を始め直す（iOS に止められていた場合など）
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .background {
                    Task { await KoeLocalLLM.shared.unload() }
                }
                if phase == .active {
                    Task {
                        await KoeRecorder.shared.resumeStandbyIfWanted()
                        await KoeRecorder.shared.prepareDeviceSpeech()  // この iPhone で文字起こしするときだけ: 日本語のモデルを用意する
                    }
                }
            }
    }
}
