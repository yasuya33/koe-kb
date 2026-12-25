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

/// クラウドの AI に送る前に出す画面。送るもの・送り先・使い道を示し、「同意して送る」を押したときだけ送る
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
                        Text("録音の送り先に、Groq という会社が加わりました。")
                            .font(.headline)
                            .foregroundStyle(KoeTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(purpose == .ai
                        ? "文章を整えるために、文字にした文章を外部の会社の AI に送ります。"
                        : "声を文字にするために、録音を外部の会社の AI に送ります。")
                        .foregroundStyle(KoeTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    // くわしい説明（中継・学習・保存の条件）はプライバシーポリシーに書く。送るものと送り先の会社名は審査で要るので消さない
                    block("送るもの", symbol: "arrow.up.doc", lines: [
                        purpose == .ai ? "文字にした文章と、整え方の指示" : "録音した声、文字にした文章、整え方の指示",
                        "連絡先・位置情報・Apple ID は送りません",
                    ])
                    block("送り先", symbol: "building.2", lines: [
                        purpose == .ai ? "アメリカの AI の会社（OpenAI, L.L.C.）" : "アメリカの AI の会社 2 社（OpenAI, L.L.C. と Groq, Inc.）",
                    ])
                    block("使い道", symbol: "lock.shield", lines: [
                        purpose == .ai ? "文章を整える・要約するためだけに使います" : "声を文字にし、文章を整える・要約するためだけに使います",
                        "不正利用の確認などのため、送り先に最長 30 日残ることがあります",
                    ])
                    block("同意しない場合", symbol: "iphone", lines: [
                        "何も送らず、この iPhone の中だけで使えます",
                        "あとから設定でいつでも変えられます",
                    ])
                    Link("くわしくはプライバシーポリシーへ", destination: KoeSubscription.privacyURL)
                        .tint(KoeTheme.idle)
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button {
                        decide(true)
                    } label: {
                        Text("同意して送る")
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
                        Text("同意しない（何も送らない）")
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
