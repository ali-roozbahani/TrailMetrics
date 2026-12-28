//
//  TrackingViewModel.swift
//  Tracking
//

import Foundation
import SharedKit

@MainActor
public class TrackingViewModel: ObservableObject {
    @Published public private(set) var trackingState: TrackingState = TrackingStateIdle.shared {
        didSet {
            recordedLines = trackingState.sessionMetrics()?.pathLines(previous: recordedLines) ?? []
            pathHeading.follow(recordedPath)
        }
    }
    /// The direction of travel along `recordedPath`, for the 3D view.
    private(set) var pathHeading = PathHeading()
    /// The lines the map draws (`domain`'s `pathLines`): each state reuses the lines of the one before, so an unchanged
    /// line is the same instance and a fix gives the map one line to redraw (`tm-robustness` P4).
    @Published public private(set) var recordedLines: [PathLine] = []
    /// The time the metrics panel shows, computed when read (`domain`'s `displayedElapsedMillis` at the monotonic
    /// clock's now): while Tracking it moves between location events. Not published: `MetricsDisplay` reads it
    /// once a second while it is on screen (a `TimelineView`), so nothing ticks for a hidden screen or in the
    /// background, and a tick re-renders the metrics panel only. Display only; the Live Activity gets the
    /// recorded `elapsedMillis` (its own timer ticks).
    public var displayedElapsedMillis: Int64 {
        trackingState.displayedElapsedMillis(nowElapsedRealtimeMillis: clock.elapsedRealtimeMillis())
    }
    @Published public private(set) var calories: Double?
    /// How far along the planned route the session is, as the manager reports it (nil before the first fix
    /// and without a plan). The route's end is the manager's rule: it ends the session itself.
    @Published public private(set) var routeProgress: RouteProgress?
    /// The Stop the user has not answered yet, as the manager holds it; the stop sheet is shown exactly while it is set
    /// (`TrackingViewModel+StopSheet.swift`).
    @Published public private(set) var stopRequest: StopRequest?
    /// Set when the session is discarded from the stop sheet: the screen is on its way out.
    @Published public internal(set) var isDiscarding = false
    /// Why the last start came to nothing, from the moment its empty session is ended until the next Start: the screen
    /// shows Back, this error and Start (`TrackingViewModel+Start.swift`).
    @Published public internal(set) var startFailure: RouteUiError?
    /// The screen has used up its one start without a tap, also when it started nothing because a session was held.
    var isAutomaticStartUsed = false

    public let activityType: ActivityType
    /// Opened for the session the app offered (`SavedSessionOfferModel`), not with Start: such a screen starts no
    /// recording by itself.
    let opensRestoredSession: Bool
    public let plannedRoutePoints: [Coordinates]
    public let startPoint: Coordinates

    private let events = TrackingEventChannel()

    /// The one source of "the app is still reading the stored session" (`isRestoring`): `canStart`, `onStartClicked()`
    /// and `onScreenShown()` read it here, nothing is copied, so a caller cannot skip the gate.
    let storedSessionReadState: any StoredSessionReadState
    let trackingSessionManager: TrackingSessionManager
    private let userProfileRepository: UserProfileRepository
    private let trackingMetricsUseCase: TrackingMetricsUseCase
    let saveActivityUseCase: SaveActivityUseCase
    let clock: Clock
    private let notificationCenter: any NotificationCenterClient
    let getCurrentLocationUseCase: GetCurrentLocationUseCase
    var refusedPermissionWatch: Task<Void, Never>?

    private(set) var loadedUserProfile: UserProfile?
    /// True while the load started in `init` runs; a Save or Finish in that time does nothing.
    private(set) var isLoadingUserProfile = false
    /// Set before a save starts and kept after it succeeded, so a repeated Save or Finish neither saves twice nor calls
    /// `onSaved` twice; cleared when the save fails (retry). Published: `canDiscardFinished`, `isStopSheetBusy`.
    @Published var isSessionSaved = false
    /// Set from the tap on Save or Finish until the map delivered its picture (`TrackingViewModel+Save.swift`).
    @Published var isTakingPicture = false
    /// The picture of a save that failed, for the retry; its file is removed when it is not used any more.
    var pictureForRetry: String?
    /// Set while the discard of a Finished session runs (`onDiscardFinishedClicked`), so it runs once.
    @Published private(set) var isDiscardingFinished = false
    func markDiscardingFinished(_ isRunning: Bool) { isDiscardingFinished = isRunning }

