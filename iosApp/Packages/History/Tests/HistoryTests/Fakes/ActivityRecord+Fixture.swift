//
//  ActivityRecord+Fixture.swift
//  HistoryTests
//

import Foundation
import SharedKit

extension ActivityRecord {
    static func fixture(
        id: Int64,
        startedAtEpochMillis: Int64 = 1_000,
        snapshotFilePath: String? = nil,
        plannedRoutePoints: [Coordinates] = [],
        actualPath: [Coordinates] = [],
        actualPathSegmentStarts: [Int32] = []
    ) -> ActivityRecord {
        ActivityRecord(
            id: id,
            activityType: .running,
            startedAtEpochMillis: startedAtEpochMillis,
            endedAtEpochMillis: startedAtEpochMillis + 60_000,
            distanceMeters: 250,
            durationMillis: 60_000,
            averageSpeedMetersPerSecond: KotlinFloat(value: 4.2),
            calories: KotlinDouble(value: 18),
            plannedRoutePoints: plannedRoutePoints,
            actualPath: actualPath,
            snapshotFilePath: snapshotFilePath,
            actualPathSegmentStarts: actualPathSegmentStarts.map { KotlinInt(value: $0) }
        )
    }
}
