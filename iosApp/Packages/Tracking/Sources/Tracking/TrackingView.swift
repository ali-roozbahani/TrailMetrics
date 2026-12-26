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
    @StateObject private var mapViewMode: MapViewModeModel
    @Environment(\.dismiss) private var dismiss
    /// The finish card's sizes, from design/tracking/index.html.
    private static let finishButtonHeight: CGFloat = 50
    @ScaledMetric(relativeTo: .title3) private var finishTitleSize: CGFloat = 18

    // This view never holds a raw GMSMapView — TrackingMapView is the sole owner
    // (SwiftUI's own UIViewRepresentable-hosting lifetime, plus the `mapView`
    // parameter its own updateUIView already receives). A save requests a snapshot
    // by writing a new UUID here; TrackingMapView notices the change, takes the
    // snapshot itself, and reports the result back via `handleSnapshotReady`.
    @State private var snapshotRequestID: UUID?
    /// The errors over the stop sheet, the unsaved-session warning and the discard question, one after the other (see
    /// TrackingAlertQueue). The warning's OK marks it shown.
    @State private var alerts = TrackingAlertQueue()
    /// The error shown under the Back row until its OK. One that comes while the stop sheet covers the screen is an
    /// alert over the sheet instead (`alerts`).
    @State private var errorMessage: String?
    /// The edges in the global space from which the map's padding is made (`trackingMapPadding`).
    @State private var mapEdges: ClosedRange<CGFloat> = 0...0
    @State private var topMaxY: CGFloat = 0
    @State private var controlsMinY: CGFloat = 0
    /// False from a move of the map by hand until Re-center.
    @State private var isMapFollowing = true

    public init(
        activityType: ActivityType,
        plannedRoutePoints: [Coordinates],
        startPoint: Coordinates,
        savedSessionOffer: SavedSessionOfferModel,
        opensRestoredSession: Bool = false,
        notificationCenter: any NotificationCenterClient = UserNotificationCenterClient(),
        mapViewModeRepository: MapViewModeRepository = KoinHelper().mapViewModeRepository
    ) {
        _mapViewMode = StateObject(wrappedValue: MapViewModeModel(repository: mapViewModeRepository))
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
                camera: TrackingCameraRequest(
                    mode: mapViewMode.mode,
                    isModeRead: mapViewMode.isRead,
                    heading: viewModel.pathHeading.degrees,
                    location: viewModel.recordedPath.last ?? viewModel.startPoint,
                    isFollowing: isMapFollowing,
                    isSaving: viewModel.isSaveRunning,
                    padding: trackingMapPadding(mapEdges: mapEdges, topMaxY: topMaxY, controlsMinY: controlsMinY),
                    mapHeight: mapEdges.upperBound - mapEdges.lowerBound
                ),
                onMovedByHand: { isMapFollowing = false },
                snapshotRequestID: $snapshotRequestID,
                onSnapshotReady: handleSnapshotReady
            )
            // Measured inside `ignoresSafeArea`: outside it the frame ends at the safe areas.
            .onGeometryChange(for: ClosedRange<CGFloat>.self) { geometry in
                let frame = geometry.frame(in: .global)
                return frame.minY...frame.maxY
            } action: { mapEdges = $0 }
            .ignoresSafeArea()

            VStack(spacing: TrailSpacing.space2) {
                topArea
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { topMaxY = $0 }
                if let startFailure = viewModel.startFailure {
                    TrackingMessage(text: startFailure.startFailureMessage)
                }
                if let errorMessage {
                    TrackingMessage(text: errorMessage) { self.errorMessage = nil }
                }
                Spacer(minLength: 0)
                bottomArea
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { controlsMinY = $0 }
                    // An overlay: the controls' edge, and so the map's padding, stays as it is when it appears.
                    .overlay(alignment: .top) {
                        if !isMapFollowing {
                            RecenterButton { isMapFollowing = true }
                                .padding(.bottom, TrailSpacing.space2)
                                .frame(height: 0, alignment: .bottom)
                        }
                    }
            }
            .padding(.horizontal, TrailSpacing.space3)
            .padding(.bottom, TrailSpacing.space5)
            // The bottom margin is measured from the screen's edge, as on Android.
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .toolbar(.hidden, for: .navigationBar)
        // Without it the swipe from the left edge would leave a session that records.
        .navigationBarBackButtonHidden(true)
        .keepsScreenOn()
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
        .task { await mapViewMode.observe() }
        .task {
            for await event in viewModel.makeEventsStream() {
                handle(event)
            }
        }
    }

    private func handle(_ event: TrackingUiEvent) {
        switch event {
        case .showError(let error):
            if viewModel.isStopSheetOpen {
                alerts.enqueue(.error(error.message))
            } else {
                errorMessage = error.message
            }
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

    /// The metrics card, and under it the row of Back and the chip.
    private var topArea: some View {
        VStack(spacing: TrailSpacing.space2) {
            if viewModel.startFailure == nil, let metrics = viewModel.currentMetrics {
                MetricsDisplay(
                    metrics: metrics,
                    elapsedMillis: { viewModel.displayedElapsedMillis },
                    speed: viewModel.shownSpeed,
                    calories: viewModel.shownCalories
                )
            }
            ZStack(alignment: .top) {
                Group {
                    if viewModel.startFailure == nil, viewModel.isWaitingForFirstFix {
                        TrackingChip(text: Text("Finding your location…", bundle: .module))
                    } else if viewModel.isPaused {
                        TrackingChip(text: Text("Paused", bundle: .module))
                    }
                }
                // Clear of the round buttons on both sides.
                .padding(.horizontal, TrailSpacing.touchIOS + TrailSpacing.space2)
                HStack(spacing: 0) {
                    RoundMapButton(
                        face: .symbol("chevron.left"), label: Text("Back", bundle: .module), action: goBack
                    )
                    Spacer(minLength: 0)
                    if viewModel.startFailure == nil { mapViewButton }
                }
            }
        }
    }

    /// It names the view it switches to.
    private var mapViewButton: some View {
        let isTo3D = mapViewMode.otherMode == .threeD
        return RoundMapButton(
            face: .text(isTo3D ? Text("3D", bundle: .module) : Text("2D", bundle: .module)),
            label: isTo3D ? Text("Switch to 3D", bundle: .module) : Text("Switch to 2D", bundle: .module)
        ) {
            mapViewMode.onSwitchClicked { viewModel.emit(.showError(RouteUiErrorGeneral.shared)) }
        }
        // The map shows the picture's view meanwhile.
        .disabled(viewModel.isSaveRunning)
    }

    private func goBack() {
        if viewModel.canStop {
            viewModel.onStopClicked()
        } else {
            dismiss()
        }
    }

    private var bottomArea: some View {
        VStack(spacing: 0) {
            if viewModel.canFinish {
                finishCard
            } else {
                controlsRow
            }
        }
    }

    private var controlsRow: some View {
        TrackingRow(kind: .buttons) {
            if viewModel.startFailure != nil {
                controlButton(Text("Start", bundle: .module), systemImage: "play.fill", kind: .primary) {
                    viewModel.onStartClicked()
                }
                .disabled(!viewModel.canStart)
            }
            if viewModel.isPauseShown {
                controlButton(Text("Pause", bundle: .module), systemImage: "pause.fill", kind: .warning) {
                    viewModel.onPauseClicked()
                }
                .disabled(!viewModel.canPause)
            }
            if viewModel.canResume {
                controlButton(Text("Resume", bundle: .module), systemImage: "play.fill", kind: .primary) {
                    viewModel.onResumeClicked()
                }
            }
            if viewModel.canStop {
                controlButton(Text("Stop", bundle: .module), systemImage: "stop.fill", kind: .error) {
                    viewModel.onStopClicked()
                }
            }
        }
    }

    private func controlButton(
        _ title: Text, systemImage: String, kind: TrackingButtonStyle.Kind, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label { title } icon: { Image(systemName: systemImage) }
        }
        .buttonStyle(TrackingButtonStyle(kind: kind, isRaised: true))
    }

    /// design/tracking/spec.md, tracking.completed.
    private var finishCard: some View {
        VStack(spacing: TrailSpacing.space3) {
            Text("Route completed", bundle: .module)
                .font(.system(size: finishTitleSize, weight: .medium))
                .foregroundStyle(TrailColor.onSurface)
                .multilineTextAlignment(.center)
            TrackingRow(kind: .buttons) {
                if viewModel.canDiscardFinished {
                    // Asks first: the recording is deleted. Not while a Finish waits for its picture.
                    Button(role: .destructive) {
                        alerts.enqueue(.discardQuestion)
                    } label: {
                        Text("Discard", bundle: .module)
                    }
                    .buttonStyle(TrackingButtonStyle(kind: .text, minHeight: Self.finishButtonHeight))
                    .disabled(viewModel.isSaveRunning)
                }
                Button(action: save) { Text("Finish", bundle: .module) }
                    .buttonStyle(
                        TrackingButtonStyle(kind: .primary, minHeight: Self.finishButtonHeight, isRaised: true)
                    )
            }
        }
        .frame(maxWidth: .infinity)
        .padding(TrailSpacing.space4)
        .background {
            RoundedRectangle(cornerRadius: TrailRadius.radiusXl).fill(TrailColor.surfaceContainer).cardElevation()
        }
    }

    /// Save of the stop sheet and Finish of the finish card.
    private func save() {
        errorMessage = nil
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
