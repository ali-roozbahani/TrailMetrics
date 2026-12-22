//
//  RouteViewModelStreakTests.swift
//  RouteTests
//

@testable import Route
import SharedKit
import TestSupport
import XCTest

/// `streak` on the real `ObserveStreakUseCase`. A live streak's flow waits for midnight and never completes, so these
/// tests collect it in a task that they cancel.
@MainActor
final class RouteViewModelStreakTests: XCTestCase {
    private nonisolated static let day: Int64 = 86_400_000
    /// 1970-04-11, 00:00 UTC.
    private nonisolated static let today: Int64 = 100 * day

    func test_streak_beforeItIsObserved_isNil() {
        XCTAssertNil(makeSubject(startedDaysAgo: [0]).viewModel.streak)
    }

    func test_observeStreak_publishesTheDaysAndTheDeadline() async {
        let subject = makeSubject(startedDaysAgo: [5, 6, 8])

        await observing(subject.viewModel) {
            await waitUntil { subject.viewModel.streak == Streak(activeDays: 3, deadline: .endsTomorrow) }
        }
    }

    func test_observeStreak_whileCollecting_followsTheNextDay() async {
        let subject = makeSubject(startedDaysAgo: [4], now: Self.today + Self.day - 1)

        await observing(subject.viewModel) {
            await waitUntil { subject.viewModel.streak?.deadline == .notNear }
            subject.clock.setNowMillis(Self.today + Self.day)
            await waitUntil { subject.viewModel.streak?.deadline == .endsTomorrow }
        }
    }

    func test_observeStreak_again_readsTheClockAgainAndKeepsTheLastValueUntilThen() async {
        let subject = makeSubject(startedDaysAgo: [5])
        await observing(subject.viewModel) {
            await waitUntil { subject.viewModel.streak?.deadline == .endsTomorrow }
        }
        subject.clock.setNowMillis(Self.today + 2 * Self.day)
        XCTAssertEqual(subject.viewModel.streak?.deadline, .endsTomorrow)

        // Over on the seventh day.
        await observing(subject.viewModel) {
            await waitUntil { subject.viewModel.streak == nil }
        }
    }

    func test_reset_keepsTheStreak() async {
        let subject = makeSubject(startedDaysAgo: [0])
        await observing(subject.viewModel) {
            await waitUntil { subject.viewModel.streak != nil }
        }

        subject.viewModel.onResetClicked()

        XCTAssertEqual(subject.viewModel.streak, Streak(activeDays: 1, deadline: .notNear))
    }

    func test_observeStreak_whenTheHistoryCannotBeRead_hidesTheStreak() async {
        let repository = FakeActivityHistoryRepository(isObserveFailing: true)
        let viewModel = makeViewModel(observeStreakUseCase: makeObserveStreakUseCase(repository: repository))
        viewModel.streak = Streak(activeDays: 1, deadline: .notNear)

        // Completes: without a streak there is no midnight to wait for.
        await viewModel.observeStreak()

        XCTAssertNil(viewModel.streak)
    }

    func test_pillTexts_forOneAndMoreDaysAndEachDeadline() {
        XCTAssertEqual(Streak(activeDays: 1, deadline: .notNear).activeDaysText, "1 active day")
        XCTAssertEqual(Streak(activeDays: 5, deadline: .notNear).activeDaysText, "5 active days")
        XCTAssertNil(Streak(activeDays: 5, deadline: .notNear).warningText)
        XCTAssertEqual(Streak(activeDays: 5, deadline: .endsTomorrow).warningText, "Ends tomorrow")
        XCTAssertEqual(Streak(activeDays: 5, deadline: .endsToday).warningText, "Ends today")
    }

    // MARK: - Steps

    private struct Subject {
        let viewModel: RouteViewModel
        let clock: FakeClock
    }

    private func makeSubject(startedDaysAgo: [Int64], now: Int64 = today) -> Subject {
        let clock = FakeClock(nowMillis: now)
        let activities = startedDaysAgo.map { activity(startedAt: Self.today - $0 * Self.day) }
        let repository = FakeActivityHistoryRepository(emissions: [activities])
        return Subject(
            viewModel: makeViewModel(
                observeStreakUseCase: makeObserveStreakUseCase(repository: repository, clock: clock)
            ),
            clock: clock
        )
    }

    /// Runs `steps` while `observeStreak()` collects, then ends the collection as the screen's `.task` does.
    private func observing(_ viewModel: RouteViewModel, _ steps: () async -> Void) async {
        let observation = Task { await viewModel.observeStreak() }
        await steps()
        observation.cancel()
        await observation.value
    }

    private func activity(startedAt: Int64) -> ActivityRecord {
        ActivityRecord(
            id: startedAt,
            activityType: .running,
            startedAtEpochMillis: startedAt,
            endedAtEpochMillis: startedAt + 60_000,
            distanceMeters: 250,
            durationMillis: 60_000,
            averageSpeedMetersPerSecond: nil,
            calories: nil,
            plannedRoutePoints: [],
            actualPath: [],
            snapshotFilePath: nil,
            actualPathSegmentStarts: []
        )
    }
}
