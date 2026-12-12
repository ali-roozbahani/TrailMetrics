//
//  UserProfileInput.swift
//  Route
//

import SharedKit

/// What the profile sheet holds before Save. Nothing of it reaches the app until then.
struct UserProfileInput {
    var weightText = ""
    var themeMode: ThemeMode
    private let savedThemeMode: ThemeMode

    init(savedThemeMode: ThemeMode) {
        self.savedThemeMode = savedThemeMode
        themeMode = savedThemeMode
    }

    /// The weight to save; nil when the text is empty or no weight above zero.
    var weightKg: Double? {
        guard let weight = Double(weightText), weight > 0 else { return nil }
        return weight
    }

    /// The theme to save; nil when it is the saved one.
    var changedThemeMode: ThemeMode? {
        themeMode == savedThemeMode ? nil : themeMode
    }

    /// A user without a weight can save a theme alone; a weight that is no weight blocks Save.
    var canSave: Bool {
        weightText.isEmpty ? changedThemeMode != nil : weightKg != nil
    }
}
