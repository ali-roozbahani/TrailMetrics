package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.ThemeMode

/**
 * The scripted situations the iOS UI tests launch the app in. Swift matches the launch
 * argument's value against an entry's `name`.
 *
 * Every scenario but [NoProfile] has a saved user profile ([UiTestFixtures.profile]), returns
 * [UiTestFixtures.start] as the current location and the fixed closed [UiTestFixtures.route]
 * for any directions request (except the first one of [NoConnectionThenRoute], and every one of [RouteThroughPins]).
 * A held call waits until [UiTestControls.releaseHeldCalls].
 */
enum class UiTestScenario(
    internal val seedsHistory: Boolean,
    internal val heldCall: UiTestHeldCall?,
    internal val failsDelete: Boolean,
    internal val walksRoute: Boolean,
    internal val sessionStore: UiTestSessionStore = UiTestSessionStore.Empty,
    internal val productionRouteDraftStore: UiTestProductionRouteDraftStore? = null
) {
    /** One seeded activity; every `deleteActivity` throws. Nothing is held. */
    FailedDelete(seedsHistory = true, heldCall = null, failsDelete = true, walksRoute = false),

    /** One seeded activity; every `deleteActivity` is held until release. */
    DeleteTwice(seedsHistory = true, heldCall = UiTestHeldCall.Delete, failsDelete = false, walksRoute = false),

    /**
     * One seeded activity whose stored snapshot path is an old container's
     * ([UiTestFixtures.SEEDED_SNAPSHOT_STORED_PATH]), and the snapshot file under that name in the current Application
     * Support directory, written at launch: the History row shows the image only when the stored path resolves to the
     * file. Nothing is held.
     */
    HistoryWithSnapshot(seedsHistory = true, heldCall = null, failsDelete = false, walksRoute = false),

    /**
     * The history of design/history/spec.md ([UiTestFixtures.activitiesOverTwoMonths]): four activities, newest first,
     * two in December and two in November 2026. The first has a planned route, the others none; the last has no image,
     * the others one of a map ([UiTestFixtures.mapSnapshotFileName]), written at launch. Nothing is held.
     */
    HistoryOverTwoMonths(seedsHistory = true, heldCall = null, failsDelete = false, walksRoute = false),

    /**
     * As [HistoryOverTwoMonths], whose location updates never come ("Finding your location…" for a repeated route), but
     * each location collection emits one fix at [UiTestFixtures.start], on the lines of the seeded activities.
     */
    RepeatRouteNear(seedsHistory = true, heldCall = null, failsDelete = false, walksRoute = false),

    /** As [RepeatRouteNear], with the fix at [UiTestFixtures.farFromEveryRoute], more than 200 m from those lines. */
    RepeatRouteTooFar(seedsHistory = true, heldCall = null, failsDelete = false, walksRoute = false),

    /** Empty history; every `getClosedRoute` is held until release. */
    GenerateTwice(seedsHistory = false, heldCall = UiTestHeldCall.Directions, failsDelete = false, walksRoute = false),

    /**
     * Empty history; every `getClosedRoute` is held until release and then returns the route through the request's
     * own points ([UiTestFixtures.routeThroughPins]), so the solid line runs along the pins the test placed. Only the
     * screenshot class of the Route screen's spec (`RouteSpecScreenshotUITests`, epic route-redesign D18) uses it.
     */
    RouteThroughPins(
        seedsHistory = false,
        heldCall = UiTestHeldCall.Directions,
        failsDelete = false,
        walksRoute = false
    ),

    /** Empty history; every `getClosedRoute` is held until release. */
    GenerateThenReset(
        seedsHistory = false,
        heldCall = UiTestHeldCall.Directions,
        failsDelete = false,
        walksRoute = false
    ),

    /**
     * Empty history; every `saveActivity` is held until release. Location updates walk the route:
     * one update per route point, in order, ending at the second-to-last point (see [UiTestFixtures.route]).
     */
    FinishTwice(seedsHistory = false, heldCall = UiTestHeldCall.Save, failsDelete = false, walksRoute = true),

    /**
     * Empty history. Location updates walk the route as in [FinishTwice], so the manager ends the session by itself
     * at the route's end (the Finish card), but only once the held call is released: the walk waits for the release,
     * so the test answers the system's permission alert first. The held call is [UiTestHeldCall.Save], which no
     * test of this scenario reaches before the release (a new entry would need the iosTest helpers' `when` changed).
     * The app uses the real notification client for it: the scenario of the session-ended notification's UI test.
     */
    RouteEndReached(seedsHistory = false, heldCall = UiTestHeldCall.Save, failsDelete = false, walksRoute = true),

    /**
     * Empty history, nothing held. The session store holds a Paused session ([UiTestFixtures.pausedSession])
     * as an app killed while paused leaves it, so the app offers it at launch.
     */
    RestoredPausedSession(
        seedsHistory = false,
        heldCall = null,
        failsDelete = false,
        walksRoute = false,
        sessionStore = UiTestSessionStore.StoresPausedSession
    ),

    /**
     * As [RestoredPausedSession], with failures at the stop sheet: once the session was resumed, every save of it as
     * Paused throws, so the unsaved-session warning comes together with the sheet that Stop opens; and the first
     * `saveActivity` throws, so Save fails once and its retry succeeds.
     */
    FailedSavesAtStop(
        seedsHistory = false,
        heldCall = null,
        failsDelete = false,
        walksRoute = false,
        sessionStore = UiTestSessionStore.StoresPausedSessionAndFailsAtStop
    ),

    /**
     * Empty history. The session store holds a Paused run along a planned route ([UiTestFixtures.plannedSession]). Its
     * read is held until release, so a test can choose the theme on Route before the app offers the session. The
     * location updates of the first Resume move it on a little, those of the second one take it to the route's end
     * ([UiTestFixtures.plannedSessionFixes]), so the manager completes the route. Only the Tracking screenshots
     * (`RouteSpecScreenshotUITests+Tracking`) use it.
     */
    RestoredPlannedSession(
        seedsHistory = false,
        heldCall = UiTestHeldCall.Load,
        failsDelete = false,
        walksRoute = false,
        sessionStore = UiTestSessionStore.StoresPlannedSession
    ),

    /**
     * As [RestoredPlannedSession], but the location updates of the first Resume leave the planned route
     * ([UiTestFixtures.plannedSessionFixesOffRoute]), and there are none after it.
     */
    PlannedSessionOffRoute(
        seedsHistory = false,
        heldCall = UiTestHeldCall.Load,
        failsDelete = false,
        walksRoute = false,
        sessionStore = UiTestSessionStore.StoresPlannedSession
    ),

    /**
     * Empty history, nothing stored. The session store's read is held until release, as a slow
     * read at launch: an opened Tracking screen must not record while it lasts, and records after.
     */
    HeldSessionRead(
        seedsHistory = false,
        heldCall = UiTestHeldCall.Load,
        failsDelete = false,
        walksRoute = false
    ),

    /**
     * Empty history, nothing held. The first `getClosedRoute` fails with [RouteError.NoConnection], as a call
     * made offline; every later one returns the route, as a retry once connected.
     */
    NoConnectionThenRoute(
        seedsHistory = false,
        heldCall = null,
        failsDelete = false,
        walksRoute = false
    ),

    /** Empty history, nothing held. Every save of the in-progress session throws, as a store that cannot write. */
    FailedSessionSave(
        seedsHistory = false,
        heldCall = null,
        failsDelete = false,
        walksRoute = false,
        sessionStore = UiTestSessionStore.FailsEverySave
    ),

    /**
     * Empty history. Each location collection emits one fix at the route's second point, so the session records. Once
     * the held call is released it reports the location unavailable three times in a row, which is a location issue,
     * and then one more fix. Every session save after that issue throws, so the issue's error and the unsaved-session
     * warning reach the screen together. Held, because the screen starts by itself: the issue must not come before the
     * screen listens for it. The held call is [UiTestHeldCall.Save] as in [RouteEndReached].
     */
    LocationIssueThenFailedSessionSave(
        seedsHistory = false,
        heldCall = UiTestHeldCall.Save,
        failsDelete = false,
        walksRoute = false,
        sessionStore = UiTestSessionStore.FailsSavesAfterLocationIssue
    ),

    /**
     * Empty history. The first location collection emits nothing until the held call is released, so the session waits
     * for its first fix, and then reports the location unavailable three times in a row, a location issue: recording
     * could not start. Every later collection (Start tries again) emits one fix at the route's second point. The held
     * call is [UiTestHeldCall.Save] as in [RouteEndReached].
     */
    NoLocationAtFirst(
        seedsHistory = false,
        heldCall = UiTestHeldCall.Save,
        failsDelete = false,
        walksRoute = false
    ),

    /**
     * Empty history, nothing held. The session store is the production (Room) one, so the session outlives the
     * process: at launch it replaces what is stored with [UiTestFixtures.pausedSession], so the app offers it.
     * A launch with the persist flag hands [RoomStoredSession] to the launches without arguments that follow
     * (see [scenarioForLaterLaunches]), so they read the session this one leaves instead of seeding it again.
     */
    PausedSessionInRoomStore(
        seedsHistory = false,
        heldCall = null,
        failsDelete = false,
        walksRoute = false,
        sessionStore = UiTestSessionStore.ProductionReplacedByPausedSession
    ),

    /**
     * Empty history, nothing held. The session store is the production (Room) one, read as an earlier process
     * left it: what a launch without arguments runs after [PausedSessionInRoomStore] was launched with the
     * persist flag (the process the system starts for the Live Activity's Stop, a relaunch).
     */
    RoomStoredSession(
        seedsHistory = false,
        heldCall = null,
        failsDelete = false,
        walksRoute = false,
        sessionStore = UiTestSessionStore.ProductionAsStored
    ),

    /**
     * Empty history, nothing held. The session store and the route-draft store are the production (Room) ones,
     * cleared at launch ([UiTestControls.isSessionStorePrepared] once both are done): the clean-up after a test
     * that left a session or a route plan in them.
     */
    ClearedRoomSessionStore(
        seedsHistory = false,
        heldCall = null,
        failsDelete = false,
        walksRoute = false,
        sessionStore = UiTestSessionStore.ProductionCleared,
        productionRouteDraftStore = UiTestProductionRouteDraftStore.Cleared
    ),

    /**
     * Empty history, nothing held. The route-draft store is the production (Room) one, cleared at launch, so the
     * route plan outlives the process; the session store stays the in-memory fake. A launch with the persist flag
     * hands [RoomStoredRoutePlan] to the launches without arguments that follow (see [scenarioForLaterLaunches]),
     * so they read the plan this one leaves instead of clearing it again.
     */
    PlannedRouteInRoomStore(
        seedsHistory = false,
        heldCall = null,
        failsDelete = false,
        walksRoute = false,
        productionRouteDraftStore = UiTestProductionRouteDraftStore.Cleared
    ),

    /**
     * Empty history, nothing held. The route-draft store is the production (Room) one, read as an earlier process
     * left it: what a launch without arguments runs after [PlannedRouteInRoomStore] was launched with the persist
     * flag (the relaunch).
     */
    RoomStoredRoutePlan(
        seedsHistory = false,
        heldCall = null,
        failsDelete = false,
        walksRoute = false,
        productionRouteDraftStore = UiTestProductionRouteDraftStore.AsStored
    ),

    /**
     * Empty history, nothing held, and no saved user profile: Start Tracking opens the profile sheet, where the
     * privacy policy's link is (`PrivacyPolicyLinkUITests`).
     */
    NoProfile(seedsHistory = false, heldCall = null, failsDelete = false, walksRoute = false),

    /**
     * Empty history, nothing held. Storing [ThemeMode.Dark] throws and leaves the theme; every other choice is kept for
     * this launch, as in the scenarios on the in-memory theme.
     */
    FailedThemeWrite(seedsHistory = false, heldCall = null, failsDelete = false, walksRoute = false),

    /**
     * Empty history, nothing held. The theme repository is the production one (user defaults), what is stored
     * cleared at launch, so it starts as System and a theme chosen here outlives the process. A launch with the
     * persist flag hands [StoredTheme] to the launches without arguments that follow (see
     * [scenarioForLaterLaunches]), so they read the theme this one leaves instead of clearing it again.
     */
    ThemeInUserDefaults(seedsHistory = false, heldCall = null, failsDelete = false, walksRoute = false),

    /**
     * Empty history, nothing held. The theme repository is the production one (user defaults), read as an earlier
     * process left it: what a launch without arguments runs after [ThemeInUserDefaults] was launched with the
     * persist flag (the relaunch).
     */
    StoredTheme(seedsHistory = false, heldCall = null, failsDelete = false, walksRoute = false),

    /**
     * Nothing held. The history has a chain of 5 active days whose last one is today by a wall clock fixed at
     * [UiTestFixtures.STREAK_NOW_EPOCH_MILLIS] in UTC, so Route's streak pill reads "5 active days"
     * (`design/route/spec.md`, "Streak").
     */
    StreakNotNear(seedsHistory = true, heldCall = null, failsDelete = false, walksRoute = false),

    /** As [StreakNotNear], with the last active day 5 days ago: the pill adds "Ends tomorrow". */
    StreakEndsTomorrow(seedsHistory = true, heldCall = null, failsDelete = false, walksRoute = false),

    /** As [StreakNotNear], with the last active day 6 days ago: the pill adds "Ends today". */
    StreakEndsToday(seedsHistory = true, heldCall = null, failsDelete = false, walksRoute = false);

    /**
     * How many production (Room) stores this scenario clears or seeds at launch (see
     * [UiTestControls.isSessionStorePrepared]). The theme of [ThemeInUserDefaults] is not one of them: it is cleared
     * before [doInitKoinIosForUiTest] returns, so there is nothing to wait for.
     */
    internal val preparedStoreCount: Int
        get() = when (sessionStore.production) {
            UiTestProductionSessionStore.ReplacedByPausedSession, UiTestProductionSessionStore.Cleared -> 1
            UiTestProductionSessionStore.AsStored, null -> 0
        } + if (productionRouteDraftStore == UiTestProductionRouteDraftStore.Cleared) 1 else 0

    /** True for [RouteThroughPins] only: every `getClosedRoute` returns [UiTestFixtures.routeThroughPins]. */
    internal val directionsFollowPins: Boolean
        get() = this == RouteThroughPins

    /** True for [NoConnectionThenRoute] only: its first `getClosedRoute` fails with [RouteError.NoConnection]. */
    internal val firstDirectionsHasNoConnection: Boolean
        get() = this == NoConnectionThenRoute

    /** How this scenario uses the production (Room) session store; null when it uses the in-memory fake. */
    internal val productionSessionStore: UiTestProductionSessionStore?
        get() = sessionStore.production

    /** How this scenario uses the production theme repository; null when it uses the in-memory fake. */
    internal val productionThemeMode: UiTestProductionThemeMode?
        get() = when (this) {
            ThemeInUserDefaults -> UiTestProductionThemeMode.Cleared
            StoredTheme -> UiTestProductionThemeMode.AsStored
            FailedDelete, DeleteTwice, HistoryWithSnapshot, GenerateTwice, RouteThroughPins, GenerateThenReset,
            HistoryOverTwoMonths, RepeatRouteNear, RepeatRouteTooFar, FinishTwice, RouteEndReached,
            RestoredPausedSession, FailedSavesAtStop, RestoredPlannedSession, PlannedSessionOffRoute,
            HeldSessionRead, NoConnectionThenRoute, FailedSessionSave, LocationIssueThenFailedSessionSave,
            NoLocationAtFirst,
            PausedSessionInRoomStore, RoomStoredSession, ClearedRoomSessionStore, PlannedRouteInRoomStore,
            RoomStoredRoutePlan, NoProfile, FailedThemeWrite, StreakNotNear, StreakEndsTomorrow,
            StreakEndsToday -> null
        }

    /** The theme that cannot be stored; null when every choice is kept. */
    internal val unstorableTheme: ThemeMode? get() = if (this == FailedThemeWrite) ThemeMode.Dark else null

    /**
     * The scenario that the launches without launch arguments run after this one was launched with the persist
     * flag (`-uiTestScenarioPersists YES`): [RoomStoredSession] after [PausedSessionInRoomStore],
     * [RoomStoredRoutePlan] after [PlannedRouteInRoomStore] and [StoredTheme] after [ThemeInUserDefaults], which
     * must not seed or clear again, this scenario itself otherwise.
     */
    val scenarioForLaterLaunches: UiTestScenario
        get() = when (this) {
            PausedSessionInRoomStore -> RoomStoredSession
            PlannedRouteInRoomStore -> RoomStoredRoutePlan
            ThemeInUserDefaults -> StoredTheme
            FailedDelete, DeleteTwice, HistoryWithSnapshot, GenerateTwice, RouteThroughPins, GenerateThenReset,
            HistoryOverTwoMonths, RepeatRouteNear, RepeatRouteTooFar, FinishTwice, RouteEndReached,
            RestoredPausedSession, FailedSavesAtStop, RestoredPlannedSession, PlannedSessionOffRoute,
            HeldSessionRead, NoConnectionThenRoute, FailedSessionSave, LocationIssueThenFailedSessionSave,
            NoLocationAtFirst,
            RoomStoredSession, ClearedRoomSessionStore, RoomStoredRoutePlan, NoProfile, StoredTheme,
            FailedThemeWrite, StreakNotNear, StreakEndsTomorrow, StreakEndsToday -> this
        }

    /**
     * What the location fake reports as unavailable, and when (see [UiTestLocationRepository]); null in the scenarios
     * whose location is never unavailable.
     */
    internal val locationIssue: UiTestLocationIssue?
        get() = when (this) {
            LocationIssueThenFailedSessionSave -> UiTestLocationIssue.AfterTheFirstFix
            NoLocationAtFirst -> UiTestLocationIssue.InsteadOfTheFirstFix
            else -> null
        }

    /**
     * Whether the seeded activity carries a stored snapshot path and the snapshot file is written at launch
     * ([UiTestFixtures.seededActivityWithSnapshot]); only [HistoryWithSnapshot].
     */
    internal val seedsSnapshot: Boolean get() = this == HistoryWithSnapshot

    /** Whether the history is [UiTestFixtures.activitiesOverTwoMonths]. */
    internal val seedsTwoMonths: Boolean
        get() = this == HistoryOverTwoMonths || this == RepeatRouteNear || this == RepeatRouteTooFar

    /** The one fix each location collection emits; null in the scenarios that emit none or walk the route. */
    internal val onlyFix: Coordinates?
        get() = when (this) {
            RepeatRouteNear -> UiTestFixtures.start
            RepeatRouteTooFar -> UiTestFixtures.farFromEveryRoute
            FailedDelete, DeleteTwice, HistoryWithSnapshot, GenerateTwice, RouteThroughPins, GenerateThenReset,
            HistoryOverTwoMonths, FinishTwice, RouteEndReached, RestoredPausedSession, FailedSavesAtStop,
            RestoredPlannedSession, PlannedSessionOffRoute, HeldSessionRead, NoConnectionThenRoute, FailedSessionSave,
            LocationIssueThenFailedSessionSave, NoLocationAtFirst,
            PausedSessionInRoomStore, RoomStoredSession, ClearedRoomSessionStore, PlannedRouteInRoomStore,
            RoomStoredRoutePlan, NoProfile, FailedThemeWrite, ThemeInUserDefaults, StoredTheme, StreakNotNear,
            StreakEndsTomorrow, StreakEndsToday -> null
        }

    /** The fixes of each location collection, in order; null in the scenarios without a planned session. */
    internal val fixesPerCollection: List<List<LocationUpdate.Success>>?
        get() = when (this) {
            RestoredPlannedSession -> UiTestFixtures.plannedSessionFixes
            PlannedSessionOffRoute -> UiTestFixtures.plannedSessionFixesOffRoute
            else -> null
        }

    /**
     * The wall clock of a scenario whose streak would otherwise depend on the day the test runs, in UTC; null in the
     * others, which keep the real clock and time zone.
     */
    internal val fixedNowEpochMillis: Long?
        get() = when {
            streakLastActiveDaysAgo != null -> UiTestFixtures.STREAK_NOW_EPOCH_MILLIS
            seedsTwoMonths -> UiTestFixtures.AFTER_TWO_MONTHS_EPOCH_MILLIS
            else -> null
        }

    /** Whether the location fake's walk waits for the release of the held call; only [RouteEndReached]. */
    internal val holdsWalkUntilRelease: Boolean get() = this == RouteEndReached

    /**
     * How many days before today the last day of the seeded streak is; null in a scenario without a streak.
     */
    internal val streakLastActiveDaysAgo: Int?
        get() = when (this) {
            StreakNotNear -> 0
            StreakEndsTomorrow -> 5
            StreakEndsToday -> 6
            FailedDelete, DeleteTwice, HistoryWithSnapshot, GenerateTwice, RouteThroughPins, GenerateThenReset,
            HistoryOverTwoMonths, RepeatRouteNear, RepeatRouteTooFar, FinishTwice, RouteEndReached,
            RestoredPausedSession, FailedSavesAtStop, RestoredPlannedSession, PlannedSessionOffRoute,
            HeldSessionRead, NoConnectionThenRoute, FailedSessionSave, LocationIssueThenFailedSessionSave,
            NoLocationAtFirst,
            PausedSessionInRoomStore, RoomStoredSession, ClearedRoomSessionStore, PlannedRouteInRoomStore,
            RoomStoredRoutePlan, NoProfile, FailedThemeWrite, ThemeInUserDefaults, StoredTheme -> null
        }

    /** Whether the first `saveActivity` throws; only [FailedSavesAtStop]. */
    internal val firstSaveFails: Boolean get() = this == FailedSavesAtStop

    /** Whether the profile fake holds [UiTestFixtures.profile] from the start; every scenario but [NoProfile]. */
    internal val seedsProfile: Boolean get() = this != NoProfile
}

