//
//  LiveActivityTermination.swift
//  Tracking
//
//  Ends the app's Live Activities while the process is being terminated, so a session killed from the app switcher
//  does not leave its Live Activity behind. Force quitting does not end a Live Activity by itself (Apple Developer
//  Forums, thread 729651), and without this iOS showed the stale content of a killed Tracking session only 2 to 3
//  minutes later, whatever the stale window. `applicationWillTerminate(_:)` is where this runs: UIKit documents that
//  it may be called for an app running in the background (not suspended).
//
//  Measured by the owner on an iPhone (2026-11-29, launched from the home screen, swipe-kill from the app switcher):
//  Tracking, 4 runs: the callback ran each time ("finished in time: true"), the Live Activity was gone at once, and
//  the next launch offered the stored session with Resume. Paused and killed right after leaving the app (not yet
//  suspended): gone at once. Paused, then suspended by iOS (3 minutes, phone locked), then killed: no callback; the
//  Live Activity keeps its Paused look (held timer, Stop) until the user taps Stop or opens the app, an accepted
//  limitation (nothing on it is wrong). A killed Tracking session that gets no callback (a crash, a system kill)
//  still relies on the stale date (`TrackingLiveActivityController.staleInterval`).
//

import ActivityKit
import Foundation

/// What the ends at termination need of ActivityKit. Not on the main actor, unlike `LiveActivityClient`: at
/// termination the main thread is blocked in the wait, so anything that needs the main actor would never run.
protocol LiveActivityTerminationClient: Sendable {
    /// The ids of every Activity of `TrackingActivityAttributes` the system holds for this app.
    func existingIDs() -> [String]
    /// Ends the Activity with `id` at once, with no final content.
    func endImmediately(id: String) async
}

struct ActivityKitTerminationClient: LiveActivityTerminationClient {
    func existingIDs() -> [String] {
        Activity<TrackingActivityAttributes>.activities.map(\.id)
    }

    func endImmediately(id: String) async {
        await Activity<TrackingActivityAttributes>.activities.first { $0.id == id }?
            .end(nil, dismissalPolicy: .immediate)
    }
}

public enum LiveActivityTermination {
    /// How long the terminating main thread waits for the ends to be sent. UIKit gives
    /// `applicationWillTerminate(_:)` about 5 seconds before it kills the process.
    static let waitSeconds: TimeInterval = 2

    /// Ends every Live Activity of the app at once and returns whether that finished within `waitSeconds`.
    /// Blocks the calling thread (the main thread, in `applicationWillTerminate(_:)`) for at most that long:
    /// the process is ending, and a return before the ends are sent would let it die with them unsent. The ends
    /// run in a detached task, never on the main actor, so the wait cannot deadlock.
    @discardableResult
    public static func endAllBeforeTermination() -> Bool {
        endAllBeforeTermination(client: ActivityKitTerminationClient(), waitSeconds: waitSeconds)
    }

    /// As `endAllBeforeTermination()`, through `client`.
    static func endAllBeforeTermination(client: LiveActivityTerminationClient, waitSeconds: TimeInterval) -> Bool {
        endAll(ending: {
            for id in client.existingIDs() {
                await client.endImmediately(id: id)
            }
        }, waitSeconds: waitSeconds)
    }

    /// Runs `ending` off the main actor and waits up to `waitSeconds` for it; true when it finished in time.
    static func endAll(ending: @escaping @Sendable () async -> Void, waitSeconds: TimeInterval) -> Bool {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await ending()
            done.signal()
        }
        return done.wait(timeout: .now() + waitSeconds) == .success
    }
}
