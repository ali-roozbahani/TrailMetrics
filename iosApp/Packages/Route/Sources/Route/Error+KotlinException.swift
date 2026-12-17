//
//  Error+KotlinException.swift
//  Route
//
//  Moved from RouteViewModel.swift unchanged (it was `private` there), to keep that file under SwiftLint's length limit.
//

import Foundation
import SharedKit

extension Error {
    /// The stored profile exists but cannot be decoded (a missing one returns nil instead).
    var isStoredUserProfileUnreadable: Bool {
        guard let nsError = self as? NSError else { return false }
        return nsError.userInfo["KotlinException"] is StoredUserProfileUnreadableException
    }

    /// SKIE bridges a thrown Kotlin exception to an NSError with the real value in userInfo["KotlinException"].
    var underlyingRouteError: RouteError? {
        guard let nsError = self as? NSError,
              let kotlinException = nsError.userInfo["KotlinException"] else {
            return nil
        }
        return kotlinException as? RouteError
    }
}
