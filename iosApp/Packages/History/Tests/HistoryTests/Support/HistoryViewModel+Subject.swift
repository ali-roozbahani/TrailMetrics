//
//  HistoryViewModel+Subject.swift
//  HistoryTests
//

import History
import SharedKit
import TestSupport

extension HistoryViewModel {
    /// A ViewModel whose repository and use case are backed by `repository`; its snapshot file deleter is a fake
    /// unless `snapshotFileDeleter` is given.
    static func subject(
        repository: FakeActivityHistoryRepository,
        snapshotFileDeleter: SnapshotFileDeleter = FakeSnapshotFileDeleter()
    ) -> HistoryViewModel {
        HistoryViewModel(
            activityHistoryRepository: repository,
            observeActivitiesUseCase: ObserveActivitiesUseCase(activityHistoryRepository: repository),
            snapshotFileDeleter: snapshotFileDeleter
        )
    }
}
