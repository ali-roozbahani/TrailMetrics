//
//  TrackingLiveActivity.swift
//  TrackingWidgetExtension
//
//  The Live Activity of design/notification/spec.md: the lock screen and the Dynamic Island.
//

import DesignSystem
import SwiftUI
import WidgetKit

struct TrackingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TrackingActivityAttributes.self) { context in
            TrackingLockScreenView(context: context)
                // Not `activityBackgroundTint`: with the device in light, iOS 26.5 drew the tint in its light color
                // under content in the dark ones. Drawn here, text and background always have the same theme.
                .background(TrailColor.surfaceContainer)
                .activitySystemActionForegroundColor(TrailColor.onSurface)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if !context.isStale { DistanceCell(state: context.state) }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.isStale { SpeedCell(state: context.state) }
                }
                DynamicIslandExpandedRegion(.center) {
                    if context.isStale {
                        TrackingStoppedText()
                    } else {
                        TimeCell(state: context.state)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.isStale {
                        StopButton()
                    } else {
                        // `warning` is the Pause color on the island's black.
                        ControlsRow(status: context.state.status, pauseColor: TrailColor.warning)
                    }
                }
            } compactLeading: {
                StatusSymbol(context: context)
            } compactTrailing: {
                if context.isStale {
                    Image(systemName: "exclamationmark.circle")
                        .accessibilityLabel(Text("Tracking stopped", bundle: .main))
                } else {
                    Text(context.state.shownDistance())
                        .monospacedDigit()
                }
            } minimal: {
                StatusSymbol(context: context)
            }
            .widgetURL(TrackingLiveActivityConstants.deepLinkURL)
        }
    }
}

private struct TrackingLockScreenView: View {
    let context: ActivityViewContext<TrackingActivityAttributes>

    var body: some View {
        VStack(spacing: TrailSpacing.space2) {
            header
            if context.isStale {
                // The app has not updated for longer than its heartbeat allows: its process is gone. The time
                // and the numbers would be old, so only the way back is shown (a tap opens the app, which
                // offers the restored session's Resume and Stop).
                TrackingStoppedText()
            } else {
                HStack(spacing: TrailSpacing.space2) {
                    DistanceCell(state: context.state)
                    TimeCell(state: context.state)
                    SpeedCell(state: context.state)
                }
                ControlsRow(status: context.state.status, pauseColor: TrailColor.onWarningContainer)
            }
        }
        .padding(.horizontal, TrailSpacing.space4)
        .padding(.top, TrailSpacing.space3)
        .padding(.bottom, context.isStale ? TrailSpacing.space3 : TrailSpacing.space1)
        // The system cuts off what is higher than 160 pt, which would be the buttons.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .widgetURL(TrackingLiveActivityConstants.deepLinkURL)
    }

