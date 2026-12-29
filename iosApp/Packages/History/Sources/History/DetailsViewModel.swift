//
//  DetailsViewModel.swift
//  History
//

import Foundation
import SharedKit

@MainActor
public class DetailsViewModel: ObservableObject {
    @Published public private(set) var activity: ActivityRecord?
    /// What the map draws of `activity`; set before it.
    private(set) var mapPlan: DetailsMapPlan?
    @Published public private(set) var isLoading = true
    @Published public private(set) var errorMessage: String?

    private let activityId: Int64
    private let activityHistoryRepository: ActivityHistoryRepository
    private let snapshotFileDeleter: SnapshotFileDeleter
    // Set synchronously before the delete `Task` starts, so a second confirmation that
    // arrives while the first delete is in flight is ignored (as Android's
    // `DetailsViewModel.isDeleteStarted`). Cleared when the delete fails, to allow a retry.
    private var isDeleteStarted = false
    private let repeatRouteUseCase: RepeatRouteUseCase
    /// True while the line is prepared: a second tap must not open Route twice.
    private var isRepeatStarted = false

    public init(
        activityId: Int64,
        activityHistoryRepository: ActivityHistoryRepository = KoinHelper().getActivityHistoryRepository(),
        snapshotFileDeleter: SnapshotFileDeleter = KoinHelper().snapshotFileDeleter(),
        repeatRouteUseCase: RepeatRouteUseCase = KoinHelper().repeatRouteUseCase
    ) {
        self.activityId = activityId
        self.activityHistoryRepository = activityHistoryRepository
        self.snapshotFileDeleter = snapshotFileDeleter
        self.repeatRouteUseCase = repeatRouteUseCase

        Task {
            do {
                let loaded = try await activityHistoryRepository.getActivity(id: activityId)
                // Off the main actor: it goes through a path of many thousand points.
                mapPlan = await Task.detached { loaded.map { DetailsMapPlan(activity: $0) } }.value
                activity = loaded
            } catch {
                errorMessage = HistoryErrorMessage.general
            }
            isLoading = false
        }
    }

    /// Deletes the activity, then its snapshot file, then calls `onDeleted` once. A failed
    /// delete keeps both, shows an error and does not call `onDeleted`.
    public func onDeleteConfirmed(onDeleted: @escaping () -> Void) {
        guard !isDeleteStarted else { return }
        isDeleteStarted = true
        Task {
            do {
                try await activityHistoryRepository.deleteActivity(id: activityId)
            } catch {
                isDeleteStarted = false
                errorMessage = HistoryErrorMessage.general
                return
            }
            await snapshotFileDeleter.deleteBestEffort(storedPath: activity?.snapshotFilePath)
            onDeleted()
        }
    }

    /// Leaves the activity's route for the Route screen, then calls `onReady` once.
    public func onRepeatRouteClicked(onReady: @escaping () -> Void) {
        guard !isRepeatStarted, let activity else { return }
        isRepeatStarted = true
        Task {
            defer { isRepeatStarted = false }
            do {
                if try await repeatRouteUseCase.invoke(activity: activity).boolValue { onReady() }
            } catch {
                // Only a cancellation reaches here (the use case's `@Throws`): nothing was requested.
            }
        }
    }

    public func onErrorDismissed() {
        errorMessage = nil
    }
}
