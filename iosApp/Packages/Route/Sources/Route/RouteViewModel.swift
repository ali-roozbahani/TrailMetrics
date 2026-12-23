//
//  RouteViewModel.swift
//  Route
//

import Foundation
import SharedKit

@MainActor
public class RouteViewModel: ObservableObject {
    static let minWaypoints = 3

    @Published public internal(set) var startPoint: Coordinates?
    @Published public internal(set) var waypoints: [RoutePoint] = []
    @Published public internal(set) var generatedRoute: Route?
    @Published public private(set) var userProfile: UserProfile?
    /// The stored theme choice; `.system` when it was not read before this ViewModel was created.
    @Published public private(set) var themeMode: ThemeMode
    /// Why the last theme choice could not be stored; nil once another is made or the profile sheet is closed.
    @Published public private(set) var themeModeError: (any RouteUiError)?
    /// Nil until the user picks one: nothing is preselected, and a plan without a type is not stored.
    @Published public internal(set) var selectedActivityType: ActivityType?
    @Published public private(set) var isLoading = false
    /// The failure of the last generation, kept with the points until Try again, Reset or a change of the points.
    @Published public private(set) var generationError: RouteGenerationError?
    /// The location and directions disclosure is on screen (`LocationDisclosureSheet`).
    @Published public private(set) var isDisclosurePresented = false
    /// The user chose "Not now" on the disclosure: no location, no route planning until they accept.
    @Published public private(set) var isRoutePlanningOff = false
    /// The system refused the location after the disclosure: the panel's banner offers Settings
    /// (design/route/spec.md#route.error-offline). Checked again each time the app becomes active.
    @Published public internal(set) var isLocationPermissionOff = false
    /// Nil hides the pill. Only `observeStreak()` writes it; Reset leaves it.
    @Published public internal(set) var streak: Streak?
    @Published var repeatState = RepeatedRouteState()

    public var canGenerateRoute: Bool {
        selectedActivityType != nil && startPoint != nil && waypoints.count >= Self.minWaypoints && !isLoading
    }

    // Not a stored `let events` created once in init(): AsyncStream supports only one
    // live consumer over its lifetime. RouteView's `.task` consuming this is cancelled
    // whenever a pushed screen (e.g. Tracking) covers it, and gets a brand-new `Task`
    // when that screen pops and RouteView is revealed again — but a second `for await`
    // over an AsyncStream whose first consumer was cancelled (rather than the stream
    // finishing on its own) exits immediately without ever receiving anything, silently.
    // Exposing a factory instead lets each fresh `.task` get its own fresh stream.
    //
    // Between those streams nobody consumes: before RouteView's first `.task` runs (the
    // loads started in init() can fail by then) and while a pushed screen covers it. An
    // event emitted then goes to `pendingEvents` and the next stream delivers it first.
    // Cancelling a consumer that waits for its next event ends its stream at once, so
    // `yield` reports `.terminated` from then on and `emit` keeps the event instead (events
    // already in a stream's buffer still reach its consumer before the loop ends).
    private var eventsContinuation: AsyncStream<RouteUiEvent>.Continuation?
    /// Events emitted while no consumer was active, oldest first, at most `maxPendingEvents`.
    private var pendingEvents: [RouteUiEvent] = []
    /// A screen left covered keeps only the newest events; RouteView shows one error at a time.
    private static let maxPendingEvents = 10

    /// The running route generation; cancelled by `cancelGeneration()` when its input becomes stale.
    private var generationTask: Task<Void, Never>?
    /// The running Start Tracking tap (profile read, then one event); a tap while it runs is ignored.
    private var startTrackingTask: Task<Void, Never>?
    /// The last theme choice's write, which the next one waits for.
    private var themeModeTask: Task<Void, Never>?
    private var repeatRequestsTask: Task<Void, Never>?

