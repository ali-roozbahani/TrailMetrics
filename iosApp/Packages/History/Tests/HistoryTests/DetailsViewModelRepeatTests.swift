//
//  DetailsViewModelRepeatTests.swift
//  HistoryTests
//
//  "Repeat route" in Detail: the activity's line is left for the Route screen, then Route opens, once.
//

import History
import SharedKit
import TestSupport
import XCTest

@MainActor
final class DetailsViewModelRepeatTests: XCTestCase {

    private let requests = RepeatRouteRequests()
    private let planned = [
        Coordinates(latitude: 52.0, longitude: 4.0), Coordinates(latitude: 52.01, longitude: 4.0)
    ]
    private let recorded = [
        Coordinates(latitude: 53.0, longitude: 5.0), Coordinates(latitude: 53.01, longitude: 5.0)
    ]

    func test_plannedRoute_isPreferredOverTheRecordedPath_andIsThereWhenRouteOpens() async {
        let viewModel = await loadedViewModel(.fixture(id: 1, plannedRoutePoints: planned, actualPath: recorded))

        var requestedWhenReady: [RepeatedRoute?] = []
        viewModel.onRepeatRouteClicked { requestedWhenReady.append(self.requests.pending.value) }
        await waitUntil { !requestedWhenReady.isEmpty }

        XCTAssertEqual(requestedWhenReady.first??.route.points.first?.coordinates, planned.first)
        XCTAssertEqual(requestedWhenReady.first??.route.points.last?.coordinates, planned.last)
        XCTAssertEqual(requestedWhenReady.first??.activityType, .running)
    }

    func test_withoutAPlannedRoute_theRecordedPathIsUsed() async {
        let viewModel = await loadedViewModel(.fixture(id: 1, actualPath: recorded))

        var readyCount = 0
        viewModel.onRepeatRouteClicked { readyCount += 1 }
        await waitUntil { readyCount == 1 }

        XCTAssertEqual(requests.pending.value?.route.points.first?.coordinates, recorded.first)
    }

    func test_doubleTap_opensRouteOnce_andALaterTapWorks() async {
        let viewModel = await loadedViewModel(.fixture(id: 1, plannedRoutePoints: planned))
        var readyCount = 0

        viewModel.onRepeatRouteClicked { readyCount += 1 }
        viewModel.onRepeatRouteClicked { readyCount += 10 }
        await waitUntil { readyCount > 0 }
        XCTAssertEqual(readyCount, 1)

        await waitUntil {
            viewModel.onRepeatRouteClicked { readyCount = 100 }
            return readyCount == 100
        }
    }

    func test_activityWithoutALine_opensNothing() async {
        let activity = ActivityRecord.fixture(id: 1, actualPath: [recorded[0]])
        XCTAssertFalse(activity.canBeRepeated)
        var viewModel = await loadedViewModel(activity)

        viewModel.onRepeatRouteClicked { XCTFail("Route opened without a line") }
        await waitUntilOnlyReference(&viewModel)

        XCTAssertNil(requests.pending.value)
    }

    private func loadedViewModel(_ activity: ActivityRecord) async -> DetailsViewModel {
        let viewModel = DetailsViewModel(
            activityId: activity.id,
            activityHistoryRepository: FakeActivityHistoryRepository(activities: [activity]),
            snapshotFileDeleter: FakeSnapshotFileDeleter(),
            repeatRouteUseCase: makeRepeatRouteUseCase(requests: requests)
        )
        await waitUntil { !viewModel.isLoading }
        return viewModel
    }
}
