//
//  AppThemeModel.swift
//  Route
//

import SharedKit
import UIKit

/// The theme the whole app is drawn in, for the app's root. `shownMode` is nil until the stored choice is read; the root
/// shows no screen before that.
@MainActor
public final class AppThemeModel: ObservableObject {
    @Published public private(set) var mode: ThemeMode?

    private let modes: any AsyncSequence<ThemeMode?, Never>
    private let current: () -> ThemeMode?

    /// The mode to draw. The read is usually done by the first draw, which comes before `observe()` has started: without
    /// `current` that draw would be an empty frame and the first screen about 65 ms later
    /// (docs/performance/ios-cold-start.md has the method).
    public var shownMode: ThemeMode? { mode ?? current() }

    /// The first use of `repository` in the process starts its read, off the main thread.
    public convenience init(repository: ThemeModeRepository = KoinHelper().themeModeRepository) {
        self.init(mode: repository.themeMode.value, modes: repository.themeMode, current: { repository.themeMode.value })
    }

    // The sequence and not the repository, so that a package test can hold back the first value: Swift cannot build a
    // Kotlin `StateFlow` that emits.
    init(mode: ThemeMode?, modes: any AsyncSequence<ThemeMode?, Never>, current: @escaping () -> ThemeMode? = { nil }) {
        self.current = current
        self.mode = mode
        self.modes = modes
    }

    /// The style for the app's windows; `.unspecified` follows the system.
    public var interfaceStyle: UIUserInterfaceStyle {
        switch shownMode {
        case .light: return .light
        case .dark: return .dark
        case .system, nil: return .unspecified
        }
    }

    /// Follows the stored choice until the calling task is cancelled.
    public func observe() async {
        for await newMode in modes {
            await MainActor.run {
                // Publishing redraws the root, so a mode it already shows is not published again.
                if let newMode, newMode != mode { mode = newMode }
            }
        }
    }
}
