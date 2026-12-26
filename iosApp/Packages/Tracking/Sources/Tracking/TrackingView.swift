//
//  TrackingView.swift
//  Tracking
//

import DesignSystem
import SharedKit
import SwiftUI

public struct TrackingView: View {
    @StateObject private var viewModel: TrackingViewModel
    /// The one source of "the app is still reading the stored session". The view observes it so that recording
    /// starts when the read ends (`viewModel.onScreenShown()`); the view model reads it too.
    @ObservedObject private var savedSessionOffer: SavedSessionOfferModel
    @Environment(\.dismiss) private var dismiss

    // This view never holds a raw GMSMapView — TrackingMapView is the sole owner
    // (SwiftUI's own UIViewRepresentable-hosting lifetime, plus the `mapView`
    // parameter its own updateUIView already receives). A save requests a snapshot
    // by writing a new UUID here; TrackingMapView notices the change, takes the
    // snapshot itself, and reports the result back via `handleSnapshotReady`.
    @State private var snapshotRequestID: UUID?
    /// The errors, the unsaved-session warning and the discard question, shown one after the other (see
    /// TrackingAlertQueue). The warning's OK marks it shown.
    @State private var alerts = TrackingAlertQueue()

    public init(
        activityType: ActivityType,
        plannedRoutePoints: [Coordinates],
        startPoint: Coordinates,
        savedSessionOffer: SavedSessionOfferModel,
        opensRestoredSession: Bool = false,
        notificationCenter: any NotificationCenterClient = UserNotificationCenterClient()
    ) {
        self.savedSessionOffer = savedSessionOffer
        _viewModel = StateObject(wrappedValue: TrackingViewModel(
            activityType: activityType,
            plannedRoutePoints: plannedRoutePoints,
            startPoint: startPoint,
            storedSessionReadState: savedSessionOffer,
            opensRestoredSession: opensRestoredSession,
            notificationCenter: notificationCenter
        ))
    }

    public var body: some View {
        ZStack {
            TrackingMapView(
                startPoint: viewModel.startPoint,
                plannedRoutePoints: viewModel.plannedRoutePoints,
                traveledSegment: viewModel.routeProgress?.traveledSegment ?? [],
                recordedPath: viewModel.recordedPath,
                recordedLines: viewModel.recordedLines,
                currentLocation: viewModel.recordedPath.last,
                snapshotRequestID: $snapshotRequestID,
                onSnapshotReady: handleSnapshotReady
            )
            .ignoresSafeArea()

            VStack {
                if let startFailure = viewModel.startFailure {
                    StartFailureMessage(text: startFailure.startFailureMessage)
                        .padding(.horizontal, TrailSpacing.space3)
                }
                Spacer()
                VStack(spacing: 16) {
                    if viewModel.startFailure == nil, let metrics = viewModel.currentMetrics {
                        MetricsDisplay(
                            metrics: metrics,
                            elapsedMillis: { viewModel.displayedElapsedMillis },
                            speed: viewModel.shownSpeed,
                            calories: viewModel.shownCalories
                        )
                    }
                    if viewModel.startFailure == nil, viewModel.isWaitingForFirstFix {
                        FindingLocationChip()
                    }

                    if viewModel.canFinish {
                        finishCard
                    } else {
                        controlsRow
                    }
                }
                .padding()
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    if viewModel.canStop {
                        viewModel.onStopClicked()
                    } else {
                        dismiss()
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .foregroundStyle(TrailColor.onSurface)
                }
                .accessibilityLabel(Text("Back", bundle: .module))
            }
        }
        .trackingAlert(alerts.alertOnScreen(isSheetRequested: viewModel.isStopSheetOpen), onAnswer: handleAnswer)
        .sheet(
            isPresented: Binding(
                get: { viewModel.isStopSheetOpen },
                set: { isPresented in
                    if !isPresented { viewModel.onStopSheetClosed() }
                }
            ),
            onDismiss: { alerts.sheetWentAway() },
            content: { stopSheet }
        )
        .onChange(of: savedSessionOffer.isRestoring, initial: true) { viewModel.onScreenShown() }
        .task {
            for await event in viewModel.makeEventsStream() {
                handle(event)
            }
        }
    }

