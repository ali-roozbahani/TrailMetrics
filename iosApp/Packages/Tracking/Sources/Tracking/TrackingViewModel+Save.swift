//
//  TrackingViewModel+Save.swift
//  Tracking
//
//  Save of the stop sheet and Finish of the finish card: one picture of the map, one activity, then the stored session
//  is removed. A failed save keeps the session, its stored copy and the picture for the retry.
//

import SharedKit

extension TrackingViewModel {

    /// From the tap on Save or Finish on; it ends only when the save fails (the screen leaves after one that succeeds).
    public var isSaveRunning: Bool { isTakingPicture || isSessionSaved }

    /// Save or Finish. `requestPicture` is called when the map has to take a picture, which then goes to
    /// `onFinishClicked`; a retry after a failed save uses the picture of the first try. Does nothing while a save or a
    /// discard runs, while the profile is loading, or when the session cannot be saved.
    public func onSaveClicked(requestPicture: () -> Void, onSaved: @escaping () -> Void) {
        guard !isStopSheetBusy, !isDiscardingFinished, !isWaitingForUserProfile else { return }
        guard trackingState.canBeSaved() else { return }
        if let pictureForRetry {
            onFinishClicked(snapshotFilePath: pictureForRetry, onSaved: onSaved)
        } else {
            isTakingPicture = true
            requestPicture()
        }
    }

    /// Saves the session, a Finished or a Paused one, as it is, with the picture at `snapshotFilePath`.
    public func onFinishClicked(snapshotFilePath: String?, onSaved: @escaping () -> Void) {
        isTakingPicture = false
        guard !isSessionSaved else { return }
        guard trackingState.canBeSaved(), let metrics = trackingState.sessionMetrics() else {
            // No session to save, so nothing will use the picture.
            discardPicture(snapshotFilePath)
            return
        }
        if snapshotFilePath != pictureForRetry { dropPictureForRetry() }
        pictureForRetry = snapshotFilePath
        guard !isWaitingForUserProfile else { return }

        // A restored session has no start time of this instance: the manager holds the stored one. A session
        // stored by an older version has none, so this is an estimate, as on Android.
        let startedAtEpochMillis = trackingSessionManager.sessionDetails.value?.startedAtEpochMillis?.int64Value
            ?? clock.nowMillis() - metrics.elapsedMillis
        isSessionSaved = true
        // The Live Activity's Resume does not see this ViewModel: the manager holds it back while the save runs.
        trackingSessionManager.sessionSave.begin()
        Task {
            defer { trackingSessionManager.sessionSave.end() }
            do {
                var userProfile = loadedUserProfile
                if userProfile == nil { userProfile = try await readUserProfileAgain() }
                guard let userProfile else {
                    isSessionSaved = false
                    emit(.showError(RouteUiErrorGeneral.shared))
                    return
                }
                _ = try await saveActivityUseCase.invoke(
                    activityType: activityType,
                    plannedRoutePoints: plannedRoutePoints,
                    metrics: metrics,
                    weightKg: userProfile.weightKg,
                    startedAtEpochMillis: startedAtEpochMillis,
                    snapshotFilePath: snapshotFilePath
                )
            } catch {
                isSessionSaved = false
                emit(.showError(RouteUiErrorGeneral.shared))
                return
            }
            // The picture is the activity's now.
            pictureForRetry = nil
            // Before the clear: the Idle state after it has no totals.
            endLiveActivity()
            // Only now is the recorded data safe elsewhere; a failed save above keeps the stored session.
            await clearSavedSession()
            syncWithManager()
            onSaved()
        }
    }

    /// Removes the file of a kept picture that no retry will use.
    func dropPictureForRetry() {
        discardPicture(pictureForRetry)
        pictureForRetry = nil
    }

    private var isWaitingForUserProfile: Bool { loadedUserProfile == nil && isLoadingUserProfile }

    private func discardPicture(_ path: String?) {
        guard let path else { return }
        // File access: off the main actor.
        Task.detached { discardSnapshotFile(atPath: path) }
    }

    /// The activity is saved whatever happens here, so a failure never makes the save look failed: a retry would save
    /// it twice. The manager logs a failing store and ends the session in memory.
    private func clearSavedSession() async {
        do {
            try await trackingSessionManager.clearSavedSession()
        } catch {
            emit(.showError(RouteUiErrorGeneral.shared))
        }
    }
}
