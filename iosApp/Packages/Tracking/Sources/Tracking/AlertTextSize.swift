//
//  AlertTextSize.swift
//  Tracking
//
//  In landscape a system alert at the largest text sizes shows the first words of its message and half of its buttons.
//

import SwiftUI
import UIKit

/// The text size to set for an alert, or nil to leave the user's `chosen` one: in landscape no more than the smallest of
/// the accessibility sizes, at which the discard question and both of its answers fit without scrolling.
func alertTextSize(isAlertShown: Bool, isLandscape: Bool, chosen: UIContentSizeCategory) -> UIContentSizeCategory? {
    let largest = UIContentSizeCategory.accessibilityMedium
    return isAlertShown && isLandscape && chosen > largest ? largest : nil
}

/// A system alert takes its text size from the window scene; `dynamicTypeSize` on the view that presents it does not
/// reach it. So the screen behind the alert has the same size as long as the alert is up.
@MainActor
private func setTextSize(_ size: UIContentSizeCategory?) {
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        if let size {
            scene.traitOverrides.preferredContentSizeCategory = size
        } else if scene.traitOverrides.contains(UITraitPreferredContentSizeCategory.self) {
            scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
        }
    }
}

private struct FitsAlertTextInLandscape: ViewModifier {
    let isAlertShown: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        // The application's size and not the environment's, which follows the size set here.
        let size = alertTextSize(
            isAlertShown: isAlertShown,
            isLandscape: verticalSizeClass == .compact,
            chosen: UIApplication.shared.preferredContentSizeCategory
        )
        content
            .onChange(of: size) { _, newSize in setTextSize(newSize) }
            .onDisappear { setTextSize(nil) }
    }
}

extension View {
    /// For the screen that presents the alert, or whose sheet does.
    func fitsAlertTextInLandscape(isAlertShown: Bool) -> some View {
        modifier(FitsAlertTextInLandscape(isAlertShown: isAlertShown))
    }
}
