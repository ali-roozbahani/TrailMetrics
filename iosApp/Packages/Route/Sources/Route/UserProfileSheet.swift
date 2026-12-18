//
//  UserProfileSheet.swift
//  Route
//

import DesignSystem
import SharedKit
import SwiftUI

struct UserProfileSheet: View {
    let initialWeightKg: Double?
    let themeMode: ThemeMode
    let themeErrorMessage: String?
    let onThemeModeSelected: (ThemeMode) -> Void
    let onSave: (Double) -> Void
    let onDismiss: () -> Void

    @State private var input = UserProfileInput()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // A grouped row: the label on the left, the value on the right (route.profile-settings, D23).
                    LabeledContent {
                        TextField(text: $input.weightText) {
                            Text("Weight (kg)", bundle: .module)
                        }
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                    } label: {
                        Text("Weight (kg)", bundle: .module)
                    }
                    .foregroundStyle(TrailColor.onSurface)
                    .listRowBackground(TrailColor.surfaceContainerHigh)
                } footer: {
                    // Under the Weight row, as the iOS design draws it (design/route, route.profile-settings).
                    Text("Used to estimate calories.", bundle: .module)
                        .foregroundStyle(TrailColor.onSurfaceVariant)
                }

                Section {
                    AppearanceSelector(selected: themeMode, onSelected: onThemeModeSelected)
                        .listRowInsets(EdgeInsets(
                            top: 0, leading: TrailSpacing.space2, bottom: 0, trailing: TrailSpacing.space2
                        ))
                        .listRowBackground(Color.clear)
                } header: {
                    Text("Appearance", bundle: .module)
                        .foregroundStyle(TrailColor.onSurfaceVariant)
                } footer: {
                    if let themeErrorMessage {
                        Text(themeErrorMessage)
                            .font(TrailFont.bodySmall)
                            .foregroundStyle(TrailColor.error)
                    }
                }

                // Opens the published policy in the browser (owner decision of 2026-12-10; App Store 5.1.1(i)).
                if let privacyPolicyURL = PrivacyPolicy.url {
                    Section {
                        Link(destination: privacyPolicyURL) {
                            HStack {
                                Text("Privacy Policy", bundle: .module)
                                Spacer()
                                // Hidden so that the link's accessibility label stays "Privacy Policy" alone.
                                Image(systemName: "chevron.right")
                                    .imageScale(.small)
                                    .foregroundStyle(TrailColor.onSurfaceVariant)
                                    .accessibilityHidden(true)
                            }
                        }
                        .listRowBackground(TrailColor.surfaceContainerHigh)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(TrailColor.surface)
            .navigationTitle(Text("Profile and settings", bundle: .module))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        if let weightKg = input.weightKg { onSave(weightKg) }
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
        .onChange(of: themeErrorMessage) { _, newMessage in
            if let newMessage { announce(newMessage) }
        }
    }

    private func announce(_ message: String) {
        var announcement = AttributedString(message)
        // VoiceOver still speaks the tapped segment at this moment, which can cut off one of the default priority.
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }
}
