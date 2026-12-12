//
//  FakeThemeModeRepository.swift
//  TestSupport
//

import Foundation
import SharedKit

/// `themeMode` answers `value` only: `for await` on it stops the test (see `ReadOnlyThemeModeFlow`).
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
        let flow = ReadOnlyThemeModeFlow { [self] in lock.withLock { mode } }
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

/// A `StateFlow<ThemeMode?>` with a `value` and no collection: the exported Kotlin API has no factory for a
/// `MutableStateFlow`, and Kotlin stops the process at the first emission of a flow written in Swift ("Flow invariant
/// is violated", SwiftTestSupport.kt).
private final class ReadOnlyThemeModeFlow: NSObject, Kotlinx_coroutines_coreStateFlow {
    private let readMode: () -> ThemeMode?

    init(readMode: @escaping () -> ThemeMode?) {
        self.readMode = readMode
    }

    var value: Any? { readMode()?.toKotlinEnum() }

    var replayCache: [Any] { [value ?? NSNull()] }

    // swiftlint:disable:next identifier_name async_without_await - SKIE: `suspend fun collect`
    func __collect(collector: any Kotlinx_coroutines_coreFlowCollector) async throws {
        preconditionFailure("FakeThemeModeRepository.themeMode cannot be collected, only read")
    }
}
