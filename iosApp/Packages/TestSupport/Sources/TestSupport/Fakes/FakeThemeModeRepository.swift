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

    public var themeMode: SkieSwiftOptionalStateFlow<ThemeMode> {
        let flow = ReadOnlyThemeModeFlow { [self] in lock.withLock { mode } }
        return SkieSwiftOptionalStateFlow(SkieKotlinOptionalStateFlow(flow))
    }

    // swiftlint:disable:next identifier_name async_without_await - SKIE: `suspend fun setThemeMode`
    public func __setThemeMode(mode newMode: ThemeMode) async throws {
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
