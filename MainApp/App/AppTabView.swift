import SwiftUI

enum Diag { static func int(_ k: String) -> Int { UserDefaults.standard.integer(forKey: k) } }

/// KoeStyle: 本体アプリは「声」の画面だけ（azooKey の使い方・着せ替え・拡張・設定のタブは出さない。入力方法の切り替えは声の設定シートにある）
struct AppTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var page = Diag.int("diagPage")  // 0: 最新の文字起こし、1: 履歴（左右にめくる）
    @ObservedObject private var rec = KoeRecorder.shared

    var body: some View {
        TabView(selection: $page) {
            KoeHomeView(openHistory: { withAnimation { page = 1 } })
                .tag(0)
            KoeHistorySheet(onBack: { withAnimation { page = 0 } })
                .tag(1)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        // ページの入れ物は中身をセーフエリアで切るので、入れ物ごと画面の端まで広げる（広げないと、背景が時計の下で切れて上下に白い帯が出る）。
        // 中の画面にはセーフエリアが届くので、ボタンや広告の位置は変わらない。キーボードはよけたままにする（.container だけ）
        .ignoresSafeArea(.container)
        // 録音が始まったら最新のページへ（録音ボタンと「◀ で戻れます」の案内を見せる）
        .onChange(of: rec.isRecording) { _, recording in
            if recording { withAnimation { page = 0 } }
        }
            .task {
                guard Diag.int("diagSwipe") == 1 else { return }
                while true { try? await Task.sleep(for: .seconds(2)); withAnimation { page = 1 - page } }
            }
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
                        KoeExport.flush()  // フォルダに保存できていなかった分を送り直す
                        #if KOE_STORE
                        await KoeSubscription.shared.refresh()  // 期限切れ・別の端末での購入を反映する（updates が来ないことがある）
                        #endif
                        await KoeRecorder.shared.resumeStandbyIfWanted()
                        await KoeRecorder.shared.prepareDeviceSpeech()  // この iPhone で文字起こしするときだけ: 日本語のモデルを用意する
                    }
                }
            }
    }
}
