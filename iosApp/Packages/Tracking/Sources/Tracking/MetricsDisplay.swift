//
//  MetricsDisplay.swift
//  Tracking
//

import DesignSystem
import SharedKit
import SwiftUI

/// The metrics card (design/tracking/spec.md, "Layout"): one row of four cells, two rows of two at large text.
struct MetricsDisplay: View {
    let metrics: TrackingMetrics
    /// The time to show (`TrackingViewModel.displayedElapsedMillis`), not `metrics.elapsedMillis`. Read again once a
    /// second while this panel is on screen, so the time moves between location events and only this panel
    /// re-renders for it.
    let elapsedMillis: () -> Int64
    /// `domain`'s choice of speed (`TrackingViewModel.shownSpeed`): the last fix's while Tracking, the session's
    /// average while Paused and Finished.
    let speed: ShownSpeed?
    let calories: Double?
    /// The metrics follow the locale SwiftUI hands down (the system's, or the one a scene or a UI test's launch sets).
    @Environment(\.locale) private var locale

    var body: some View {
        let format = MetricsFormat(locale: locale)
        TrackingRow(kind: .metrics) {
            TrackingMetricCell(
                label: Text("Distance", bundle: .module),
                value: format.distance(meters: metrics.distanceMeters),
                systemImage: "point.topleft.down.curvedto.point.bottomright.up"
            )
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                TrackingMetricCell(
                    label: Text("Time", bundle: .module),
                    value: format.elapsedTime(milliseconds: elapsedMillis()),
                    systemImage: "clock"
                )
            }
            TrackingMetricCell(
                label: speedLabel,
                value: format.speed(metersPerSecond: speed?.metersPerSecond.map { Double($0.floatValue) }),
                systemImage: "gauge.with.needle"
            )
            TrackingMetricCell(
                label: Text("Calories", bundle: .module),
                value: format.calories(kilocalories: calories),
                systemImage: "flame"
            )
        }
        .padding(.horizontal, TrailSpacing.space1)
        .padding(.vertical, TrailSpacing.space2)
        .background {
            RoundedRectangle(cornerRadius: TrailRadius.radiusLg).fill(TrailColor.surfaceContainer).cardElevation()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tracking.metricsCard")
    }

    private var speedLabel: Text {
        switch speed?.kind {
        case .average: return Text("Avg. Speed", bundle: .module)
        case .current, nil: return Text("Speed", bundle: .module)
        }
    }
}

private struct TrackingMetricCell: View {
    /// Large text: a value or a label that is wider than its half of the card gets smaller instead of being cut.
    private static let smallestScale = 0.5

    let label: Text
    let value: String
    let systemImage: String

    @ScaledMetric(relativeTo: .title3) private var valueSize: CGFloat = 18
    @ScaledMetric(relativeTo: .caption2) private var iconSize: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(size: valueSize, weight: .medium).monospacedDigit())
                .foregroundStyle(TrailColor.onSurface)
            HStack(spacing: TrailSpacing.space1) {
                Image(systemName: systemImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: iconSize, height: iconSize)
                    .accessibilityHidden(true)
                label
                    .font(TrailFont.labelSmall)
            }
            .foregroundStyle(TrailColor.onSurfaceVariant)
            // VoiceOver reads the label before the value.
            .accessibilitySortPriority(1)
        }
        .lineLimit(1)
        .minimumScaleFactor(Self.smallestScale)
        .padding(.horizontal, TrailSpacing.space1)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// "Finding your location…" (tracking.waiting) and "Paused" (tracking.paused), under the card.
struct TrackingChip: View {
    let text: Text

    var body: some View {
        text
            .font(TrailFont.labelLarge)
            .foregroundStyle(TrailColor.onWarningContainer)
            .multilineTextAlignment(.center)
            .padding(.horizontal, TrailSpacing.space3)
            .padding(.vertical, TrailSpacing.space2)
            // Fully round on one line, not a tall capsule once the text wraps.
            .background(TrailColor.warningContainer, in: RoundedRectangle(cornerRadius: TrailRadius.radiusXl))
            .frame(minHeight: TrailSpacing.touchIOS)
    }
}

