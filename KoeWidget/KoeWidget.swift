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
                Image(systemName: "mic.fill").foregroundStyle(.red)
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
                    Image(systemName: "mic.fill").foregroundStyle(.red).padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.center) {
                    StateLabel(state: context.state, modeName: context.attributes.modeName)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StopButton(state: context.state).padding(.trailing, 8)
                }
            } compactLeading: {
                Image(systemName: context.state.phase == "recording" ? "mic.fill" : "waveform")
                    .foregroundStyle(.red)
            } compactTrailing: {
                if context.state.phase == "recording" {
                    Text(context.state.startedAt, style: .timer)
                        .monospacedDigit()
                        .frame(maxWidth: 44)
                } else {
                    Image(systemName: context.state.phase == "done" ? "checkmark" : "hourglass")
                }
            } minimal: {
                Image(systemName: "mic.fill").foregroundStyle(.red)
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
            Text("koe・\(modeName)").font(.caption).foregroundStyle(.secondary)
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
        }
    }
}
