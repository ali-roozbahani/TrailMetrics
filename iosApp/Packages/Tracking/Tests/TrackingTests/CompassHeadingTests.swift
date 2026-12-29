//
//  CompassHeadingTests.swift
//  TrackingTests
//
//  design/tracking/spec.md, "Direction, 3D": the compass is followed in 3D only, while the screen is visible.
//

import SharedKit
import SwiftUI
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class CompassHeadingTests: XCTestCase {

    /// A compass whose observations are counted; each one runs until its reader stops.
    private final class Sensor: @unchecked Sendable {
        private let lock = NSLock()
        private var running: [Int: AsyncStream<KotlinDouble?>.Continuation] = [:]
        private var places: [Coordinates] = []

        var runningCount: Int { lock.withLock { running.count } }
        var startedNear: [Coordinates] { lock.withLock { places } }

        func observe(near location: Coordinates) -> AsyncStream<KotlinDouble?> {
            AsyncStream { continuation in
                let number = lock.withLock {
                    places.append(location)
                    running[places.count] = continuation
                    return places.count
                }
                continuation.onTermination = { [weak self] _ in
                    guard let self else { return }
                    self.lock.withLock { self.running[number] = nil }
                }
            }
        }

        func send(_ degrees: Double?) {
            let readers = lock.withLock { Array(running.values) }
            readers.forEach { $0.yield(degrees.map { KotlinDouble(value: $0) }) }
        }
    }

    private final class Screen: ObservableObject {
        @Published var mode = MapViewMode.twoD
        @Published var phase = ScenePhase.active
        @Published var isShown = true
        @Published var location = TrackingFixtures.startPoint
    }

    private struct ScreenView: View {
        @ObservedObject var screen: Screen
        let compass: CompassHeading

        var body: some View {
            if screen.isShown {
                Text(verbatim: "Tracking")
                    .observesCompass(compass, in: screen.mode, near: screen.location)
                    .environment(\.scenePhase, screen.phase)
            }
        }
    }

    private let sensor = Sensor()
    private let screen = Screen()
    private var window: UIWindow?

    private func openScreen() -> CompassHeading {
        let compass = CompassHeading { [sensor] in sensor.observe(near: $0) }
        // As in ScreenKeeperTests: a package test has no scene, and SwiftUI runs no task without a window.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window.rootViewController = UIHostingController(rootView: ScreenView(screen: screen, compass: compass))
        window.makeKeyAndVisible()
        self.window = window
        return compass
    }

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    func test_theCompassRunsIn3DOnly() async {
        let compass = openScreen()
        screen.mode = .threeD
        await waitUntil { self.sensor.runningCount == 1 }
        XCTAssertEqual(sensor.startedNear.count, 1, "It did not run in 2D")

        sensor.send(120)
        await waitUntil { compass.degrees == 120 }
        screen.mode = .twoD
        await waitUntil { self.sensor.runningCount == 0 }
        XCTAssertEqual(compass.degrees, 120)
    }

    func test_theCompassStopsWithTheScreenAndInTheBackground() async {
        screen.mode = .threeD
        _ = openScreen()
        await waitUntil { self.sensor.runningCount == 1 }

        screen.phase = .background
        await waitUntil { self.sensor.runningCount == 0 }
        screen.phase = .active
        await waitUntil { self.sensor.runningCount == 1 }
        screen.isShown = false
        await waitUntil { self.sensor.runningCount == 0 }
        XCTAssertEqual(sensor.startedNear.count, 2)
    }

    func test_aNewLocation_doesNotStartTheCompassAgain_andTheNextStartUsesIt() async {
        screen.mode = .threeD
        let compass = openScreen()
        await waitUntil { self.sensor.runningCount == 1 }

        let next = TrackingFixtures.movingPath[1]
        screen.location = next
        sensor.send(40)
        await waitUntil { compass.degrees == 40 }
        XCTAssertEqual(sensor.startedNear, [TrackingFixtures.startPoint])

        screen.phase = .background
        await waitUntil { self.sensor.runningCount == 0 }
        screen.phase = .active
        await waitUntil { self.sensor.runningCount == 1 }
        XCTAssertEqual(sensor.startedNear.last, next)
    }

    func test_eachHeading_isToldAtOnce_andAnUnreliableOneIsNone() async {
        let compass = CompassHeading { _ in
            AsyncStream { continuation in
                [KotlinDouble(value: 10), nil, KotlinDouble(value: 30)].forEach { continuation.yield($0) }
                continuation.finish()
            }
        }
        var told: [Double?] = []
        compass.onChange = { [weak compass] in told.append(compass?.degrees) }

        await compass.observe(near: TrackingFixtures.startPoint)

        XCTAssertEqual(told, [10, nil, 30])
    }
}
