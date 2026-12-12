//
//  UserProfileInput.swift
//  Route
//

/// The weight in the profile sheet before Save. Nothing of it reaches the app until then.
struct UserProfileInput {
    var weightText = ""

    /// The weight to save; nil when the text is empty or no weight above zero.
    var weightKg: Double? {
        guard let weight = Double(weightText), weight > 0 else { return nil }
        return weight
    }

    var canSave: Bool { weightKg != nil }
}