    // Kotlin's `trackingScope` runs on `Dispatchers.Default`, so `for await` can resume off the main actor
    // despite @MainActor. The tasks are stored so `deinit` cancels them together.
    private var observationTasks: [Task<Void, Never>] = []
    private var stateObservation: Task<Void, Never>?
    private var stopRequestObservation: Task<Void, Never>?
    /// What the two observations were sent last (`syncWithManager`).
    private var observedState: TrackingState?
    private var observedStopRequest: StopRequest?

    private var liveActivityController: TrackingLiveActivityController?
    /// Set when the Live Activity of the session was ended (by Save, by Discard or by the observed Finished state),
    /// so it ends once; cleared when a session starts or resumes.
    private var isLiveActivityEnded = false

    /// The controls the user may use now. The rules are `domain`'s (`availableControls`, the same ones
    /// Android asks); this only reads them.
    var controls: TrackingControls {
        trackingState.availableControls(isRestoring: storedSessionReadState.isRestoring)
    }

    /// Not on a screen that leaves: its session is saved or discarded, so the manager is Idle again.
    public var canStart: Bool { controls.canStart && !isSessionSaved && !isDiscarding }

    /// Not while the first fix is waited for: Pause is then shown disabled (`isPauseShown`).
    public var canPause: Bool { controls.canPause && !isWaitingForFirstFix }

    /// A Finished session waits to be saved: the route's end, or a restored one. Not while a session is discarded:
    /// the manager's `discard()` passes through Finished on its way to Idle.
    public var canFinish: Bool {
        controls.canSave && !isDiscarding && !isDiscardingFinished && startFailure == nil
    }

    /// What the metrics panel shows, from the shared `TrackingMetricsUseCase` (the same one Android uses).
    private var metricsSummary: TrackingMetricsSummary {
        trackingMetricsUseCase.invoke(
            state: trackingState,
            activityType: activityType,
            weightKg: loadedUserProfile.map { KotlinDouble(value: $0.weightKg) }
        )
    }

    /// The numbers the metrics panel shows: in every state that has a session, Finished included, so the panel
    /// stays above the Finish card at the route's end and after a restore of a Finished session (as on Android).
    public var currentMetrics: TrackingMetrics? { metricsSummary.metrics }

    public convenience init(
        activityType: ActivityType,
        plannedRoutePoints: [Coordinates],
        startPoint: Coordinates,
        storedSessionReadState: any StoredSessionReadState,
        opensRestoredSession: Bool = false,
        trackingSessionManager: TrackingSessionManager = KoinHelper().trackingSessionManager(),
        userProfileRepository: UserProfileRepository = KoinHelper().userProfileRepository(),
        trackingMetricsUseCase: TrackingMetricsUseCase = KoinHelper().trackingMetricsUseCase(),
        saveActivityUseCase: SaveActivityUseCase = KoinHelper().saveActivityUseCase(),
        getCurrentLocationUseCase: GetCurrentLocationUseCase = KoinHelper().getCurrentLocationUseCase(),
        clock: Clock = KoinHelper().clock(),
        notificationCenter: any NotificationCenterClient = UserNotificationCenterClient()
    ) {
        self.init(
            activityType: activityType,
            plannedRoutePoints: plannedRoutePoints,
            startPoint: startPoint,
            storedSessionReadState: storedSessionReadState,
            opensRestoredSession: opensRestoredSession,
            trackingSessionManager: trackingSessionManager,
            userProfileRepository: userProfileRepository,
            trackingMetricsUseCase: trackingMetricsUseCase,
            saveActivityUseCase: saveActivityUseCase,
            getCurrentLocationUseCase: getCurrentLocationUseCase,
            clock: clock,
            liveActivityClient: ActivityKitLiveActivityClient(),
            notificationCenter: notificationCenter
        )
    }

