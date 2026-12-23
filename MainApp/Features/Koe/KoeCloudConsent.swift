//
//  KoeCloudConsent.swift
//  KoeStyle（ストア版）: クラウドの AI（OpenAI・Groq）に送る前の説明と同意。
//  App Store の審査ガイドライン 5.1.1(i)・5.1.2(i): 外部の AI サービスに個人のデータを送る前に、
//  何を送るか・どこへ送るかをアプリの中で示し、許可を取る（プライバシーポリシーに書くだけでは足りない）。
//  同意したときだけ送る。同意しなければ端末内で使う。設定の「プラン」→「クラウドの AI への送信」でいつでも変えられる。
//

#if KOE_STORE
import SwiftUI

/// 同意を求めたきっかけ（同意したあとに何をオンにするか）
enum KoeCloudConsentPurpose: String, Identifiable {
    /// 文字起こしと整形・要約の両方（購入の直後・起動時・文字起こしのスイッチ・設定の同意の行）
    case all
    /// 整形・要約だけ（設定の「整形・要約」でクラウドを選んだとき）
    case ai
    var id: String { rawValue }
}

extension KoeSettings {
    /// 同意したか、同意しなかったかを一度でも答えたか（答えていなければ、プランを持つ人に一度だけ同意の画面を出す）。
    /// 送り先に Groq が載る前に同意して録音を送っている人には、もう一度だけ聞く（答えるまで録音は今までどおり OpenAI だけに送る）
    static var cloudConsentAsked: Bool {
        get { (KoeKeys.defaults.bool(forKey: "koe.cloudConsentAsked") || cloudConsent) && (!cloudOn || recordingAsked) }
        set { KoeKeys.defaults.set(newValue, forKey: "koe.cloudConsentAsked") }
    }

    /// 同意の画面の答えを保存する。同意しなければ何も送らない（文字起こしも整形・要約も端末内）
    @MainActor static func decideCloudConsent(_ agreed: Bool, for purpose: KoeCloudConsentPurpose) {
        cloudConsentAsked = true
        if agreed {
            cloudConsent = true
            switch purpose {
            case .all:
                cloudOn = true
                groqConsent = true  // 録音の送り先。文章だけの同意（.ai）では立てない
                groqDeclined = false
            case .ai: cloudAI = true
            }
            KoeRecorder.shared.log("クラウド: 送信に同意した")
        } else {
            cloudConsent = false
            groqConsent = false
            groqDeclined = false
            cloudOn = false
            KoeRecorder.shared.log("クラウド: 送信に同意しなかった（端末内で使う）")
        }
    }

    /// 録音は OpenAI だけに送る（前からクラウドの AI に同意している人が、Groq を選ばなかったとき）
    @MainActor static func keepOpenAIOnly() {
        cloudConsentAsked = true
        cloudConsent = true
        cloudOn = true
        groqConsent = false
        groqDeclined = true
        KoeRecorder.shared.log("クラウド: 録音は OpenAI だけに送る")
    }

    /// 同意を取り消す。文字起こしも整形・要約も、すぐにこの iPhone の中に戻る
    @MainActor static func revokeCloudConsent() {
        cloudConsentAsked = true
        cloudConsent = false
        groqConsent = false
        groqDeclined = false
        cloudOn = false
        KoeRecorder.shared.log("クラウド: 送信の同意を取り消した")
    }
}

/// クラウドの AI に送る前に出す画面。送るもの・送り先・使い道を示し、「同意して使う」を押したときだけ送る
struct KoeCloudConsentView: View {
    let purpose: KoeCloudConsentPurpose
    /// 同意したら true、同意しなかったら false（画面は自分で閉じる）
    let onDecide: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    /// 前に同意した人に、録音の送り先（Groq）を加えたことを聞くとき
    @State private var renewing = KoeSettings.cloudConsent && !KoeSettings.recordingAsked

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if renewing, purpose == .all {
                        Text("録音の送り先に Groq を加えました。改めて確かめてください。録音は OpenAI だけに送ることも選べます。")
                            .font(.headline)
                            .foregroundStyle(KoeTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("クラウドの AI を使うと、話した内容を KoeStyle の外にある AI サービスに送ります。送る前に、次の内容を確かめてください。同意したときだけ送ります。")
                        .foregroundStyle(KoeTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    block("送るもの", symbol: "arrow.up.doc", lines: [
                        "クラウドで文字起こしするとき: 録音した音声",
                        "クラウドで整形・要約するとき: 文字にした文章と、設定したテンプレート・追加の指示",
                        "名前・メールアドレス・Apple ID・連絡先・位置情報は送りません",
                    ])
                    block("送り先", symbol: "building.2", lines: [
                        "録音: Groq, Inc.（米国）の AI サービス「GroqCloud」か、OpenAI, L.L.C.（米国）の AI サービス「OpenAI API」。文字起こしをします",
                        "文字にした文章: OpenAI, L.L.C.（米国）の「OpenAI API」。整形・要約をします",
                        "途中で KoeStyle の中継（Cloudflare, Inc. の Cloudflare Workers の上で動きます）を通ります。中継は録音も文章も保存しません",
                    ])
                    block("使い道と保存", symbol: "lock.shield", lines: [
                        "文字起こしと整形・要約の結果をこのアプリに返すためだけに使います。広告には使いません",
                        "OpenAI は API で受け取った内容を、既定ではモデルの学習に使いません。不正利用の監視のため、最長 30 日保存することがあります",
                        "Groq は API で受け取った内容を、既定では保存しません。障害の調査や不正利用の確認のため、最長 30 日保存することがあります",
                        "通信は暗号化（HTTPS）します",
                    ])
                    block("同意しないとき・あとで変えるとき", symbol: "iphone", lines: [
                        "同意しなくても、文字起こしと整形・要約はこの iPhone の中でできます（外には送りません）",
                        "設定 →「プランを見る」→「クラウドの AI への送信」で、いつでも同意を取り消せます",
                    ])
                    Link("プライバシーポリシーを読む", destination: KoeSubscription.privacyURL)
                        .tint(KoeTheme.idle)
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button {
                        decide(true)
                    } label: {
                        Text(purpose == .ai ? "同意して文章を送る" : "同意して録音と文章を送る")
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(KoeTheme.idle)
                    if renewing, purpose == .all {
                        Button {
                            KoeSettings.keepOpenAIOnly()
                            onDecide(true)
                            dismiss()
                        } label: {
                            Text("録音は OpenAI だけに送る")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .buttonStyle(.bordered)
                        .tint(KoeTheme.idle)
                    }
                    Button {
                        decide(false)
                    } label: {
                        Text("同意しない（この iPhone の中で使う）")
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.bordered)
                    .tint(KoeTheme.idle)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(KoeTheme.background)
            }
            .background(KoeTheme.background.ignoresSafeArea())
            .navigationTitle("外部の AI への送信")
            .navigationBarTitleDisplayMode(.inline)
        }
        // どちらかのボタンで答えてもらう（下にすべらせて閉じると、答えが残らない）
        .interactiveDismissDisabled()
    }

    private func decide(_ agreed: Bool) {
        KoeSettings.decideCloudConsent(agreed, for: purpose)
        onDecide(agreed)
        dismiss()
    }

    private func block(_ title: String, symbol: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(KoeTheme.textPrimary)
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("・").foregroundStyle(KoeTheme.textSecondary)
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(KoeTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KoeTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
#endif
