//
//  ReadOnlyStateFlow.swift
//  TestSupport
//

import Foundation
import SharedKit

/// A Kotlin `StateFlow` with a `value` and no collection: the exported Kotlin API has no factory for a
/// `MutableStateFlow`, and Kotlin stops the process at the first emission of a flow written in Swift ("Flow invariant
/// is violated", SwiftTestSupport.kt).
final class ReadOnlyStateFlow: NSObject, Kotlinx_coroutines_coreStateFlow {
    private let readValue: () -> Any?

    /// - Parameter readValue: the current value, as the Kotlin type the flow is declared with.
    init(readValue: @escaping () -> Any?) {
        self.readValue = readValue
    }

    var value: Any? { readValue() }

    var replayCache: [Any] { [value ?? NSNull()] }

    // swiftlint:disable:next identifier_name async_without_await - SKIE: `suspend fun collect`
    func __collect(collector: any Kotlinx_coroutines_coreFlowCollector) async throws {
        preconditionFailure("The StateFlow of this fake cannot be collected, only read")
    }
}
