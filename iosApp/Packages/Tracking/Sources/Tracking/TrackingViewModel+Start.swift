//
//  TrackingViewModel+Start.swift
//  Tracking
//
//  Recording starts when the screen opens (design/tracking/spec.md, tracking.waiting). When no location can be had, the
//  empty session is ended and the screen offers Start (tracking.not-started).
//

import SharedKit

extension TrackingViewModel {

    /// The session records, but no location has come yet (`domain`'s rule).
    public var isWaitingForFirstFix: Bool { trackingState.isWaitingForFirstFix() }

    /// Pause has its place while recording, also while it cannot be used yet (`canPause`).
    public var isPauseShown: Bool { controls.canPause && startFailure == nil }

    /// The View calls this when it appears and when the read of the stored session ends. Starts recording once per
    /// screen, however often SwiftUI rebuilds the view: not on a screen opened for a restored session, not while the
    /// stored session is read, and not over a session that is held. When that read failed, the screen offers Start.
    public func onScreenShown() {
        guard !isAutomaticStartUsed, !opensRestoredSession, !storedSessionReadState.isRestoring else { return }
        isAutomaticStartUsed = true
        // A session restored a moment ago may not have reached `trackingState`, which `onStartClicked()` checks.
        syncWithManager()
        if storedSessionReadState.hasReadFailed, canStart {
            startFailure = RouteUiErrorGeneral.shared
            return
        }
        onStartClicked()
    }

    /// The manager reported that the location cannot be had. Before the first fix there is nothing to keep: the session
    /// ends unsaved and the screen stays, to try again. After it the recording goes on and the user is told.
    func onLocationIssue(_ issue: RouteError) {
        // The empty session is ending already; a second discard could meet the next Start's session.
        guard startFailure == nil else { return }
        // The manager's state, not the observed one: a fix may have come meanwhile.
        guard trackingSessionManager.currentState.value.isWaitingForFirstFix(), !isDiscarding else {
            emit(.showError(issue.toUiError()))
            return
        }
        // First: the discard passes through Finished, which must not show the finish card (`canFinish`).
        startFailure = issue.toUiError()
        endLiveActivity()
        Task {
            await clearStoredSession()
            syncWithManager()
        }
    }

    /// The location updates report a refused permission once, while `locationIssues` waits for three reports in a row,
    /// so it never tells. The current location fails with the refusal itself, after the user's answer when the system
    /// has to ask.
    func watchForRefusedPermission() {
        refusedPermissionWatch?.cancel()
        refusedPermissionWatch = Task { [weak self, getCurrentLocationUseCase] in
            do {
                _ = try await getCurrentLocationUseCase.invoke()
            } catch {
                // Any other failure is the updates' to report, through `locationIssues`.
                guard let refusal = error.underlyingRouteError as? RouteError.MissingLocationPermission,
                      let self, !Task.isCancelled,
                      trackingSessionManager.currentState.value.isWaitingForFirstFix() else { return }
                onLocationIssue(refusal)
            }
        }
    }
}