/** When the location fake reports the location unavailable, each time after the release of the held call. */
internal enum class UiTestLocationIssue {
    /** Every collection: one fix, the issue, one more fix. */
    AfterTheFirstFix,

    /** The first collection: the issue alone. Every later one: one fix. */
    InsteadOfTheFirstFix
}

/** What a scenario's session store holds at launch, and when its saves throw. */
internal enum class UiTestSessionStore {
    /** Nothing stored; every save succeeds. */
    Empty,

    /** Holds [UiTestFixtures.pausedSession], as an app killed while paused leaves it; every save succeeds. */
    StoresPausedSession,

    /** Holds [UiTestFixtures.pausedSession]; a save of a Paused session throws once a Tracking one was saved. */
    StoresPausedSessionAndFailsAtStop,

    /** Holds [UiTestFixtures.plannedSession]; every save succeeds. */
    StoresPlannedSession,

    /** Nothing stored; every save throws. */
    FailsEverySave,

    /** Nothing stored; every save after the location fake has reported its issue throws. */
    FailsSavesAfterLocationIssue,

    /** The production (Room) store, its content replaced by [UiTestFixtures.pausedSession] at launch. */
    ProductionReplacedByPausedSession,

    /** The production (Room) store, read and written as it is. */
    ProductionAsStored,

