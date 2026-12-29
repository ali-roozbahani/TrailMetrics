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
    @State private var compass: CompassHeading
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
    /// The frames in the global space from which the map's padding is made.
    @State private var mapFrame = CGRect.zero
    @State private var topMaxY: CGFloat = 0
    @State private var bottomFrame = CGRect.zero
    /// The deeper of the two side safe areas: in landscape the Dynamic Island is in one of them.
    @State private var sideSafeArea: CGFloat = 0
    /// Compact only on an iPhone held sideways.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var isLandscape: Bool { verticalSizeClass == .compact }
    /// False from a move of the map by hand until Re-center.
    @State private var isMapFollowing = true

    public init(
        activityType: ActivityType,
        plannedRoutePoints: [Coordinates],
        startPoint: Coordinates,
        savedSessionOffer: SavedSessionOfferModel,
        opensRestoredSession: Bool = false,
        notificationCenter: any NotificationCenterClient = UserNotificationCenterClient(),
        mapViewModeRepository: MapViewModeRepository = KoinHelper().mapViewModeRepository,
        compassRepository: CompassRepository = KoinHelper().compassRepository
    ) {
        _compass = State(wrappedValue: CompassHeading(repository: compassRepository))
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
                recordedLines: viewModel.drawnPath.lines,
                camera: cameraRequest,
                compass: compass,
                onMovedByHand: { isMapFollowing = false },
                snapshotRequestID: $snapshotRequestID,
                onSnapshotReady: handleSnapshotReady
            )
            // Measured inside `ignoresSafeArea`: outside it the frame ends at the safe areas.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { mapFrame = $0 }
            .ignoresSafeArea()

            if isLandscape { landscapeArea } else { portraitArea }
        }
        .onGeometryChange(for: CGFloat.self) { geometry in
            max(geometry.safeAreaInsets.leading, geometry.safeAreaInsets.trailing)
        } action: { sideSafeArea = $0 }
        .turnsWithThePhone()
        .toolbar(.hidden, for: .navigationBar)
        // Without it the swipe from the left edge would leave a session that records.
        .navigationBarBackButtonHidden(true)
        .keepsScreenOn()
        .observesCompass(compass, in: mapViewMode.mode, near: cameraRequest.location.coordinates)
        .fitsAlertTextInLandscape(isAlertShown: alerts.current != nil)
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

    private var cameraRequest: TrackingCameraRequest {
        TrackingCameraRequest(
            mode: mapViewMode.mode,
            isModeRead: mapViewMode.isRead,
            location: DrawnLocation(viewModel.drawnPath, startPoint: viewModel.startPoint),
            isFollowing: isMapFollowing,
            isSaving: viewModel.isSaveRunning,
            isRecording: viewModel.isRecording,
            padding: isLandscape
                ? landscapeMapPadding(map: mapFrame, topMaxY: topMaxY, bottomArea: bottomFrame, safeArea: sideSafeArea)
                : trackingMapPadding(
                    mapEdges: mapFrame.minY...mapFrame.maxY, topMaxY: topMaxY, controlsMinY: bottomFrame.minY
                ),
            mapHeight: mapFrame.height,
            coveredBottom: coveredMapBottom(map: mapFrame, bottomArea: bottomFrame)
        )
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

    @ViewBuilder private var metricsCard: some View {
        if viewModel.startFailure == nil, let metrics = viewModel.currentMetrics {
            MetricsDisplay(
                metrics: metrics,
                elapsedMillis: { viewModel.displayedElapsedMillis },
                speed: viewModel.shownSpeed,
                calories: viewModel.shownCalories
            )
        }
    }

    @ViewBuilder private var chip: some View {
        if viewModel.startFailure == nil, viewModel.isWaitingForFirstFix {
            TrackingChip(text: Text("Finding your location…", bundle: .module))
        } else if viewModel.isPaused {
            TrackingChip(text: Text("Paused", bundle: .module))
        }
    }

    private var roundButtons: some View {
        HStack(spacing: 0) {
            RoundMapButton(face: .symbol("chevron.left"), label: Text("Back", bundle: .module), action: goBack)
            Spacer(minLength: 0)
            if viewModel.startFailure == nil { mapViewButton }
        }
    }

    @ViewBuilder private var messages: some View {
        if let startFailure = viewModel.startFailure {
            TrackingMessage(text: startFailure.startFailureMessage)
        }
        if let errorMessage {
            TrackingMessage(text: errorMessage) { self.errorMessage = nil }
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

    /// The controls or the finish card, with Re-center above it, `recenterInset` from its right end.
    private func bottomArea(recenterInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            if viewModel.canFinish {
                finishCard
            } else {
                controlsRow
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bottomFrame = $0 }
        // An overlay: the controls' edge, and so the map's padding, stays as it is when it appears.
        .overlay(alignment: .top) {
            if !isMapFollowing {
                RecenterButton { isMapFollowing = true }
                    .padding(.trailing, recenterInset)
                    .padding(.bottom, TrailSpacing.space2)
                    .frame(height: 0, alignment: .bottom)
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

// The two layouts. The map is outside them, so a turn of the phone builds the controls again and not the map.
private extension TrackingView {
    var portraitArea: some View {
        VStack(spacing: TrailSpacing.space2) {
            VStack(spacing: TrailSpacing.space2) {
                metricsCard
                ZStack(alignment: .top) {
                    // Clear of the round buttons on both sides.
                    chip.padding(.horizontal, TrailSpacing.touchIOS + TrailSpacing.space2)
                    roundButtons
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { topMaxY = $0 }
            messages
            Spacer(minLength: 0)
            bottomArea(recenterInset: 0)
        }
        .padding(.horizontal, TrailSpacing.space3)
        .padding(.bottom, TrailSpacing.space5)
        // The bottom margin is measured from the screen's edge, as on Android.
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// The margins are measured from the screen's edges; what reaches the Dynamic Island's place keeps clear of it.
    var landscapeArea: some View {
        let isFinished = viewModel.canFinish
        let insets = isFinished ? (controls: 0, recenter: 0) : TrackingLandscape.controlsInsets(
            controlsHeight: bottomFrame.height, screenHeight: mapFrame.height, safeArea: sideSafeArea
        )
        return ZStack(alignment: .top) {
            VStack(spacing: TrailSpacing.space2) {
                // Level with the round buttons, whose height is there without a card too.
                ZStack(alignment: .top) {
                    Color.clear.frame(height: TrailSpacing.touchIOS).allowsHitTesting(false)
                    metricsCard
                }
                .frame(maxWidth: TrackingLandscape.maxCardWidth)
                .padding(.horizontal, TrailSpacing.touchIOS + TrailSpacing.space2)
                // Without the chip, which comes and goes: a pause must not move the map.
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { topMaxY = $0 }
                chip
                // Its height varies with the text, so it always keeps clear of the Dynamic Island.
                messages
                    .frame(maxWidth: TrackingLandscape.maxCardWidth)
                    .padding(.leading, max(0, sideSafeArea - TrackingLandscape.edgeMargin))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // An error covers the controls rather than being covered, when large text leaves no room for both.
            .zIndex(1)
            roundButtons
            bottomArea(recenterInset: insets.recenter)
                .frame(maxWidth: isFinished ? TrackingLandscape.maxCardWidth : TrackingLandscape.maxControlsWidth)
                .padding(.trailing, insets.controls)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isFinished ? .bottom : .bottomTrailing)
        }
        .padding(.horizontal, TrackingLandscape.edgeMargin)
        .padding(.top, TrackingLandscape.topMargin)
        .padding(.bottom, TrackingLandscape.edgeMargin)
        .ignoresSafeArea()
        // The height of an iPhone held sideways has no room for the card, the chip and the controls in a larger text.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}
