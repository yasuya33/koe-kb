//
//  KoeOrb.swift
//  koe: 「声」タブの中央の録音ボタン。状態の色で光り、録音中は周りの目盛りが声の大きさで伸びる
//

import SwiftUI

struct KoeOrb: View {
    let phase: String            // idle / standby / recording / processing
    let level: () -> Float       // 録音中の音量（毎フレーム読む）
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { KoeTheme.accent(phase) }
    private var recording: Bool { phase == "recording" }

    private var icon: String {
        switch phase {
        case "recording": return "stop.fill"
        case "processing": return "waveform"
        default: return "mic.fill"
        }
    }

    /// 輪の回る速さ（度/秒）: 待機はゆっくり、録音・処理中は速く
    private var spinSpeed: Double {
        switch phase {
        case "recording": return 90
        case "processing": return 220
        default: return 18
        }
    }

    var body: some View {
        Button(action: action) {
            // 何もしていないとき・視差効果を減らす設定のときは描き直さない（電池）
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || phase == "idle")) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                let lv: CGFloat = recording ? CGFloat(level()) : 0
                let breathe: Double = 0.5 + 0.5 * sin(t * 1.4)
                let glowOpacity: Double = 0.22 + 0.10 * breathe + 0.35 * Double(lv)
                let glowScale: CGFloat = 0.78 + 0.25 * lv
                let coreScale: CGFloat = 1 + 0.04 * lv
                // 絶対時刻のままだと状態が変わった瞬間に角度が飛ぶので 0〜360 に収める
                let ringAngle = Angle.degrees((t * spinSpeed).truncatingRemainder(dividingBy: 360))
                ZStack {
                    // 背後の光
                    Circle()
                        .fill(accent)
                        .blur(radius: 60)
                        .opacity(glowOpacity)
                        .scaleEffect(glowScale)
                    // 声の大きさで伸びる目盛り
                    KoeTicks(t: t, level: lv, recording: recording, color: accent)
                    // 回る光の輪
                    Circle()
                        .strokeBorder(
                            AngularGradient(colors: [accent, accent.opacity(0.0), accent.opacity(0.0), accent],
                                            center: .center, angle: ringAngle),
                            lineWidth: 1.5
                        )
                        .padding(22)
                        .transaction { $0.animation = nil }
                    // 中心
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Circle().fill(RadialGradient(colors: [accent.opacity(0.30), accent.opacity(0.02)],
                                                         center: .center, startRadius: 4, endRadius: 90))
                        )
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                        .padding(34)
                        .scaleEffect(coreScale)
                    Image(systemName: icon)
                        .font(.system(size: 46, weight: .medium))
                        .foregroundStyle(KoeTheme.gradient(phase))
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.variableColor.iterative, isActive: phase == "processing")
                        .shadow(color: accent.opacity(0.6), radius: 12)
                }
            }
        }
        .buttonStyle(KoeOrbPress())
        .frame(width: 248, height: 248)
        .accessibilityLabel(recording ? "録音を止める" : "録音を始める")
    }
}

/// 円周の目盛り。待機中は短く静かに、録音中は声の大きさに合わせて波打つ
private struct KoeTicks: View {
    let t: Double
    let level: CGFloat
    let recording: Bool
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = min(size.width, size.height) / 2 - 4
            let count = 72
            for i in 0..<count {
                let fi = Double(i)
                let a: Double = fi / Double(count) * 2 * Double.pi - Double.pi / 2
                let wobble: Double = 0.5 + 0.5 * sin(t * 6 + fi * 0.85)
                let w = CGFloat(wobble)
                let len: CGFloat = recording ? 3 + level * 16 * w : 2 + 1.5 * w
                let dx = CGFloat(cos(a))
                let dy = CGFloat(sin(a))
                let inner: CGFloat = outer - len
                let p1 = CGPoint(x: c.x + dx * outer, y: c.y + dy * outer)
                let p2 = CGPoint(x: c.x + dx * inner, y: c.y + dy * inner)
                var path = Path()
                path.move(to: p1)
                path.addLine(to: p2)
                let alpha: Double = recording ? 0.35 + 0.55 * Double(level) * wobble : 0.18
                ctx.stroke(path, with: .color(color.opacity(alpha)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }
}

/// 押すと少し沈む
private struct KoeOrbPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}
