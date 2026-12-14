//
//  KoeTheme.swift
//  koe: 本体の「声」タブとライブアクティビティで共有する配色。
//  1.1: 「和紙とインク」。アイコンと同じ生成りの紙・墨・水色を土台に、録音は朱、処理中は藍、完了は緑で状態を分ける。
//  ライト（生成りの紙）とダーク（墨）の両方を持ち、端末の設定か koe の設定「見た目」に従って切り替わる
//

import SwiftUI
import UIKit

enum KoeTheme {
    private static func dyn(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    private static func hex(_ v: UInt32, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
    }

    static let background = dyn(hex(0xF4F1EA), hex(0x17171A))                 // 生成りの紙 / 墨
    static let surface = dyn(hex(0xFBFAF6), hex(0x222226))                    // カード
    static let stroke = dyn(hex(0x16171B, 0.10), UIColor.white.withAlphaComponent(0.10))
    static let textPrimary = dyn(hex(0x16171B), hex(0xEDEAE3))
    static let textSecondary = dyn(hex(0x5E5A52), hex(0xA8A398))
    static let textTertiary = dyn(hex(0x6E695F), hex(0x8F8A80))
    /// 状態の色で塗ったボタンの上の文字（ライトは濃い色の上に白、ダークは明るい色の上に墨）
    static let onAccent = dyn(.white, hex(0x17171A))

    // ライトは紙の上で読めるように濃いめ、ダークは墨の上で見えるように明るめ
    static let idle = dyn(hex(0x0080B8), hex(0x5CC8EE))        // 水色: 待機・準備完了
    static let recording = dyn(hex(0xC8452D), hex(0xE8664E))   // 朱: 録音中
    static let processing = dyn(hex(0x3D4F9F), hex(0x8E9CE0))  // 藍: 文字起こし中
    static let success = dyn(hex(0x2E7D5B), hex(0x5CC79A))     // 緑: 完了

    // 録音ボタン（墨の丸）
    /// 待機中の丸の色。ライトは墨、ダークは紙の色
    static let ink = dyn(hex(0x16171B), hex(0xEDEAE3))
    /// 丸の上に描く声の線（ライトは水色、ダークは背景の墨）
    static let inkLine = dyn(hex(0x0080B8), hex(0x17171A))
    /// 録音中・処理中の丸の上の印（止めるの四角、声の線）
    static let onInk = dyn(hex(0xFBFAF6), hex(0x17171A))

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
