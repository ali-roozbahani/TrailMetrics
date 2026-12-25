//
//  FakeThemeModeRepository.swift
//  TestSupport
//

import Foundation
import SharedKit

/// `themeMode` answers `value` only: `for await` on it stops the test (see `ReadOnlyStateFlow`).
public final class FakeThemeModeRepository: NSObject, ThemeModeRepository {

    /// What a failing write throws, standing in for a storage failure.
    public struct StorageError: Error {}

    private let lock = NSLock()
    private var mode: ThemeMode?
    private var recordedModes: [ThemeMode] = []
    private var isFailingStorage = false
    private var isHoldingWrites = false
    private var heldWrites: [CheckedContinuation<Void, Never>] = []

    /// - Parameter mode: the stored mode; nil stands for a first read that is not done.
    public init(mode: ThemeMode? = .system) {
        self.mode = mode
    }

    /// Every mode stored with `setThemeMode`, in order.
    public var savedModes: [ThemeMode] {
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

    public var themeMode: SkieSwiftOptionalStateFlow<ThemeMode> {
        let flow = ReadOnlyStateFlow { [self] in lock.withLock { mode }?.toKotlinEnum() }
        return SkieSwiftOptionalStateFlow(SkieKotlinOptionalStateFlow(flow))
    }

    // swiftlint:disable:next identifier_name - SKIE-mandated name for Kotlin `suspend fun setThemeMode`
    public func __setThemeMode(mode newMode: ThemeMode) async throws {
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
