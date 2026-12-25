//
//  FakeMapViewModeRepository.swift
//  TestSupport
//

import Foundation
import SharedKit

/// `mapViewMode` answers `value` only: `for await` on it stops the test (see `ReadOnlyStateFlow`).
public final class FakeMapViewModeRepository: NSObject, MapViewModeRepository {

    /// What a failing write throws, standing in for a storage failure.
    public struct StorageError: Error {}

    private let lock = NSLock()
    private var mode: MapViewMode?
    private var recordedModes: [MapViewMode] = []
    private var isFailingStorage = false
    private var isHoldingWrites = false
    private var heldWrites: [CheckedContinuation<Void, Never>] = []

    /// - Parameter mode: the stored mode; nil stands for a first read that is not done.
    public init(mode: MapViewMode? = .twoD) {
        self.mode = mode
    }

    /// Every mode stored with `setMapViewMode`, in order.
    public var savedModes: [MapViewMode] {
        lock.withLock { recordedModes }
    }

    /// Makes later writes throw `StorageError` (storing and showing nothing) or work again.
    public func setFailing(_ isFailing: Bool) {
        lock.withLock { isFailingStorage = isFailing }
    }

    /// Makes every later write wait, before it stores or fails, until `releaseWrites()`.
    public func holdWrites() {
        lock.withLock { isHoldingWrites = true }
    }

    public var heldWriteCount: Int {
        lock.withLock { heldWrites.count }
    }

    /// Stops holding and lets every held write go on.
    public func releaseWrites() {
        let continuations = lock.withLock {
            isHoldingWrites = false
            defer { heldWrites = [] }
            return heldWrites
        }
        continuations.forEach { $0.resume() }
    }

    public var mapViewMode: SkieSwiftOptionalStateFlow<MapViewMode> {
        let flow = ReadOnlyStateFlow { [self] in lock.withLock { mode }?.toKotlinEnum() }
        return SkieSwiftOptionalStateFlow(SkieKotlinOptionalStateFlow(flow))
    }

    // swiftlint:disable:next identifier_name - SKIE-mandated name for Kotlin `suspend fun setMapViewMode`
    public func __setMapViewMode(mode newMode: MapViewMode) async throws {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let mustWait = lock.withLock {
                guard isHoldingWrites else { return false }
                heldWrites.append(continuation)
                return true
            }
            if !mustWait { continuation.resume() }
        }
        try lock.withLock {
            if isFailingStorage { throw StorageError() }
            recordedModes.append(newMode)
            mode = newMode
        }
    }
}