    private func handle(_ event: TrackingUiEvent) {
        switch event {
        case .showError(let error):
            alerts.enqueue(.error(error.message))
        case .sessionNotSaved:
            alerts.enqueue(.sessionNotSaved)
        case .dismissed:
            dismiss()
        }
    }

    private func handleAnswer(_ alert: TrackingAlert, _ answer: TrackingAlertAnswer) {
        guard alerts.dismiss(alert) else { return }
        switch alert {
        case .error:
            break
        case .sessionNotSaved:
            viewModel.onSessionNotSavedShown()
        case .discardQuestion:
            guard answer == .confirmed else { return }
            let leaves = viewModel.isStopSheetOpen ? viewModel.onDiscardClicked() : viewModel.onDiscardFinishedClicked()
            if leaves { dismiss() }
        }
    }

    private var stopSheet: some View {
        StopSheet(
            distanceMeters: viewModel.currentMetrics?.distanceMeters ?? 0,
            elapsedMillis: viewModel.currentMetrics?.elapsedMillis ?? 0,
            canSave: viewModel.canSaveStoppedSession,
            onSave: save,
            onResume: { viewModel.onResumeClicked() },
            onDiscard: { alerts.enqueue(.discardQuestion) }
        )
        .disabled(viewModel.isStopSheetBusy)
        .interactiveDismissDisabled(viewModel.isStopSheetBusy)
        .onAppear { alerts.sheetAppeared() }
        .trackingAlert(alerts.alertOnSheet(isSheetRequested: viewModel.isStopSheetOpen), onAnswer: handleAnswer)
    }

    private var controlsRow: some View {
        HStack(spacing: 12) {
            if viewModel.startFailure != nil {
                Button {
                    viewModel.onStartClicked()
                } label: {
                    Label { Text("Start", bundle: .module) } icon: { Image(systemName: "play.fill") }
                        .foregroundStyle(TrailColor.onPrimary)
                }
                .buttonStyle(.borderedProminent)
                .tint(TrailColor.primary)
                .disabled(!viewModel.canStart)
            }
            if viewModel.isPauseShown {
                Button {
                    viewModel.onPauseClicked()
                } label: {
                    Label { Text("Pause", bundle: .module) } icon: { Image(systemName: "pause.fill") }
                        .foregroundStyle(TrailColor.onWarning)
                }
                .buttonStyle(.borderedProminent)
                .tint(TrailColor.warning)
                .disabled(!viewModel.canPause)
            }
            if viewModel.canResume {
                Button {
                    viewModel.onResumeClicked()
                } label: {
                    Label { Text("Resume", bundle: .module) } icon: { Image(systemName: "play.fill") }
                        .foregroundStyle(TrailColor.onPrimary)
                }
                .buttonStyle(.borderedProminent)
                .tint(TrailColor.primary)
            }
            if viewModel.canStop {
                Button {
                    viewModel.onStopClicked()
                } label: {
                    Label { Text("Stop", bundle: .module) } icon: { Image(systemName: "stop.fill") }
                        .foregroundStyle(TrailColor.onError)
                }
                .buttonStyle(.borderedProminent)
                .tint(TrailColor.error)
            }
        }
    }

    private var finishCard: some View {
        VStack(spacing: 12) {
            Text("Route completed!", bundle: .module)
                .font(.title3.weight(.semibold))
                .foregroundStyle(TrailColor.onSurface)
            HStack(spacing: 12) {
                if viewModel.canDiscardFinished {
                    // Asks first: the recording is deleted. Not while a Finish waits for its picture.
                    Button(role: .destructive) {
                        alerts.enqueue(.discardQuestion)
                    } label: {
                        Label { Text("Discard", bundle: .module) } icon: { Image(systemName: "trash") }
                    }
                    .buttonStyle(.bordered)
                    .tint(TrailColor.error)
                    .disabled(viewModel.isSaveRunning)
                }
                Button {
                    save()
                } label: {
                    Label { Text("Finish", bundle: .module) } icon: { Image(systemName: "checkmark") }
                        .foregroundStyle(TrailColor.onPrimary)
                }
                .buttonStyle(.borderedProminent)
                .tint(TrailColor.primary)
            }
        }
        .padding()
        .background(TrailColor.surfaceContainer, in: RoundedRectangle(cornerRadius: 16))
    }