    /// The designated init: the Live Activity client is internal (its protocol is), so a test passes a fake.
    init(
        activityType: ActivityType,
        plannedRoutePoints: [Coordinates],
        startPoint: Coordinates,
        storedSessionReadState: any StoredSessionReadState,
        opensRestoredSession: Bool = false,
        trackingSessionManager: TrackingSessionManager,
        userProfileRepository: UserProfileRepository,
        trackingMetricsUseCase: TrackingMetricsUseCase,
        saveActivityUseCase: SaveActivityUseCase,
        getCurrentLocationUseCase: GetCurrentLocationUseCase,
        clock: Clock,
        liveActivityClient: LiveActivityClient,
        notificationCenter: any NotificationCenterClient = UserNotificationCenterClient()
    ) {
        self.activityType = activityType
        self.plannedRoutePoints = plannedRoutePoints
        self.startPoint = startPoint
        self.storedSessionReadState = storedSessionReadState
        self.opensRestoredSession = opensRestoredSession
        self.trackingSessionManager = trackingSessionManager
        self.userProfileRepository = userProfileRepository
        self.trackingMetricsUseCase = trackingMetricsUseCase
        self.saveActivityUseCase = saveActivityUseCase
        self.getCurrentLocationUseCase = getCurrentLocationUseCase
        self.clock = clock
        self.notificationCenter = notificationCenter

        loadUserProfile()
        observeTrackingState()
        observeStopRequest()
        observeRouteProgress()
        observeLocationIssues()
        let showSaveWarning: @MainActor () -> Void = { [weak self] in self?.emit(.sessionNotSaved) }
        observationTasks.append(observeUnsavedSessionWarning(of: trackingSessionManager, onRaised: showSaveWarning))

        liveActivityController = TrackingLiveActivityController(client: liveActivityClient)
    }

    public func makeEventsStream() -> AsyncStream<TrackingUiEvent> {
        let isRaised = trackingSessionManager.unsavedSessionWarning.isRaised.value.boolValue
        return events.makeStream(isSessionNotSavedRaised: isRaised)
    }

    func emit(_ event: TrackingUiEvent) {
        events.emit(event)
    }

    private func loadUserProfile() {
        isLoadingUserProfile = true
        Task {
            defer { isLoadingUserProfile = false }
            do {
                loadedUserProfile = try await userProfileRepository.getUserProfile()
                recomputeCalories()
            } catch {
                // Without a profile there are no calories; Finish reads the profile again.
                emit(.showError(RouteUiErrorGeneral.shared))
            }
        }
    }

