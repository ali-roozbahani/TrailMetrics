//
//  TrackingDrawnPathTests.swift
//  TrackingTests
//
//  design/tracking/spec.md, "Drawing on the route": near the planned route the map shows the session on it, away from
//  it (tracking.off-route) where it was recorded; the recorded path and the numbers stay the real ones in both.
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class TrackingDrawnPathTests: TrackingTestCase {

    private static let routeLongitude = 4.89
    /// North, straight on from the start point.
    private static let route = [
        TrackingFixtures.startPoint,
        Coordinates(latitude: 52.375, longitude: routeLongitude)
    ]

    /// A session with a fix 111 m and one 222 m north of the start, both `east` degrees beside the route.
    private func makeSubject(east: Double) async -> (viewModel: TrackingViewModel, fixes: [Coordinates]) {
        let fixes = [52.371, 52.372].map { Coordinates(latitude: $0, longitude: Self.routeLongitude + east) }
        let updates = fixes.map {
            LocationUpdateSuccess(
                coordinates: $0, speedMetersPerSecond: nil, accuracyMeters: KotlinFloat(value: 5)
            )
        }
        let viewModel = makeSubject(updates: updates, plannedRoutePoints: Self.route).viewModel
        viewModel.onScreenShown()
        await waitUntil { viewModel.recordedPath.count == 3 }
        return (viewModel, fixes)
    }

    func test_besideThePlannedRoute_theLineAndTheLocationAreDrawnOnIt_andTheRecordedOnesStay() async throws {
        // About 8 m.
        let (viewModel, fixes) = await makeSubject(east: 0.00012)

        let drawn = viewModel.drawnPath.lines.flatMap(\.points)
        XCTAssertEqual(drawn.map(\.longitude).max() ?? 0, Self.routeLongitude, accuracy: 0.000_001, "The line")
        let location = try XCTUnwrap(viewModel.drawnPath.location)
        XCTAssertEqual(location.longitude, Self.routeLongitude, accuracy: 0.000_001, "The location")
        XCTAssertEqual(viewModel.recordedPath, [TrackingFixtures.startPoint] + fixes)
        let metrics = try XCTUnwrap(viewModel.currentMetrics)
        XCTAssertEqual(metrics.path, viewModel.recordedPath)
        // The way to the first fix and on, as recorded; on the route it would be 222.4 m.
        XCTAssertGreaterThan(metrics.distanceMeters, 222.6)
        XCTAssertEqual(try XCTUnwrap(viewModel.drawnPath.pathDirection).doubleValue, 0, accuracy: 0.1)
    }

    /// tracking.off-route.
    func test_awayFromThePlannedRoute_theLineAndTheLocationAreAtTheRecordedPlaces() async {
        // About 80 m.
        let (viewModel, fixes) = await makeSubject(east: 0.0012)

        XCTAssertFalse(viewModel.drawnPath.isOnRoute)
        XCTAssertEqual(viewModel.drawnPath.location, fixes[1])
        XCTAssertEqual(Array(viewModel.drawnPath.lines.flatMap(\.points).suffix(2)), fixes)
    }
}
