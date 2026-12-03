//
//  FakeBackgroundTaskClient.swift
//  TrackingTests
//

@testable import Tracking

@MainActor
final class FakeBackgroundTaskClient: BackgroundTaskClient {
    private(set) var begun: [Int] = []
    private(set) var ended: [Int] = []

    func begin() -> Int {
        begun.append(begun.count + 1)
        return begun.count
    }

    func end(_ identifier: Int) {
        ended.append(identifier)
    }
}