    /** The production (Room) store, cleared at launch. */
    ProductionCleared;

    /** The production store's use for the three `Production` values; null for the in-memory fake. */
    val production: UiTestProductionSessionStore?
        get() = when (this) {
            Empty, StoresPausedSession, StoresPausedSessionAndFailsAtStop, StoresPlannedSession, FailsEverySave,
            FailsSavesAfterLocationIssue -> null
            ProductionReplacedByPausedSession -> UiTestProductionSessionStore.ReplacedByPausedSession
            ProductionAsStored -> UiTestProductionSessionStore.AsStored
            ProductionCleared -> UiTestProductionSessionStore.Cleared
        }
}

/**
 * How a scenario uses the production (Room) session store instead of the in-memory fake, so that a session
 * outlives the process. Only the session store is production here; location, directions, history, profile and the
 * tracking service launcher stay the scenario's fakes, and so do the route draft and the theme unless the scenario
 * names [UiTestProductionRouteDraftStore] or [UiTestProductionThemeMode].
 */
internal enum class UiTestProductionSessionStore {
    /** Read and written as it is. */
    AsStored,

    /** Before its first use in a launch, what is stored is replaced by [UiTestFixtures.pausedSession]. */
    ReplacedByPausedSession,

    /** Before its first use in a launch, what is stored is cleared. */
    Cleared
}

/** How a scenario uses the production (Room) route-draft store instead of the in-memory fake. */
internal enum class UiTestProductionRouteDraftStore {
    /** Read and written as it is. */
    AsStored,

    /** Before its first use in a launch, what is stored is cleared. */
    Cleared
}

/** How a scenario uses the production theme repository (user defaults) instead of the in-memory fake. */
internal enum class UiTestProductionThemeMode {
    /** Read and written as it is. */
    AsStored,

    /** What is stored is cleared at launch, before the repository is created and reads it. */
    Cleared
}

/** The repository call a scenario holds until [UiTestControls.releaseHeldCalls]. */
internal enum class UiTestHeldCall { Delete, Directions, Save, Load }