    private let getCurrentLocationUseCase: GetCurrentLocationUseCase
    private let generateClosedRouteUseCase: GenerateClosedRouteUseCase
    private let userProfileRepository: UserProfileRepository
    private let themeModeRepository: ThemeModeRepository
    let observeStreakUseCase: ObserveStreakUseCase
    let routeDraftKeeper: RouteDraftKeeper
    let locationDisclosure: LocationDisclosureConsent
    let repeatRoute: RepeatRouteSource

    public init(
        getCurrentLocationUseCase: GetCurrentLocationUseCase = KoinHelper().getCurrentLocationUseCase(),
        generateClosedRouteUseCase: GenerateClosedRouteUseCase = KoinHelper().generateClosedRouteUseCase(),
        userProfileRepository: UserProfileRepository = KoinHelper().userProfileRepository(),
        themeModeRepository: ThemeModeRepository = KoinHelper().themeModeRepository,
        observeStreakUseCase: ObserveStreakUseCase = KoinHelper().observeStreakUseCase,
        routeDraftKeeper: RouteDraftKeeper = KoinHelper().routeDraftKeeper(),
        locationDisclosure: LocationDisclosureConsent = UserDefaultsLocationDisclosureConsent(),
        repeatRoute: RepeatRouteSource = RepeatRouteSource()
    ) {
        self.getCurrentLocationUseCase = getCurrentLocationUseCase
        self.generateClosedRouteUseCase = generateClosedRouteUseCase
        self.userProfileRepository = userProfileRepository
        self.themeModeRepository = themeModeRepository
        themeMode = themeModeRepository.themeMode.value ?? .system
        self.observeStreakUseCase = observeStreakUseCase
        self.routeDraftKeeper = routeDraftKeeper
        self.locationDisclosure = locationDisclosure
        self.repeatRoute = repeatRoute

        repeatRequestsTask = Self.followRepeatRequests(repeatRoute.requests, for: self)
        restorePlan()
        isDisclosurePresented = !locationDisclosure.isAccepted
        loadCurrentLocation()
        getAndUpdateUserProfile()
    }

    deinit {
        repeatRequestsTask?.cancel()
    }

    /// Once, at creation: the stored plan, unless the user changed the plan first (RouteDraftKeeper).
    private func restorePlan() {
        Task {
            let draft: StoredRouteDraft?
            do {
                draft = try await routeDraftKeeper.loadStoredPlan()
            } catch {
                // Only a cancellation reaches here: loadStoredPlan() logs a failed read and returns nil.
                return
            }
            // Kept and shown in one main-actor step, so no location result saves in between.
            guard let draft, routeDraftKeeper.keepRestoredPlan() else { return }
            startPoint = draft.startPointToShow(currentLocation: startPoint)
            waypoints = draft.waypoints
            generatedRoute = draft.generatedRoute
            selectedActivityType = draft.activityType
        }
    }

    /// Writes the plan on screen (off the main actor, latest wins); an empty plan clears the stored one. Writes
    /// nothing while no type is chosen: the points placed before the first choice are not kept (O5).
    func savePlan() {
        guard let plan else { return }
        routeDraftKeeper.save(draft: plan)
    }