/// An error, or why recording could not start (tracking.not-started), under the Back row. With `onClosed` it has an OK.
struct TrackingMessage: View {
    let text: String
    var onClosed: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
            : AnyLayout(HStackLayout(spacing: TrailSpacing.space2))
        layout {
            Text(text)
                .font(TrailFont.bodyMedium)
                .foregroundStyle(TrailColor.inverseOnSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, TrailSpacing.space4)
            if let onClosed {
                Button(action: onClosed) {
                    Text("OK", bundle: .module)
                        .font(TrailFont.labelLarge)
                        .foregroundStyle(TrailColor.inversePrimary)
                        .frame(minWidth: TrailSpacing.touchIOS, minHeight: TrailSpacing.touchIOS)
                }
            }
        }
        .padding(.horizontal, TrailSpacing.space4)
        .background(TrailColor.inverseSurface, in: RoundedRectangle(cornerRadius: TrailRadius.radiusSm))
        // It appears away from VoiceOver's focus.
        .onChange(of: text, initial: true) { AccessibilityNotification.Announcement(text).post() }
    }
}

/// A round button over the map: Back, and the 2D/3D button.
struct RoundMapButton: View {
    enum Face {
        case symbol(String)
        case text(Text)
    }

    let face: Face
    let label: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            faceView
                // The button keeps its 44 pt; a long press shows it large instead.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(TrailColor.onSurface)
                .frame(width: TrailSpacing.touchIOS, height: TrailSpacing.touchIOS)
                .background { Circle().fill(TrailColor.surface).buttonElevation() }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer {
            switch face {
            case .symbol(let name): Label { label } icon: { Image(systemName: name) }
            case .text: label
            }
        }
    }

    @ViewBuilder private var faceView: some View {
        switch face {
        case .symbol(let name): Image(systemName: name).font(TrailFont.titleMedium)
        case .text(let text): text.font(TrailFont.labelLarge.weight(.bold))
        }
    }
}

/// "Re-center" (tracking.map-moved), at the right end of the space above the controls.
struct RecenterButton: View {
    /// The map's Google logo is at the left end of the same line; large text gets smaller instead of covering it.
    private static let logoWidth: CGFloat = 108
    private static let smallestScale = 0.5

    let action: () -> Void
    @ScaledMetric(relativeTo: .subheadline) private var scaledIconSize: CGFloat = 20

    var body: some View {
        let iconSize = TrackingLayout.recenterIconSize(scaled: scaledIconSize)
        HStack(spacing: 0) {
            Spacer(minLength: Self.logoWidth)
            Button(action: action) {
                HStack(spacing: TrailSpacing.space2) {
                    Image(systemName: "scope")
                        .resizable()
                        .scaledToFit()
                        .frame(width: iconSize, height: iconSize)
                        .accessibilityHidden(true)
                    Text("Re-center", bundle: .module)
                        .font(TrailFont.labelLarge)
                        .lineLimit(1)
                        .minimumScaleFactor(Self.smallestScale)
                }
                .foregroundStyle(TrailColor.primary)
                .padding(.horizontal, TrailSpacing.space4)
                .frame(minHeight: TrackingLayout.recenterHeight)
                .background { Capsule().fill(TrailColor.surface).cardElevation() }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A button of the controls, the finish card or the stop sheet: `radius-full`, the full width it is given, 56 pt high
/// (it grows with the text).
struct TrackingButtonStyle: ButtonStyle {
    enum Kind { case primary, warning, error, tonal, text }

    private static let dimmedOpacity = 0.38
    private static let pressedOpacity = 0.8

    @Environment(\.isEnabled) private var isEnabled
    let kind: Kind
    var minHeight: CGFloat = 56
    /// Over the map: with a shadow, and opaque when it is disabled.
    var isRaised = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TrailFont.titleMedium)
            .multilineTextAlignment(.center)
            .foregroundStyle(isOpaqueDisabled ? TrailColor.onSurface.opacity(Self.dimmedOpacity) : contentColor)
            .padding(.horizontal, TrailSpacing.space4)
            .padding(.vertical, TrailSpacing.space2)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .background {
                let container = Capsule().fill(isOpaqueDisabled ? TrailColor.surfaceContainerHigh : containerColor)
                if isRaised { container.buttonElevation() } else { container }
            }
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? Self.pressedOpacity : 1) : disabledOpacity)
    }

    private var isOpaqueDisabled: Bool { isRaised && !isEnabled }
    private var disabledOpacity: Double { isRaised ? 1 : Self.dimmedOpacity }

    private var containerColor: Color {
        switch kind {
        case .primary: return TrailColor.primary
        case .warning: return TrailColor.warning
        case .error: return TrailColor.error
        case .tonal: return TrailColor.secondaryContainer
        case .text: return .clear
        }
    }

    private var contentColor: Color {
        switch kind {
        case .primary: return TrailColor.onPrimary
        case .warning: return TrailColor.onWarning
        case .error: return TrailColor.onError
        case .tonal: return TrailColor.onSecondaryContainer
        case .text: return TrailColor.error
        }
    }
}

