//
//  SavedSessionOffer.swift
//  Tracking
//

import Foundation
import SharedKit

/// What the app offers for the session that `TrackingSessionManager.restore()` returned, the same rule as
/// Android's `SavedSessionOfferViewModel.offerFor`: a Paused or Finished session with a recorded path is
/// offered as the Tracking route (start point = first path point, the planned route the session was started
/// on); Idle is never offered. A Tracking one is offered too, unlike on Android: at the launch's read only the Live
/// Activity's Resume can have made it, in a process launched for that button, and no screen shows it yet.
///
/// - Parameters:
///   - plannedRoute: the route the session was started on; empty for a session stored before it was kept.
///   - fallbackActivityType: used for a session stored before the type was saved.
func savedSessionOffer(
    for restored: TrackingState,
    activityType: ActivityType?,
    plannedRoute: [Coordinates] = [],
    fallbackActivityType: ActivityType = .running
) -> AppRouteTracking? {
    let path: [Coordinates]
    switch onEnum(of: restored) {
    case .paused(let data): path = data.metrics.path
    case .finished(let data): path = data.metrics.path
    case .tracking(let data): path = data.metrics.path
    case .idle: return nil
    }
    guard let startPoint = path.first else { return nil }
    return AppRouteTracking(
        startPoint: startPoint,
        plannedRoutePoints: plannedRoute,
        selectedActivityType: activityType ?? fallbackActivityType
    )
}

/// How the app's read of the stored session stands: what `TrackingViewModel` needs from `SavedSessionOfferModel`.
@MainActor
public protocol StoredSessionReadState: AnyObject {
    /// The app is still reading: nothing starts.
    var isRestoring: Bool { get }
    /// The read failed, so a session may still be stored: a new one would replace it, and only the user starts one.
    var hasReadFailed: Bool { get }
}

/// Restores the stored tracking session once per app launch and publishes the Tracking route to offer. A Stop request
/// publishes the held session too (`observeStopRequests()`): the Live Activity's Stop can restore it before, during or
/// after the launch's read, and the stop sheet needs a Tracking screen. Both publish the one `offer`, which stays until
/// `takeOffer(isTrackingOpen:)`, so a view that is rebuilt does not lose it and only one of them opens a screen. A
/// session that ended meanwhile is neither published nor taken.
@MainActor
public final class SavedSessionOfferModel: ObservableObject, StoredSessionReadState {
    @Published public private(set) var offer: AppRouteTracking?
    /// The stored session could not be read: nothing is offered, and it stays stored for the next start.
    @Published public private(set) var restoreFailed = false
    /// As `restoreFailed`, but it stays true once the alert about it is answered, until a Stop has read the session.
    public private(set) var hasReadFailed = false
    /// True from the launch until the stored session has been read (or the read failed). Start is not
    /// offered while it is true: a session started during the read would make `restore()` return the live
    /// state without restoring, and its first save would replace the stored one. Android's `isRestoring`.
    @Published public private(set) var isRestoring: Bool

    private let trackingSessionManager: TrackingSessionManager
    private let endOrphanedLiveActivities: () async -> Void
    private var hasRestored = false

    public convenience init(trackingSessionManager: TrackingSessionManager = KoinHelper().trackingSessionManager()) {
        self.init(trackingSessionManager: trackingSessionManager) {
            await Tracking.endAllLiveActivities()
        }
    }

    convenience init(
        trackingSessionManager: TrackingSessionManager,
        endOrphanedLiveActivities: @escaping () async -> Void
    ) {
        self.init(
            trackingSessionManager: trackingSessionManager,
            endOrphanedLiveActivities: endOrphanedLiveActivities,
            isRestoring: true
        )
    }

    /// `isRestoring` is the starting value; production always starts with true (the launch). A test that
    /// needs a model whose read is over passes false.
    init(
        trackingSessionManager: TrackingSessionManager,
        endOrphanedLiveActivities: @escaping () async -> Void,
        isRestoring: Bool
    ) {
        self.trackingSessionManager = trackingSessionManager
        self.endOrphanedLiveActivities = endOrphanedLiveActivities
        self.isRestoring = isRestoring
    }

    /// Does nothing after the first call. `restore()` is a Kotlin suspend function: the store read runs
    /// off the main actor, so the main actor is only resumed with the result.
    public func restoreOnce() async {
        guard !hasRestored else { return }
        hasRestored = true
        var isReadFailed = false
        do {
            _ = try await trackingSessionManager.restore()
        } catch is CancellationError {
            // The launch task was cancelled before the read finished: nothing failed, so no alert, and
            // the next run of the task restores.
            hasRestored = false
            return
        } catch {
            isReadFailed = true
        }
        // A Live Activity that exists belongs to the ended process. It stays with a restored Paused session: its screen
        // takes it over (`TrackingLiveActivityController.update`). Any other is ended, and before `isRestoring` ends:
        // a session started after that has one of its own.
        if !isLiveSessionHeld { await endOrphanedLiveActivities() }
        // The Live Activity's Stop may have read the session the launch could not.
        if isReadFailed, !isSessionHeld {
            restoreFailed = true
            hasReadFailed = true
        } else {
            offerHeldSession()
        }
        isRestoring = false
    }

    /// Offers the held session at every Stop request, for as long as the caller's task runs. With its Tracking screen
    /// open already the offer is dropped (`takeOffer(isTrackingOpen:)`) and that screen shows the sheet.
    public func observeStopRequests() async {
        for await _ in trackingSessionManager.stopRequest {
            await MainActor.run { offerSessionToStop() }
        }
    }

    private func offerSessionToStop() {
        guard trackingSessionManager.stopRequest.value != nil else { return }
        // The Stop has read the session the launch could not.
        hasReadFailed = false
        // The alert about the failed read is up: the sheet would come up under it. Its answer offers the session.
        guard !restoreFailed else { return }
        offerHeldSession()
    }

    private func offerHeldSession() {
        let details = trackingSessionManager.sessionDetails.value
        offer = savedSessionOffer(
            for: trackingSessionManager.currentState.value,
            activityType: details?.activityType,
            plannedRoute: details?.plannedRoute ?? []
        )
    }

    /// The offer, to open as the Tracking screen, once: it is cleared. Nil when there is none, when a Tracking screen
    /// is open already, or when the session it offers ended after it was published.
    public func takeOffer(isTrackingOpen: Bool) -> AppRouteTracking? {
        defer { offer = nil }
        return isSessionHeld && !isTrackingOpen ? offer : nil
    }

    private var isLiveSessionHeld: Bool {
        trackingSessionManager.currentState.value.isLive
    }

    private var isSessionHeld: Bool {
        if case .idle = onEnum(of: trackingSessionManager.currentState.value) { return false }
        return true
    }

    public func restoreFailureAcknowledged() {
        restoreFailed = false
        offerSessionToStop()
    }
}