    public func makeEventsStream() -> AsyncStream<RouteUiEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: RouteUiEvent.self)
        for event in pendingEvents {
            continuation.yield(event)
        }
        pendingEvents.removeAll()
        eventsContinuation = continuation
        return stream
    }

    private func emit(_ event: RouteUiEvent) {
        if case .enqueued = eventsContinuation?.yield(event) { return }
        pendingEvents.append(event)
        if pendingEvents.count > Self.maxPendingEvents {
            pendingEvents.removeFirst()
        }
    }

    private func emitError(_ error: Error) {
        emit(.showError(error.underlyingRouteError?.toUiError() ?? RouteUiErrorGeneral.shared))
    }

    /// Asks for location only once the disclosure is accepted: the system request comes after it.
    private func loadCurrentLocation() {
        guard locationDisclosure.isAccepted else { return }
        Task {
            do {
                let location = try await getCurrentLocationUseCase.invoke()
                isLocationPermissionOff = false
                // The start point of a plan with waypoints or a route stays (a restored one): they were
                // planned from it.
                guard !isPlannedFromStart, startPoint != location else { return }
                startPoint = location
                savePlan()
            } catch where error.underlyingRouteError is RouteError.MissingLocationPermission {
                // The panel's banner with Settings, not an alert (design/route/spec.md#route.error-offline).
                isLocationPermissionOff = true
            } catch {
                emitError(error)
            }
        }
    }

    public func onMapTapped(_ coordinates: Coordinates) {
        // Planning is off until the disclosure is accepted (`isRoutePlanningOff`), and Reset ends a repeated route.
        guard locationDisclosure.isAccepted, !isRepeatedRoute else { return }
        routeDraftKeeper.onUserChange()
        cancelGeneration()
        let waypoint = RoutePoint(coordinates: coordinates, order: Int32(waypoints.count))
        waypoints.append(waypoint)
        generatedRoute = nil
        savePlan()
    }

    public func onGenerateRouteClicked() {
        // The route points go to the directions service: never before the disclosure is accepted.
        guard locationDisclosure.isAccepted else {
            isDisclosurePresented = true
            return
        }
        routeDraftKeeper.onUserChange()
        // A tap while a generation runs would only repeat the (paid) directions call. The type decides the travel mode.
        guard generationTask == nil, let startPoint, let selectedActivityType else { return }

        generationError = nil
        isLoading = true

        let draft = RouteDraft(
            startPoint: RoutePoint(coordinates: startPoint, order: 0),
            waypoints: waypoints
        )

        generationTask = Task {
            let route: Route
            do {
                route = try await generateClosedRouteUseCase.invoke(draft: draft, activityType: selectedActivityType)
            } catch {
                // Cancelled by cancelGeneration(): the input is stale, and a newer generation
                // may already own `generationTask` and `isLoading`, so write nothing.
                guard !Task.isCancelled else { return }
                generationTask = nil
                isLoading = false
                if !(error is CancellationError) {
                    // Shown in the panel with the points (design/route/spec.md#route.error-offline), not as an event.
                    generationError = RouteGenerationError(error.underlyingRouteError)
                }
                return
            }
            // Cancelling this Task does not interrupt the Kotlin call (checked with a held
            // directions fake: the cancelled Task still receives the route once the call
            // returns), so a stale result is discarded here.
            guard !Task.isCancelled else { return }
            generationTask = nil
            generatedRoute = route
            isLoading = false
            savePlan()
        }
    }

    /// A cancelled generation writes nothing, so loading is turned off here. The points changed, so the last failure
    /// no longer describes them.
    func cancelGeneration() {
        generationTask?.cancel()
        generationTask = nil
        isLoading = false
        generationError = nil
    }

    public func onResetClicked() {
        routeDraftKeeper.onUserChange()
        cancelGeneration()
        forgetRepeatPosition()
        startPoint = nil
        waypoints = []
        generatedRoute = nil
        userProfile = nil
        // The chosen type stays (O2). The stored plan is cleared also while no type is chosen: a row whose read failed,
        // or a plan dropped by a change made before its restore, is still stored.
        routeDraftKeeper.save(draft: clearedPlan)
        loadCurrentLocation()
        getAndUpdateUserProfile()
    }

    public func onWaypointRemoved(_ removeCandidate: RoutePoint) {
        routeDraftKeeper.onUserChange()
        cancelGeneration()
        let updatedWaypoints = waypoints
            .filter { $0 != removeCandidate }
            .enumerated()
            .map { index, point in RoutePoint(coordinates: point.coordinates, order: Int32(index)) }

        waypoints = updatedWaypoints
        generatedRoute = nil
        savePlan()
    }

    /// The app is in the foreground again: the permission may have been turned on in Settings meanwhile.
    public func onAppBecameActive() {
        guard isLocationPermissionOff else { return }
        loadCurrentLocation()
    }

    /// "Continue" on the disclosure: kept on the device, then the system's location request and route planning.
    public func onDisclosureAccepted() {
        locationDisclosure.accept()
        isDisclosurePresented = false
        isRoutePlanningOff = false
        loadCurrentLocation()
    }

    /// "Not now" on the disclosure: nothing is asked or sent, and the screen shows that planning is off.
    public func onDisclosureDeclined() {
        isDisclosurePresented = false
        isRoutePlanningOff = true
    }

    /// The way back from "Not now": the disclosure again.
    public func onTurnOnRoutePlanningClicked() {
        isDisclosurePresented = true
    }

    /// Locked while a route is generated (design/route/spec.md#route.generating). A generated route followed the old
    /// type: another type clears it and generates it again at once ("Edge cases"). A repeated route stays.
    public func onActivityTypeSelected(_ activityType: ActivityType) {
        guard !isLoading else { return }
        routeDraftKeeper.onUserChange()
        let isOtherType = selectedActivityType.map { $0 != activityType } ?? false
        let regenerates = generatedRoute != nil && !isRepeatedRoute && isOtherType
        selectedActivityType = activityType
        if regenerates { generatedRoute = nil }
        savePlan()
        if regenerates { onGenerateRouteClicked() }
    }

    public func saveUserProfile(weightKg: Double) {
        Task {
            do {
                let profile = UserProfile(weightKg: weightKg)
                try await userProfileRepository.saveUserProfile(userProfile: profile)
                userProfile = profile
            } catch {
                emitError(error)
            }
        }
    }

    /// Stores the choice, then shows it in `themeMode`; a failure goes to `themeModeError` and leaves the theme.
    public func onThemeModeSelected(_ mode: ThemeMode) {
        themeModeError = nil
        let previousWrite = themeModeTask
        themeModeTask = Task {
            // The repository orders the calls as they reach it, and two Tasks can reach it in either order.
            await previousWrite?.value
            do {
                try await themeModeRepository.setThemeMode(mode: mode)
                themeModeError = nil
            } catch {
                themeModeError = error.underlyingRouteError?.toUiError() ?? RouteUiErrorGeneral.shared
            }
            themeMode = themeModeRepository.themeMode.value ?? themeMode
        }
    }

    public func onProfileSheetClosed() {
        themeModeError = nil
    }

    public func onStartTrackingClicked() {
        // Tracking records location: a plan restored from before the disclosure existed does not skip it.
        guard locationDisclosure.isAccepted else {
            isDisclosurePresented = true
            return
        }
        routeDraftKeeper.onUserChange()
        // A tap while one runs would emit a second event: a second `.navigateToTracking` pushes
        // Tracking twice, or is kept while Tracking covers RouteView and opens it again on return.
        guard startTrackingTask == nil else { return }

        startTrackingTask = Task {
            // Nothing cancels this Task or replaces it while it runs, so every exit releases
            // the guard and a later, separate tap works again.
            defer { startTrackingTask = nil }
            let profile: UserProfile?
            do {
                profile = try await userProfileRepository.getUserProfile()
            } catch where error.isStoredUserProfileUnreadable {
                // As a missing profile: the user enters a new one, which overwrites the broken
                // value. The load already showed the error, so it is not shown again here.
                profile = nil
            } catch {
                emitError(error)
                return
            }

            guard profile != nil else {
                emit(.requestUserProfile)
                return
            }

            // Tracking needs a type and a start point; with waypoints it waits for their route.
            guard let start = trackingStart, let selectedActivityType else { return }

            // The stored plan stays: the screen keeps showing the plan, so it survives the session and a
            // process death; only Reset clears it.
            emit(.navigateToTracking(
                startPoint: start.startPoint,
                plannedRoutePoints: start.plannedRoutePoints,
                activityType: selectedActivityType
            ))
        }
    }

    private func getAndUpdateUserProfile() {
        Task {
            do {
                userProfile = try await userProfileRepository.getUserProfile()
            } catch where error.isStoredUserProfileUnreadable {
                // As a missing profile, but not silently.
                userProfile = nil
                emit(.showError(RouteUiErrorGeneral.shared))
            } catch {
                emitError(error)
            }
        }
    }
}