extension View {
    /// `elevation-1` of design/tokens.json, converted as Route's `panelElevation` is: SwiftUI's radius is about half a
    /// CSS blur, and a shadow has no spread.
    func buttonElevation() -> some View {
        shadow(color: TrailColor.scrim.opacity(0.15), radius: 1.5, x: 0, y: 1)
            .shadow(color: TrailColor.scrim.opacity(0.3), radius: 1, x: 0, y: 1)
    }

    /// `elevation-2`, converted the same way.
    func cardElevation() -> some View {
        shadow(color: TrailColor.scrim.opacity(0.15), radius: 3, x: 0, y: 2)
            .shadow(color: TrailColor.scrim.opacity(0.3), radius: 1, x: 0, y: 1)
    }
}

/// design/tracking/spec.md, tracking.stop-sheet and, without Save, tracking.stop-sheet-short.
struct StopSheet: View {
    let distanceMeters: Double
    let elapsedMillis: Int64
    let canSave: Bool
    let onSave: () -> Void
    let onResume: () -> Void
    let onDiscard: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// Of design/tracking/index.html: lower in landscape, so that all of the sheet fits.
    private var buttonHeight: CGFloat { verticalSizeClass == .compact ? 44 : 56 }
    private var format: MetricsFormat { MetricsFormat(locale: locale) }
    private var distance: String { format.distance(meters: distanceMeters) }
    private var time: String { format.elapsedTime(milliseconds: elapsedMillis) }
    /// The sheet is as high as its content; the first value only lasts until the content was measured. Content that is
    /// higher than the screen (large text) scrolls.
    @State private var contentHeight: CGFloat = 320

    static func minimumDistance(locale: Locale) -> String {
        MetricsFormat(locale: locale).distanceRoundedUp(meters: MIN_SAVEABLE_DISTANCE_METERS)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: TrailSpacing.space2) {
                Text("Stop tracking?", bundle: .module)
                    .font(TrailFont.titleLarge.weight(.medium))
                    .foregroundStyle(TrailColor.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Group {
                    Text("\(distance) · \(time)", bundle: .module)
                    if !canSave {
                        Text(
                            "Record at least \(Self.minimumDistance(locale: locale)) to save.",
                            bundle: .module
                        )
                    }
                }
                .font(TrailFont.bodyMedium)
                .foregroundStyle(TrailColor.onSurfaceVariant)
                if canSave {
                    Button(action: onSave) { Text("Save", bundle: .module) }
                        .buttonStyle(TrackingButtonStyle(kind: .primary, minHeight: buttonHeight))
                }
                Button(action: onResume) { Text("Resume", bundle: .module) }
                    .buttonStyle(TrackingButtonStyle(kind: .tonal, minHeight: buttonHeight))
                    // The screen under the sheet has a "Resume" too, when it is paused.
                    .accessibilityIdentifier("tracking.stopSheetResumeButton")
                Button(role: .destructive, action: onDiscard) { Text("Discard", bundle: .module) }
                    .buttonStyle(TrackingButtonStyle(kind: .text, minHeight: buttonHeight))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, TrailSpacing.space4)
            .padding(.vertical, TrailSpacing.space5)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(contentHeight)])
        // In landscape a sheet would else fill the screen.
        .presentationCompactAdaptation(horizontal: .automatic, vertical: .none)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(TrailRadius.radiusXl)
        .presentationBackground(TrailColor.surfaceContainer)
    }
}

extension View {
    /// The one alert of the Tracking screen, and of its stop sheet: SwiftUI may not present a second `.alert` while one
    /// is up. Its buttons give the answer and so remove the alert; the binding's setter does nothing, so one OK never
    /// removes two alerts.
    func trackingAlert(
        _ shown: TrackingAlert?,
        onAnswer: @escaping (TrackingAlert, TrackingAlertAnswer) -> Void
    ) -> some View {
        let title = shown == .discardQuestion
            ? Text("Discard this recording?", bundle: .module)
            : Text("Error", bundle: .module)
        return alert(title, isPresented: Binding(get: { shown != nil }, set: { _ in }), presenting: shown) { alert in
            if alert == .discardQuestion {
                Button(role: .destructive) { onAnswer(alert, .confirmed) } label: { Text("Discard", bundle: .module) }
                Button(role: .cancel) { onAnswer(alert, .closed) } label: { Text("Cancel", bundle: .module) }
            } else {
                Button { onAnswer(alert, .closed) } label: { Text("OK", bundle: .module) }
            }
        } message: { alert in
            switch alert {
            case .error(let message):
                Text(message)
            case .sessionNotSaved:
                Text("session_not_saved_message", bundle: .module)
            case .discardQuestion:
                Text("The recording will be deleted and cannot be recovered.", bundle: .module)
            }
        }
    }
}