    private func observeTrackingState() {
        stateObservation?.cancel()
        stateObservation = Task { [weak self] in
            guard let flow = self?.trackingSessionManager.currentState else { return }
            for await state in flow {
                guard let self else { return }
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    self.observedState = state
                    self.syncWithManager()
                }
            }
        }
    }

    private func observeStopRequest() {
        stopRequestObservation?.cancel()
        stopRequestObservation = Task { [weak self] in
            guard let flow = self?.trackingSessionManager.stopRequest else { return }
            for await request in flow {
                guard let self else { return }
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    self.observedStopRequest = request
                    self.syncWithManager()
                }
            }
        }
    }

    /// Takes over the manager's state and stop request as they are now, both in one turn, so the stop sheet is never
    /// drawn over a state that is not its Paused one. The observations call it instead of using the value they were
    /// sent: an intent (`onStopClicked`) reads ahead of them, and an older value must not come after that.
    ///
    /// A `StateFlow` sends nothing when it is back at the value it sent last, so a value read ahead of its observation
    /// could stay here for good. A new observation starts with the value of that moment, whatever it is.
    func syncWithManager() {
        let state = trackingSessionManager.currentState.value
        let request = trackingSessionManager.stopRequest.value
        adopt(state)
        if request != stopRequest { stopRequest = request }
        if !(state as AnyObject).isEqual(observedState) { observeTrackingState() }
        if request != observedStopRequest { observeStopRequest() }
    }

    private func adopt(_ state: TrackingState) {
        trackingState = state
        recomputeCalories()
        if let metrics = currentMetrics {
            liveActivityController?.update(
                distanceMeters: metrics.distanceMeters,
                elapsedMillis: metrics.elapsedMillis,
                currentSpeedMetersPerSecond: metrics.currentSpeedMetersPerSecond.map { Double(truncating: $0) },
                isPaused: isPaused,
                isWaitingForFirstFix: isWaitingForFirstFix
            )
        }
        // The manager finished the session by itself (the route's end).
        if case .finished = onEnum(of: state) { endLiveActivity() }
    }

    private func observeRouteProgress() {
        observationTasks.append(Task { [weak self] in
            guard let flow = self?.trackingSessionManager.routeProgress else { return }
            for await progress in flow {
                guard let self else { return }
                await MainActor.run {
                    self.routeProgress = progress
                }
            }
        })
    }

    private func observeLocationIssues() {
        observationTasks.append(Task { [weak self] in
            guard let flow = self?.trackingSessionManager.locationIssues else { return }
            for await issue in flow {
                guard let self else { return }
                await MainActor.run {
                    self.onLocationIssue(issue)
                }
            }
        })
    }

    /// The View showed `.sessionNotSaved`: the warning is not offered again for this session.
    public func onSessionNotSavedShown() {
        trackingSessionManager.unsavedSessionWarning.markShown()
    }

    deinit {
        observationTasks.forEach { $0.cancel() }
        stateObservation?.cancel()
        stopRequestObservation?.cancel()
        refusedPermissionWatch?.cancel()
        // The screen is gone, so no retry comes. File access: off the main actor.
        if let pictureForRetry {
            Task.detached { discardSnapshotFile(atPath: pictureForRetry) }
        }
    }

    private func recomputeCalories() {
        calories = metricsSummary.calories?.doubleValue
    }

    /// Start of a screen whose recording could not start, and what `onScreenShown()` does without a tap.
    public func onStartClicked() {
        guard canStart else { return }
        startFailure = nil
        isLiveActivityEnded = false
        trackingSessionManager.start(
            startPoint: startPoint,
            activityType: activityType,
            plannedRoute: plannedRoutePoints
        )
        liveActivityController?.start(activityType: activityType.liveActivityKey, isWaitingForFirstFix: true)
        syncWithManager()
        watchForRefusedPermission()
        // Only a session on a planned route can end by itself and post the notification: ask for the permission in
        // that context, not at launch.
        if !plannedRoutePoints.isEmpty {
            Task { await notificationCenter.requestAuthorizationIfNotDetermined() }
        }
    }

    public func onPauseClicked() {
        trackingSessionManager.pause()
    }

    /// Resume of the controls and of the stop sheet, whose request the manager's `resume()` closes. Does nothing while
    /// the session is saved or discarded: it must not change under a save.
    public func onResumeClicked() {
        guard !isStopSheetBusy else { return }
        // The session goes on: a picture of it so far is no longer its picture.
        dropPictureForRetry()
        trackingSessionManager.resume()
        isLiveActivityEnded = false
        // A session restored after the app was terminated may have no Live Activity (the swipe-kill ends it), and none
        // starts before the user resumes. In a live session one exists and `start` does nothing.
        liveActivityController?.start(
            activityType: activityType.liveActivityKey,
            isWaitingForFirstFix: trackingSessionManager.currentState.value.isWaitingForFirstFix()
        )
        syncWithManager()
    }

    /// Ends the Live Activity with the totals of the current state, once per session.
    func endLiveActivity() {
        guard !isLiveActivityEnded else { return }
        isLiveActivityEnded = true
        let finalMetrics = currentMetrics
        liveActivityController?.end(
            distanceMeters: finalMetrics?.distanceMeters ?? 0,
            elapsedMillis: finalMetrics?.elapsedMillis ?? 0,
            currentSpeedMetersPerSecond: finalMetrics?.currentSpeedMetersPerSecond.map { Double(truncating: $0) }
        )
    }

    /// The manager's `discard()`: it ends the session and clears the stored one, and the clear runs
    /// non-cancellable (the caller, a screen that is left, is often gone by then), as on Android. The manager
    /// logs a failing store and discards in memory; what reaches here is anything else it throws.
    func clearStoredSession() async {
        do {
            try await trackingSessionManager.discard()
        } catch {
            emit(.showError(RouteUiErrorGeneral.shared))
        }
    }

    func readUserProfileAgain() async throws -> UserProfile? {
        let userProfile = try await userProfileRepository.getUserProfile()
        loadedUserProfile = userProfile
        recomputeCalories()
        return userProfile
    }
}
