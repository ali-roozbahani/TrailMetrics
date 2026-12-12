//
//  UserProfileSheet.swift
//  Route
//

import DesignSystem
import SharedKit
import SwiftUI

struct UserProfileSheet: View {
    let initialWeightKg: Double?
    /// The weight, nil when it was left empty, and the theme, nil when it was not changed; never both nil.
    let onSave: (Double?, ThemeMode?) -> Void
    let onDismiss: () -> Void

    @State private var input: UserProfileInput

    init(
        initialWeightKg: Double?,
        savedThemeMode: ThemeMode,
        onSave: @escaping (Double?, ThemeMode?) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.initialWeightKg = initialWeightKg
        self.onSave = onSave
        self.onDismiss = onDismiss
        _input = State(initialValue: UserProfileInput(savedThemeMode: savedThemeMode))
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(
                    text: $input.weightText,
                    prompt: Text("Weight (kg)", bundle: .module).foregroundStyle(TrailColor.onSurfaceVariant)
                ) {
                    Text("Weight (kg)", bundle: .module)
                }
                .keyboardType(.decimalPad)
                .foregroundStyle(TrailColor.onSurface)
                .listRowBackground(TrailColor.surfaceContainerHigh)

                Section {
                    AppearanceSelector(selection: $input.themeMode)
                        .listRowInsets(EdgeInsets(
                            top: 0, leading: TrailSpacing.space2, bottom: 0, trailing: TrailSpacing.space2
                        ))
                        .listRowBackground(Color.clear)
                } header: {
                    Text("Appearance", bundle: .module)
                        .foregroundStyle(TrailColor.onSurfaceVariant)
                }

                // Opens the published policy in the browser (owner decision of 2026-12-10; App Store 5.1.1(i)).
                if let privacyPolicyURL = PrivacyPolicy.url {
                    Section {
                        Link(destination: privacyPolicyURL) { Text("Privacy Policy", bundle: .module) }
                            .listRowBackground(TrailColor.surfaceContainerHigh)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(TrailColor.surface)
            .navigationTitle(Text("User Profile", bundle: .module))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onSave(input.weightKg, input.changedThemeMode)
                    } label: {
                        Text("Save", bundle: .module)
                    }
                    .disabled(!input.canSave)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: onDismiss) { Text("Cancel", bundle: .module) }
                }
            }
        }
        .tint(TrailColor.primary)
        .onChange(of: initialWeightKg, initial: true) { _, newValue in
            if input.weightText.isEmpty, let newValue {
                input.weightText = String(newValue)
            }
        }
    }
}