    private var header: some View {
        HStack {
            Label {
                Text(LocalizedStringKey(context.attributes.activityType), bundle: .main)
            } icon: {
                Image(systemName: activitySymbolName(for: context.attributes.activityType))
            }
            .font(TrailFont.titleMedium)
            .foregroundStyle(TrailColor.onSurface)
            Spacer()
            if context.isStale {
                Button(intent: StopTrackingIntent()) {
                    Label { Text("Stop", bundle: .main) } icon: { Image(systemName: "stop.fill") }
                }
                .tint(TrailColor.error)
            } else {
                stateText
                    .font(TrailFont.bodySmall)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(minimumTextScale)
    }

    @ViewBuilder private var stateText: some View {
        switch context.state.status {
        case .waitingForFirstFix: Text("Finding your location…", bundle: .main)
        case .recording: EmptyView()
        case .paused: Text("Paused", bundle: .main)
        }
    }
}

/// Pause or Resume, then Stop: text buttons on a row of their own. Pause and Resume act without opening the app.
private struct ControlsRow: View {
    let status: TrackingActivityAttributes.Status
    let pauseColor: Color

    var body: some View {
        HStack(spacing: TrailSpacing.space5) {
            switch status {
            case .waitingForFirstFix, .recording:
                Button(intent: PauseTrackingIntent()) {
                    ControlText(text: Text("Pause", bundle: .main), color: pauseColor)
                }
                .disabled(status == .waitingForFirstFix)
                .opacity(status == .waitingForFirstFix ? disabledOpacity : 1)
            case .paused:
                Button(intent: ResumeTrackingIntent()) {
                    ControlText(text: Text("Resume", bundle: .main), color: TrailColor.primary)
                }
            }
            StopButton()
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}

private struct StopButton: View {
    var body: some View {
        Button(intent: StopTrackingIntent()) {
            ControlText(text: Text("Stop", bundle: .main), color: TrailColor.error)
        }
        .buttonStyle(.plain)
    }
}

private struct ControlText: View {
    let text: Text
    let color: Color

    var body: some View {
        text
            .font(TrailFont.labelLarge.bold())
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, TrailSpacing.space3)
            .frame(minWidth: TrailSpacing.touchIOS, minHeight: TrailSpacing.touchIOS)
            .contentShape(Rectangle())
    }
}

private struct DistanceCell: View {
    let state: TrackingActivityAttributes.ContentState

    var body: some View {
        MetricCell(
            label: Text("Distance", bundle: .main),
            systemImage: "point.topleft.down.curvedto.point.bottomright.up"
        ) {
            Text(state.shownDistance())
        }
    }
}

private struct TimeCell: View {
    let state: TrackingActivityAttributes.ContentState

    var body: some View {
        MetricCell(label: Text("Time", bundle: .main), systemImage: "clock") {
            ElapsedTimerText(state: state)
        }
    }
}

private struct SpeedCell: View {
    let state: TrackingActivityAttributes.ContentState

    var body: some View {
        MetricCell(
            label: state.status == .paused ? Text("Avg. speed", bundle: .main) : Text("Speed", bundle: .main),
            systemImage: "gauge.with.needle"
        ) {
            Text(state.shownSpeed())
        }
    }
}

/// A value over its icon and label, in the system's colors: on the island that is white on black.
private struct MetricCell<Value: View>: View {
    let label: Text
    let systemImage: String
    @ViewBuilder let value: () -> Value

    var body: some View {
        VStack(spacing: 2) {
            value()
                .font(TrailFont.titleMedium)
                .monospacedDigit()
                .foregroundStyle(TrailColor.onSurface)
            HStack(spacing: TrailSpacing.space1) {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
                label
            }
            .font(TrailFont.labelSmall)
            .foregroundStyle(TrailColor.onSurfaceVariant)
        }
        .lineLimit(1)
        .minimumScaleFactor(minimumTextScale)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The activity's icon, or the pause icon while the session is paused.
private struct StatusSymbol: View {
    let context: ActivityViewContext<TrackingActivityAttributes>

    var body: some View {
        if context.state.status == .paused, !context.isStale {
            Image(systemName: "pause.fill")
                .accessibilityLabel(Text("Paused", bundle: .main))
        } else {
            Image(systemName: activitySymbolName(for: context.attributes.activityType))
                .accessibilityLabel(Text(LocalizedStringKey(context.attributes.activityType), bundle: .main))
        }
    }
}

/// The elapsed time, drawn by the system from the state's start date: it advances with no update and, once
/// the session is paused, is held at the date it was paused. The upper bound is longer than a Live Activity
/// can last (8 hours active, then up to 4 on the lock screen).
private struct ElapsedTimerText: View {
    let state: TrackingActivityAttributes.ContentState

    var body: some View {
        Text(
            timerInterval: state.timerStart...state.timerStart.addingTimeInterval(12 * 60 * 60),
            pauseTime: state.pausedAt,
            countsDown: false,
            showsHours: true
        )
        .multilineTextAlignment(.center)
    }
}

/// What a stale Activity shows in place of the time and the metrics: tracking stopped, and a tap opens the app.
private struct TrackingStoppedText: View {
    var body: some View {
        VStack(spacing: 2) {
            Text("Tracking stopped", bundle: .main)
                .font(.headline)
                .foregroundStyle(TrailColor.onSurface)
            Text("Tap to open TrailMetrics and continue.", bundle: .main)
                .font(.caption)
                .foregroundStyle(TrailColor.onSurfaceVariant)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private let minimumTextScale: CGFloat = 0.5
private let disabledOpacity = 0.38

// Matches Route's StartTrackingPanel.swift (ActivityTypeControl.symbolName) —
// same activity types, same icons. Keyed by the display-name String from
// TrackingActivityAttributes.activityType (set from the Tracking package's
// ActivityType.liveActivityKey) rather than the Kotlin ActivityType enum itself,
// since this target can't import SharedKit. Keep in sync with that mapping.
private func activitySymbolName(for activityType: String) -> String {
    switch activityType {
    case "Cycling": return "bicycle"
    case "Walking": return "figure.walk"
    default: return "figure.run"
    }
}
