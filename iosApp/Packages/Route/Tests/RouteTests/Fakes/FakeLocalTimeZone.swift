//
//  FakeLocalTimeZone.swift
//  RouteTests
//

import Foundation
import SharedKit

/// UTC all year.
final class FakeLocalTimeZone: NSObject, LocalTimeZone {
    func utcOffsetMillisAt(epochMillis: Int64) -> Int64 { 0 }
}
