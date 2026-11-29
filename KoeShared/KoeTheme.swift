//
//  KoeTheme.swift
//  koe: 本体の「声」タブとライブアクティビティで共有する配色。
//  黒に近い背景に、待機はシアン、録音はマゼンタ寄りの赤、処理中はバイオレットの光を一色だけ灯す（色で状態が分かる）
//

import SwiftUI

enum KoeTheme {
    static let background = Color(red: 0.035, green: 0.04, blue: 0.06)
    static let surface = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.10)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.52)

    static let idle = Color(red: 0.36, green: 0.90, blue: 1.00)        // シアン: 待機・準備完了
    static let recording = Color(red: 1.00, green: 0.30, blue: 0.48)   // マゼンタ寄りの赤: 録音中
    static let processing = Color(red: 0.62, green: 0.48, blue: 1.00)  // バイオレット: 文字起こし中
    static let success = Color(red: 0.42, green: 0.95, blue: 0.70)     // ミント: 完了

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
        return LinearGradient(colors: [c, c.mix(with: .white, by: 0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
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
