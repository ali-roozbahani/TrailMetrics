//
//  TrackingMapCoordinatorTests+Size.swift
//  TrackingTests
//
//  design/tracking/spec.md, "Behaviour": the arrow and the lines scale with the zoom.
//

import GoogleMaps
import SharedKit
import TestSupport
@testable import Tracking
import XCTest

extension TrackingMapCoordinatorTests {

    /// The width of the arrow's image and of the one line on the map.
    private func shownWidths(_ coordinator: TrackingMapView.Coordinator) throws -> [CGFloat] {
        [
            try XCTUnwrap(coordinator.arrow.marker?.icon).size.width,
            try XCTUnwrap(coordinator.lines.planned).strokeWidth
        ]
    }

    private func drawLine(_ coordinator: TrackingMapView.Coordinator) {
        let content = TrackingMapContent(
            plannedRoutePoints: TrackingFixtures.plannedRoutePoints, traveledSegment: [], recordedLines: [],
            colorScheme: .light
        )
        coordinator.lines.apply(
            trackingMapChanges(from: nil, to: content), of: content,
            colors: TrackingMapColors(colorScheme: .light), on: nil
        )
    }

    func test_theArrowAndTheLines_haveTheSizeOfTheZoom_andOfNoZoomInThePicture() async throws {
        let (coordinator, mapView) = makeMap()
        drawLine(coordinator)
        update(coordinator, mapView, request(at: here))
        XCTAssertEqual(try shownWidths(coordinator), [26, 8])
        zoomControl.zoom(by: 1)
        await waitUntil { mapView.camera.zoom == 16 }
        XCTAssertEqual(try shownWidths(coordinator)[1], 9.6, accuracy: 0.001)
        XCTAssertEqual(try shownWidths(coordinator)[0], 32)

        update(coordinator, mapView, request(at: here, mode: .threeD, isSaving: true))
        XCTAssertEqual(try shownWidths(coordinator), [26, 8])
    }

    func test_theLines_followAPinch_alsoWhileThereIsNoLocation() throws {
        let (coordinator, mapView) = makeMap()
        drawLine(coordinator)
        update(coordinator, mapView, request(at: here, isKnown: false), path: [])

        coordinator.willMove(mapView, byHand: true)
        mapView.camera = camera(at: here, zoom: 13)
        coordinator.didChange(mapView, to: mapView.camera)

        XCTAssertEqual(try XCTUnwrap(coordinator.lines.planned).strokeWidth, 4.8, accuracy: 0.001)
    }
}
