//
//  Streak+PillTexts.swift
//  Route
//

import Foundation
import SharedKit

extension Streak {
    /// "5 active days", "1 active day".
    var activeDaysText: String {
        String(localized: "streak_active_days \(Int(activeDays))", bundle: .module)
    }

    /// The pill's second line; nil while the streak does not end today or tomorrow.
    var warningText: String? {
        switch deadline {
        case .notNear: return nil
        case .endsTomorrow: return String(localized: "Ends tomorrow", bundle: .module)
        case .endsToday: return String(localized: "Ends today", bundle: .module)
        }
    }
}