    /// Save of the stop sheet and Finish of the finish card.
    private func save() {
        viewModel.onSaveClicked(requestPicture: { snapshotRequestID = UUID() }, onSaved: { dismiss() })
    }

    private func handleSnapshotReady(_ snapshotFilePath: String?) {
        viewModel.onFinishClicked(snapshotFilePath: snapshotFilePath) {
            dismiss()
        }
    }
}

private extension View {
    /// The one alert of this view: SwiftUI may not present a second `.alert` while one is up. Its buttons give the
    /// answer and so remove the alert; the binding's setter does nothing, so one OK never removes two alerts.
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

/// design/tracking/spec.md, tracking.stop-sheet and, without Save, tracking.stop-sheet-short.
private struct StopSheet: View {
    let distanceMeters: Double
    let elapsedMillis: Int64
    let canSave: Bool
    let onSave: () -> Void
    let onResume: () -> Void
    let onDiscard: () -> Void

    @Environment(\.locale) private var locale
    private var format: MetricsFormat { MetricsFormat(locale: locale) }
    private var distance: String { format.distance(meters: distanceMeters) }
    private var time: String { format.elapsedTime(milliseconds: elapsedMillis) }
    /// The sheet is as high as its content; the first value only lasts until the content was measured. Content that is
    /// higher than the screen (large text) scrolls.
    @State private var contentHeight: CGFloat = 320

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
                            "Record at least \(format.distance(meters: MIN_SAVEABLE_DISTANCE_METERS)) to save.",
                            bundle: .module
                        )
                    }
                }
                .font(TrailFont.bodyMedium)
                .foregroundStyle(TrailColor.onSurfaceVariant)
                if canSave {
                    Button(action: onSave) { Text("Save", bundle: .module) }
                        .buttonStyle(StopSheetButtonStyle(kind: .primary))
                }
                Button(action: onResume) { Text("Resume", bundle: .module) }
                    .buttonStyle(StopSheetButtonStyle(kind: .tonal))
                    // The screen under the sheet has a "Resume" too, when it is paused.
                    .accessibilityIdentifier("tracking.stopSheetResumeButton")
                Button(role: .destructive, action: onDiscard) { Text("Discard", bundle: .module) }
                    .buttonStyle(StopSheetButtonStyle(kind: .text))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, TrailSpacing.space4)
            .padding(.vertical, TrailSpacing.space5)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(contentHeight)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(TrailRadius.radiusXl)
        .presentationBackground(TrailColor.surfaceContainer)
    }
}

/// A button of the stop sheet: `radius-full`, 56 pt high (it grows with the text), the full width.
private struct StopSheetButtonStyle: ButtonStyle {
    enum Kind { case primary, tonal, text }

    private static let minHeight: CGFloat = 56
    private static let dimmedOpacity = 0.38
    private static let pressedOpacity = 0.8

    @Environment(\.isEnabled) private var isEnabled
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TrailFont.titleMedium)
            .foregroundStyle(contentColor)
            .padding(.horizontal, TrailSpacing.space4)
            .padding(.vertical, TrailSpacing.space2)
            .frame(maxWidth: .infinity, minHeight: Self.minHeight)
            .background(containerColor, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? Self.pressedOpacity : 1) : Self.dimmedOpacity)
    }

    private var containerColor: Color {
        switch kind {
        case .primary: return TrailColor.primary
        case .tonal: return TrailColor.secondaryContainer
        case .text: return .clear
        }
    }

    private var contentColor: Color {
        switch kind {
        case .primary: return TrailColor.onPrimary
        case .tonal: return TrailColor.onSecondaryContainer
        case .text: return TrailColor.error
        }
    }
}
