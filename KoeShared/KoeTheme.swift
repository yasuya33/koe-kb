//
//  KoeTheme.swift
//  koe: 本体の「声」タブとライブアクティビティで共有する配色。
//  背景に、待機はシアン、録音はマゼンタ寄りの赤、処理中はバイオレットの光を一色だけ灯す（色で状態が分かる）。
//  ライト（白基調）とダークの両方を持ち、端末の設定か koe の設定「見た目」に従って切り替わる
//

import SwiftUI
import UIKit

enum KoeTheme {
    private static func dyn(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
        UIColor(red: r, green: g, blue: b, alpha: 1)
    }

    static let background = dyn(rgb(0.955, 0.96, 0.975), rgb(0.035, 0.04, 0.06))
    static let surface = dyn(UIColor.white.withAlphaComponent(0.8), UIColor.white.withAlphaComponent(0.06))
    static let stroke = dyn(UIColor.black.withAlphaComponent(0.08), UIColor.white.withAlphaComponent(0.10))
    static let textPrimary = dyn(rgb(0.07, 0.08, 0.10), .white)
    static let textSecondary = dyn(UIColor.black.withAlphaComponent(0.62), UIColor.white.withAlphaComponent(0.62))
    static let textTertiary = dyn(UIColor.black.withAlphaComponent(0.55), UIColor.white.withAlphaComponent(0.52))
    /// 状態の色で塗ったボタンの上の文字（ライトは濃い色の上に白、ダークは明るい色の上に黒）
    static let onAccent = dyn(.white, .black)

    // ライトは白い背景の上で読めるように濃いめ、ダークは光って見えるように明るめ
    static let idle = dyn(rgb(0.00, 0.50, 0.72), rgb(0.36, 0.90, 1.00))        // シアン: 待機・準備完了
    static let recording = dyn(rgb(0.86, 0.10, 0.32), rgb(1.00, 0.30, 0.48))   // マゼンタ寄りの赤: 録音中
    static let processing = dyn(rgb(0.42, 0.28, 0.88), rgb(0.62, 0.48, 1.00))  // バイオレット: 文字起こし中
    static let success = dyn(rgb(0.05, 0.56, 0.36), rgb(0.42, 0.95, 0.70))     // ミント: 完了

    /// 状態ごとの光の色。ライブアクティビティの phase（standby / recording / processing / done）と同じ名前
    static func accent(_ phase: String) -> Color {
        switch phase {
        case "recording": return recording
        case "processing": return processing
        case "done": return success
        default: return idle
        }
    }

    static func gradient(_ phase: String) -> LinearGradient {
        let c = accent(phase)
        return LinearGradient(colors: [c, c.mix(with: textPrimary, by: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// 薄いガラスのカード（背景の光が透ける）
struct KoeGlass: ViewModifier {
    var radius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial.opacity(0.55), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .background(KoeTheme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(KoeTheme.stroke, lineWidth: 0.5))
    }
}

extension View {
    func koeGlass(radius: CGFloat = 22) -> some View { modifier(KoeGlass(radius: radius)) }
}
