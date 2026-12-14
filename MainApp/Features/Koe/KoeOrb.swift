//
//  KoeOrb.swift
//  koe: 「声」タブの中央の録音ボタン。1.1 は「墨の丸」: アイコンと同じ手書きの丸に、手書きの声の線。
//  待機は墨の丸（ダークは紙の色）に水色の声の線、録音中は朱の丸に止めるの四角（縁が声の大きさで揺れる）、
//  処理中は藍の丸の上で声の線が書かれていく
//

import SwiftUI

struct KoeOrb: View {
    let phase: String            // idle / standby / recording / processing
    let level: () -> Float       // 録音中の音量（毎フレーム読む）
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var recording: Bool { phase == "recording" }
    private var processing: Bool { phase == "processing" }

    private var fill: Color {
        switch phase {
        case "recording": return KoeTheme.recording
        case "processing": return KoeTheme.processing
        default: return KoeTheme.ink
        }
    }

    var body: some View {
        Button(action: action) {
            // 待機中・視差効果を減らす設定のときは描き直さない（電池）
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !(recording || processing))) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                let lv: CGFloat = recording ? CGFloat(level()) : 0
                ZStack {
                    // 録音中: 丸の外の縁が声の大きさで広がる
                    if recording {
                        KoeInkBlob()
                            .stroke(KoeTheme.recording.opacity(0.35 + 0.3 * Double(lv)), lineWidth: 3)
                            .frame(width: 214, height: 214)
                            .scaleEffect(1 + 0.10 * lv)
                            .transition(.opacity)
                    }
                    KoeInkBlob()
                        .fill(fill)
                        .frame(width: 196, height: 196)
                        .shadow(color: KoeTheme.textPrimary.opacity(0.14), radius: 14, y: 6)
                        .scaleEffect(1 + 0.03 * lv)
                    mark(t: t)
                }
            }
        }
        .buttonStyle(KoeOrbPress())
        .frame(width: 248, height: 248)
        .contentShape(Circle())
        .animation(.easeInOut(duration: 0.3), value: phase)
        .accessibilityLabel(recording ? "録音を止める" : processing ? "文字にしています" : "録音を始める")
    }

    /// 丸の上の印: 待機は声の線、録音中は止めるの四角、処理中は書かれていく声の線
    @ViewBuilder
    private func mark(t: Double) -> some View {
        switch phase {
        case "recording":
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(KoeTheme.onInk)
                .frame(width: 44, height: 44)
                .transition(.scale.combined(with: .opacity))
        case "processing":
            KoeVoiceLine()
                .trim(from: 0, to: writtenPart(t))
                .stroke(KoeTheme.onInk, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                .frame(width: 196, height: 196)
        default:
            KoeVoiceLine()
                .stroke(KoeTheme.inkLine, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                .frame(width: 196, height: 196)
        }
    }

    /// 処理中に書かれた線の割合。1.6 秒ごとに左から書き直す（動きを減らす設定では線をそのまま出す）
    private func writtenPart(_ t: Double) -> CGFloat {
        if reduceMotion { return 1 }
        return max(0.02, CGFloat((t / 1.6).truncatingRemainder(dividingBy: 1)))
    }
}

/// アイコンと同じ、少しゆがんだ手書きの丸（モックの 120 四方の絵のうち、(7,6)〜(113,112) を枠いっぱいに伸ばす）
struct KoeInkBlob: Shape {
    func path(in rect: CGRect) -> Path {
        let p = KoeInkPoint(rect)
        var path = Path()
        path.move(to: p(60, 7))
        path.addCurve(to: p(113, 61), control1: p(89, 6), control2: p(114, 31))
        path.addCurve(to: p(58, 113), control1: p(112, 91), control2: p(88, 114))
        path.addCurve(to: p(7, 58), control1: p(29, 112), control2: p(6, 88))
        path.addCurve(to: p(61, 9), control1: p(8, 30), control2: p(33, 8))
        path.closeSubpath()
        return path
    }
}

/// 丸の上の手書きの声の線（丸と同じ座標で描く）
struct KoeVoiceLine: Shape {
    func path(in rect: CGRect) -> Path {
        let p = KoeInkPoint(rect)
        var path = Path()
        path.move(to: p(33, 62))
        path.addCurve(to: p(55, 60), control1: p(40, 42), control2: p(47, 82))
        path.addCurve(to: p(78, 59), control1: p(63, 38), control2: p(70, 83))
        path.addCurve(to: p(90, 57), control1: p(83, 47), control2: p(87, 58))
        return path
    }
}

/// モックの 120 四方の座標を枠の中の点に直す
private struct KoeInkPoint {
    let rect: CGRect

    init(_ rect: CGRect) { self.rect = rect }

    func callAsFunction(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: rect.minX + (x - 7) * rect.width / 106, y: rect.minY + (y - 6) * rect.height / 108)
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
