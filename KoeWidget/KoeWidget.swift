import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct KoeWidgetBundle: WidgetBundle {
    var body: some Widget {
        KoeLiveActivity()
    }
}

struct KoeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KoeAttributes.self) { context in
            // ロック画面・通知センター
            HStack(spacing: 12) {
                PhaseIcon(phase: context.state.phase)
                StateLabel(state: context.state, modeName: context.attributes.modeName)
                Spacer()
                StopButton(state: context.state)
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PhaseIcon(phase: context.state.phase).padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.center) {
                    StateLabel(state: context.state, modeName: context.attributes.modeName)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StopButton(state: context.state).padding(.trailing, 8)
                }
            } compactLeading: {
                PhaseIcon(phase: context.state.phase)
            } compactTrailing: {
                if context.state.phase == "recording" {
                    Text(context.state.startedAt, style: .timer)
                        .monospacedDigit()
                        .frame(maxWidth: 44)
                } else {
                    switch context.state.phase {
                    case "processing": Image(systemName: "hourglass")
                    case "done": Image(systemName: "checkmark")
                    default: EmptyView()
                    }
                }
            } minimal: {
                PhaseIcon(phase: context.state.phase)
            }
        }
    }
}

private struct StateLabel: View {
    let state: KoeAttributes.ContentState
    let modeName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if state.phase == "recording" {
                Text(state.startedAt, style: .timer).font(.headline).monospacedDigit()
            } else {
                Text(state.message).font(.headline)
            }
            Text(state.phase == "standby" ? "キーボードのマイクで録音・\(modeName)" : "koe・\(modeName)")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct StopButton: View {
    let state: KoeAttributes.ContentState

    var body: some View {
        if state.phase == "recording" {
            Button(intent: KoeStopRecordingIntent()) {
                Label("停止", systemImage: "stop.fill")
            }
            .tint(.red)
        } else if state.phase == "standby" {
            Button(intent: KoeEndSessionIntent()) {
                Label("終了", systemImage: "xmark")
            }
            .tint(.gray)
        }
    }
}

/// 待機中は緑の波形、録音中は赤いマイク、それ以外はグレー
private struct PhaseIcon: View {
    let phase: String

    var body: some View {
        switch phase {
        case "recording": Image(systemName: "mic.fill").foregroundStyle(.red)
        case "standby": Image(systemName: "waveform").foregroundStyle(.green)
        default: Image(systemName: "waveform").foregroundStyle(.gray)
        }
    }
}
