//
//  SessionEndedNotifierTests.swift
//  TrackingTests
//
//  The app-scope collector of "the session ended by itself", over a real TrackingSessionManager and fakes of the
//  notification center and of the UIKit background task: what is posted, when, and when it is removed.
//

import DesignSystem
import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class SessionEndedNotifierTests: TrackingTestCase {

    /// A fix on the plan's last point (the plan is a closed loop, so it is also the start).
    private static let endUpdate: any LocationUpdate = LocationUpdateSuccess(
        coordinates: TrackingFixtures.startPoint,
        speedMetersPerSecond: nil,
        accuracyMeters: KotlinFloat(value: 5)
    )

    /// Every rig names the locale of the body (D9 of docs/epics/locale-formatted-metrics.md): en_IE is metric, en_US
    /// shows miles, so the two cases below differ whatever the simulator's own locale is.
    private static let irish = Locale(identifier: "en_IE")
    private static let american = Locale(identifier: "en_US")

    private struct Rig {
        let subject: TrackingSubject
        let center: FakeNotificationCenterClient
        let backgroundTasks: FakeBackgroundTaskClient
        let notifier: SessionEndedNotifier
    }

    private func makeRig(
        updates: [any LocationUpdate],
        center: FakeNotificationCenterClient = FakeNotificationCenterClient(status: .authorized),
        locale: Locale = SessionEndedNotifierTests.irish
    ) -> Rig {
        let subject = makeSubject(updates: updates)
        let backgroundTasks = FakeBackgroundTaskClient()
        let notifier = SessionEndedNotifier(
            trackingSessionManager: subject.trackingSessionManager,
            notificationCenter: center,
            backgroundTasks: backgroundTasks,
            locale: { locale }
        )
        notifier.start()
        return Rig(subject: subject, center: center, backgroundTasks: backgroundTasks, notifier: notifier)
    }

    func test_routeEnd_postsOneNotificationWithDistanceAndTime() async {
        let rig = makeRig(updates: [TrackingFixtures.movingUpdates[0], Self.endUpdate])
        let viewModel = rig.subject.viewModel

        viewModel.onStartClicked()

        await waitUntil { !rig.center.posted.isEmpty }
        await Task.yield()
        let expectedBody = expectedBody(of: rig, for: Self.irish)
        XCTAssertEqual(
            rig.center.posted,
            [.init(identifier: "session-ended-by-itself", title: "Route completed", body: expectedBody)]
        )
        XCTAssertEqual(rig.backgroundTasks.begun, [1], "The post runs inside a background task")
        XCTAssertEqual(rig.backgroundTasks.ended, [1], "The background task is ended")
        XCTAssertEqual(rig.notifier.lastPostOutcome, .posted)
    }

    func test_routeEnd_formatsTheBodyForTheLocaleItIsGiven() async {
        let rig = makeRig(updates: [TrackingFixtures.movingUpdates[0], Self.endUpdate], locale: Self.american)

        rig.subject.viewModel.onStartClicked()

        await waitUntil { !rig.center.posted.isEmpty }
        await Task.yield()
        let body = rig.center.posted.first?.body
        XCTAssertEqual(body, expectedBody(of: rig, for: Self.american))
        XCTAssertTrue(
            body?.contains(" mi in ") == true,
            "The en_US body does not show miles: \(body ?? "nothing posted")"
        )
    }

    /// The body the notifier posts for the rig's Finished session, formatted with DesignSystem's MetricsFormat.
    private func expectedBody(of rig: Rig, for locale: Locale) -> String {
        let finished = rig.subject.trackingSessionManager.currentState.value as? TrackingStateFinished
        let format = MetricsFormat(locale: locale)
        return "\(format.distance(meters: finished?.metrics.distanceMeters ?? -1)) in "
            + "\(format.elapsedTime(milliseconds: finished?.metrics.elapsedMillis ?? -1)). Tap to save it."
    }

    func test_stop_postsNothing() async {
        let rig = makeRig(updates: TrackingFixtures.movingUpdates)
        let viewModel = rig.subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }

        viewModel.onStopClicked()

        await waitUntil { rig.subject.trackingSessionManager.currentState.value is TrackingStateFinished }
        await Task.yield()
        XCTAssertTrue(rig.center.posted.isEmpty)
        XCTAssertTrue(rig.backgroundTasks.begun.isEmpty)
    }

    func test_discard_postsNothing() async {
        let rig = makeRig(updates: TrackingFixtures.movingUpdates)
        let viewModel = rig.subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { viewModel.currentPath.count == TrackingFixtures.movingPath.count }

        viewModel.onDiscardClicked()

        await waitUntil { rig.subject.trackingSessionManager.currentState.value is TrackingStateIdle }
        await Task.yield()
        XCTAssertTrue(rig.center.posted.isEmpty)
        XCTAssertTrue(rig.backgroundTasks.begun.isEmpty)
    }

    func test_leavingFinished_removesTheNotification() async {
        let rig = makeRig(updates: [TrackingFixtures.movingUpdates[0], Self.endUpdate])
        let viewModel = rig.subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { rig.center.delivered.count == 1 }
        XCTAssertTrue(rig.center.removedIdentifiers.isEmpty, "Nothing is removed while the session is Finished or Idle")

        viewModel.onDiscardClicked()

        await waitUntil { rig.center.delivered.isEmpty }
        XCTAssertEqual(rig.center.removedIdentifiers, [["session-ended-by-itself"]])
    }

    func test_aSessionThatLeavesFinishedWhileTheAuthorizationIsRead_postsNothing() async {
        let center = FakeNotificationCenterClient(status: .authorized, holdsAuthorization: true)
        let rig = makeRig(updates: [TrackingFixtures.movingUpdates[0], Self.endUpdate], center: center)
        let viewModel = rig.subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { center.isWaitingForAuthorization }

        viewModel.onDiscardClicked()
        await waitUntil { rig.subject.trackingSessionManager.currentState.value is TrackingStateIdle }
        center.releaseAuthorization()

        await waitUntil { !rig.backgroundTasks.ended.isEmpty }
        XCTAssertTrue(center.posted.isEmpty, "Posted for a session discarded while the authorization was read")
        XCTAssertNil(rig.notifier.lastPostOutcome, "No outcome for a post that was not made, as on Android")
    }

    func test_theSameSessionStillFinishedAfterTheAuthorizationIsRead_isPosted() async {
        let center = FakeNotificationCenterClient(status: .authorized, holdsAuthorization: true)
        let rig = makeRig(updates: [TrackingFixtures.movingUpdates[0], Self.endUpdate], center: center)
        rig.subject.viewModel.onStartClicked()
        await waitUntil { center.isWaitingForAuthorization }

        center.releaseAuthorization()

        await waitUntil { center.delivered.count == 1 }
        XCTAssertEqual(rig.notifier.lastPostOutcome, .posted)
    }

    func test_aSessionThatLeavesFinishedWhileTheNotificationIsAdded_leavesNoNotification() async {
        let center = FakeNotificationCenterClient(status: .authorized, holdsAdd: true)
        let rig = makeRig(updates: [TrackingFixtures.movingUpdates[0], Self.endUpdate], center: center)
        let viewModel = rig.subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { center.isWaitingInAdd }

        viewModel.onDiscardClicked()
        await waitUntil { rig.subject.trackingSessionManager.currentState.value is TrackingStateIdle }
        center.releaseAdd()

        await waitUntil { center.posted.count == 1 && center.delivered.isEmpty }
        XCTAssertTrue(center.delivered.isEmpty, "The notification of a discarded session stays")
    }

    func test_start_twice_collectsOnce() async {
        let rig = makeRig(updates: [TrackingFixtures.movingUpdates[0], Self.endUpdate])
        rig.notifier.start()
        let viewModel = rig.subject.viewModel
        viewModel.onStartClicked()
        await waitUntil { rig.center.delivered.count == 1 }

        viewModel.onDiscardClicked()

        await waitUntil { !rig.center.removedIdentifiers.isEmpty }
        await Task.yield()
        XCTAssertEqual(rig.center.removedIdentifiers.count, 1, "One collection of the state, not two")
    }

    func test_denied_postsNothingAndThrowsNothing() async {
        let rig = makeRig(
            updates: [TrackingFixtures.movingUpdates[0], Self.endUpdate],
            center: FakeNotificationCenterClient(status: .denied)
        )
        let viewModel = rig.subject.viewModel

        viewModel.onStartClicked()

        await waitUntil { !rig.backgroundTasks.ended.isEmpty }
        XCTAssertTrue(rig.center.posted.isEmpty)
        XCTAssertEqual(rig.backgroundTasks.begun, rig.backgroundTasks.ended, "The task ends on this path too")
        // The view model reads the Finished state on its own task, which may come after the notifier's post ended.
        await waitUntil { viewModel.canFinish }
        XCTAssertTrue(viewModel.canFinish, "The Finish card is still there")
        XCTAssertEqual(rig.notifier.lastPostOutcome, .notAuthorized)
    }

    func test_aFailedPost_endsTheBackgroundTask() async {
        let rig = makeRig(
            updates: [TrackingFixtures.movingUpdates[0], Self.endUpdate],
            center: FakeNotificationCenterClient(status: .authorized, failsToPost: true)
        )

        rig.subject.viewModel.onStartClicked()

        await waitUntil { !rig.backgroundTasks.ended.isEmpty }
        XCTAssertTrue(rig.center.posted.isEmpty)
        XCTAssertEqual(rig.backgroundTasks.begun, rig.backgroundTasks.ended)
        XCTAssertEqual(rig.notifier.lastPostOutcome, .failed)
    }
}
