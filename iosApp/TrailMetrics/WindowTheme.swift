//
//  WindowTheme.swift
//  TrailMetrics
//

import DesignSystem
import SwiftUI

/// Gives the window this view is in a light, dark or (`.unspecified`) the system's style, and the app's tint, for
/// everything the window shows: the screens, a sheet or an alert that is already open, and the maps.
///
/// Not `preferredColorScheme`: on iOS 26.5 a sheet that is open when the scheme goes from dark to light or back to nil
/// stays dark. Not SwiftUI's `tint` either: an open alert keeps the color of the theme it was opened in.
struct WindowTheme: UIViewRepresentable {
    let style: UIUserInterfaceStyle

    func makeUIView(context: Context) -> ThemeView {
        ThemeView()
    }

    func updateUIView(_ view: ThemeView, context: Context) {
        view.style = style
    }

    final class ThemeView: UIView {
        var style: UIUserInterfaceStyle = .unspecified {
            didSet { applyToWindow() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            applyToWindow()
        }

        private func applyToWindow() {
            window?.overrideUserInterfaceStyle = style
            window?.tintColor = TrailColorRole.primary.uiColor
        }
    }
}
