//
//  TrackingSubject.swift
//  TrackingTests
//

import SharedKit
import TestSupport
@testable import Tracking

/// A TrackingViewModel wired to a real TrackingSessionManager, CalorieCalculator and
/// SaveActivityUseCase, plus the fakes a test inspects.
@MainActor
struct TrackingSubject {
    let viewModel: TrackingViewModel
    /// The manager's source of fixes, unless `changingLocationRepository` replaced it.
    let locationRepository: FakeLocationRepository
    let serviceLauncher: FakeTrackingServiceLauncher
    let userProfileRepository: FakeUserProfileRepository
    let activityHistoryRepository: FakeActivityHistoryRepository
    /// The ViewModel's and SaveActivityUseCase's clock (startedAt / endedAt).
    let clock: FakeClock
    let sessionStore: FakeTrackingSessionStore
    let trackingSessionManager: TrackingSessionManager
    /// On the manager's source of fixes, as in the app.
    let getCurrentLocationUseCase: GetCurrentLocationUseCase
    /// The ViewModel's source of `isRestoring`; false unless the subject is made with `isRestoring: true`.
    let savedSessionOffer: SavedSessionOfferModel
    /// The ViewModel's Live Activity: what the controller sends is read here, ActivityKit is not touched.
    let liveActivityClient: FakeLiveActivityClient
    /// Who updates the Live Activity: the ViewModel's screen is registered here.
    let liveActivityOwner: LiveActivityOwner
    /// The ViewModel's notification center: the system's is never reached.
    let notificationCenter: FakeNotificationCenterClient

    /// - Parameters:
    ///   - scope: the TrackingSessionManager's scope; the caller cancels it when the test ends.
    ///   - updates: what each location collection (Start, Resume) emits.
    ///   - clockMillis: the fixed time `clock` reports until a test changes it.
    ///   - sessionStore: the store behind the TrackingSessionManager.
    ///   - userProfileRepository: replaces the one built from `profile` and `isProfileStorageFailing`.
    ///   - isRestoring: whether the stored session is still being read (the model starts restoring).
    ///   - opensRestoredSession: whether the screen is opened for an offered session, not with Start.
    ///   - isProfileStorageFailing: whether the user profile repository throws (see FakeUserProfileRepository).
    init(
        scope: SwiftTestScope,
        updates: [any LocationUpdate],
        profile: UserProfile?,
        activityHistoryRepository: FakeActivityHistoryRepository,
        clockMillis: Int64,
        isProfileStorageFailing: Bool = false,
        notificationCenter: FakeNotificationCenterClient = FakeNotificationCenterClient(),
        sessionStore: FakeTrackingSessionStore = FakeTrackingSessionStore(),
        userProfileRepository: FakeUserProfileRepository? = nil,
        isRestoring: Bool = false,
        opensRestoredSession: Bool = false,
        plannedRoutePoints: [Coordinates] = TrackingFixtures.plannedRoutePoints,
        changingLocationRepository: ChangingLocationRepository? = nil
    ) {
        let locationRepository = FakeLocationRepository(location: TrackingFixtures.startPoint, updates: updates)
        let managerLocationRepository: any LocationRepository = changingLocationRepository ?? locationRepository
        let serviceLauncher = FakeTrackingServiceLauncher()
        let userProfileRepository = userProfileRepository
            ?? FakeUserProfileRepository(profile: profile, isFailing: isProfileStorageFailing)
        let clock = FakeClock(nowMillis: clockMillis)
        let calorieCalculator = CalorieCalculator()
        let trackingSessionManager = TrackingSessionManager(
            locationRepository: managerLocationRepository,
            updateTrackingStateUseCase: UpdateTrackingStateUseCase(),
            trackingServiceLauncher: serviceLauncher,
            // Swift can't see Kotlin default arguments; these repeat SpeedCalculator's defaults.
            speedCalculator: SpeedCalculator(windowSize: 5, acceptableAccuracyMeters: 20),
            // Its own clock, 10 s of elapsedRealtime per reading, so fixes produce elapsed time and
            // average speed. Its wall clock reads `clockMillis` (the session's start time).
            clock: FakeClock(nowMillis: clockMillis, elapsedRealtimeMillis: 0, stepMillis: 10_000),
            logger: FakeLogger(),
            trackingSessionStore: sessionStore,
            scope: scope
        )
        let savedSessionOffer = SavedSessionOfferModel(
            trackingSessionManager: trackingSessionManager,
            endOrphanedLiveActivities: {},
            isRestoring: isRestoring
        )
        let liveActivityClient = FakeLiveActivityClient()
        let liveActivityOwner = LiveActivityOwner()
        self.liveActivityOwner = liveActivityOwner
        let getCurrentLocationUseCase = GetCurrentLocationUseCase(locationRepository: managerLocationRepository)
        self.getCurrentLocationUseCase = getCurrentLocationUseCase
        self.liveActivityClient = liveActivityClient
        self.notificationCenter = notificationCenter
        self.viewModel = TrackingViewModel(
            activityType: .running,
            plannedRoutePoints: plannedRoutePoints,
            startPoint: TrackingFixtures.startPoint,
            storedSessionReadState: savedSessionOffer,
            opensRestoredSession: opensRestoredSession,
            trackingSessionManager: trackingSessionManager,
            userProfileRepository: userProfileRepository,
            trackingMetricsUseCase: TrackingMetricsUseCase(calorieCalculator: calorieCalculator),
            saveActivityUseCase: SaveActivityUseCase(
                activityHistoryRepository: activityHistoryRepository,
                calorieCalculator: calorieCalculator,
                clock: clock
            ),
            getCurrentLocationUseCase: getCurrentLocationUseCase,
            clock: clock,
            liveActivityClient: liveActivityClient,
            liveActivityOwner: liveActivityOwner,
            notificationCenter: notificationCenter
        )
        self.locationRepository = locationRepository
        self.serviceLauncher = serviceLauncher
        self.userProfileRepository = userProfileRepository
        self.activityHistoryRepository = activityHistoryRepository
        self.clock = clock
        self.sessionStore = sessionStore
        self.trackingSessionManager = trackingSessionManager
        self.savedSessionOffer = savedSessionOffer
    }
}

extension TrackingSubject {
    /// A second Tracking screen's model on the same manager, for the session the app offers.
    func makeAnotherScreen(client: LiveActivityClient, owner: LiveActivityOwner) -> TrackingViewModel {
        let calorieCalculator = CalorieCalculator()
        return TrackingViewModel(
            activityType: .running,
            plannedRoutePoints: [],
            startPoint: TrackingFixtures.startPoint,
            storedSessionReadState: savedSessionOffer,
            opensRestoredSession: true,
            trackingSessionManager: trackingSessionManager,
            userProfileRepository: userProfileRepository,
            trackingMetricsUseCase: TrackingMetricsUseCase(calorieCalculator: calorieCalculator),
            saveActivityUseCase: SaveActivityUseCase(
                activityHistoryRepository: activityHistoryRepository,
                calorieCalculator: calorieCalculator,
                clock: clock
            ),
            getCurrentLocationUseCase: getCurrentLocationUseCase,
            clock: clock,
            liveActivityClient: client,
            liveActivityOwner: owner,
            notificationCenter: notificationCenter
        )
    }
}
