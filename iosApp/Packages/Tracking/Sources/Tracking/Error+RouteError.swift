//
//  Error+RouteError.swift
//  Tracking
//

import Foundation
import SharedKit

extension Error {
    /// SKIE bridges a thrown Kotlin exception to an NSError with the real value in userInfo["KotlinException"]. The
    /// Route package has the same accessor: feature packages do not depend on each other.
    var underlyingRouteError: RouteError? {
        (self as NSError).userInfo["KotlinException"] as? RouteError
    }
}
