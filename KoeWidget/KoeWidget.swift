import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct KoeWidgetBundle: WidgetBundle {
    var body: some Widget {
        KoeLiveActivity()
        KoeRecordControl()
    }
}

/// コントロールセンター・ロック画面・アクションボタンに置ける録音ボタン（ショートカットを作らなくても使える）
struct KoeRecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "koe.record") {
            ControlWidgetButton(action: KoeControlRecordingIntent()) {
                Label("録音 / 停止", systemImage: "mic.fill")
            }
        }
        .displayName("録音 / 停止")
        .description("KoeStyle を開かずに録音を始めます。もう一度押すと止まって文字になります。")
    }
}

/// ロック画面と Dynamic Island。本体の「声」タブと同じ配色（KoeShared/KoeTheme.swift）で、色だけで状態が分かる
struct KoeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KoeAttributes.self) { context in
            // ロック画面・通知センター: 左に状態、右に操作（親指で押しやすい位置）
            HStack(spacing: 14) {
                PhaseOrb(phase: context.state.phase, size: 46)
                StateLabel(state: context.state, modeName: context.attributes.modeName)
                Spacer(minLength: 8)
                ActionButton(state: context.state)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .activityBackgroundTint(KoeTheme.background.opacity(0.92))
            .activitySystemActionForegroundColor(KoeTheme.textPrimary)
        } dynamicIsland: { context in
            let accent = KoeTheme.accent(context.state.phase)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PhaseOrb(phase: context.state.phase, size: 44).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    StateLabel(state: context.state, modeName: context.attributes.modeName)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ActionButton(state: context.state).padding(.trailing, 4)
                }
            } compactLeading: {
                Image(systemName: PhaseOrb.symbol(context.state.phase))
                    .foregroundStyle(accent)
            } compactTrailing: {
                switch context.state.phase {
                case "recording":
                    Text(context.state.startedAt, style: .timer)
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .frame(maxWidth: 44)
                case "processing":
                    Image(systemName: "hourglass").foregroundStyle(accent)
                case "done":
                    Image(systemName: "checkmark").foregroundStyle(accent)
                default:
                    Circle().fill(accent).frame(width: 6, height: 6)
                }
            } minimal: {
                Image(systemName: PhaseOrb.symbol(context.state.phase))
                    .foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
    }
}

/// 状態の色で光る丸いアイコン
private struct PhaseOrb: View {
    let phase: String
    let size: CGFloat

    static func symbol(_ phase: String) -> String {
        switch phase {
        case "recording": return "mic.fill"
        case "processing": return "waveform"
        case "done": return "checkmark"
        default: return "waveform"
        }
    }

    var body: some View {
        let accent = KoeTheme.accent(phase)
        Image(systemName: Self.symbol(phase))
            .font(.system(size: size * 0.40, weight: .semibold))
            .foregroundStyle(KoeTheme.gradient(phase))
            .frame(width: size, height: size)
            .background(
                Circle().fill(RadialGradient(colors: [accent.opacity(0.35), accent.opacity(0.08)],
                                             center: .center, startRadius: 2, endRadius: size * 0.6))
            )
            .overlay(Circle().strokeBorder(accent.opacity(0.55), lineWidth: 1))
    }
}

private struct StateLabel: View {
    let state: KoeAttributes.ContentState
    let modeName: String

    private var caption: String {
        switch state.phase {
        case "standby": return "キーボードのマイクで録音"
        case "recording": return "録音中・\(modeName)"
        case "processing": return "文字起こし中・\(modeName)"
        default: return "KoeStyle・\(modeName)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if state.phase == "recording" {
                Text(state.startedAt, style: .timer)
                    .font(.system(size: 24, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(KoeTheme.textPrimary)
            } else {
                Text(state.message)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(KoeTheme.textPrimary)
                    .lineLimit(1)
            }
            Text(caption)
                .font(.caption)
                .foregroundStyle(KoeTheme.textSecondary)
                .lineLimit(1)
        }
    }
}

/// 録音中は「停止」、待機中は「終了」。それ以外は出さない
private struct ActionButton: View {
    let state: KoeAttributes.ContentState

    var body: some View {
        switch state.phase {
        case "recording":
            Button(intent: KoeStopRecordingIntent()) {
                Label("停止", systemImage: "stop.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(KoeTheme.recording)
        case "standby":
            Button(intent: KoeEndSessionIntent()) {
                Label("終了", systemImage: "xmark")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .tint(KoeTheme.textSecondary)
        default:
            EmptyView()
        }
    }
}
