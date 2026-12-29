//
//  CompassHeading.swift
//  Tracking
//

import SharedKit
import SwiftUI

/// The direction the top of the screen points to. An object of its own that only the map reads, and not published: it
/// changes many times a second, and would render the whole screen again each time.
@MainActor
final class CompassHeading {
    /// Degrees clockwise from true north; nil while the compass is missing or unreliable. The last one stays when the
    /// observation ends, so the map does not turn away for the moment until the next observation's first value.
    private(set) var degrees: Double?
    var onChange: () -> Void = {}

    private let headings: (Coordinates) -> any AsyncSequence<KotlinDouble?, Never>

    convenience init(repository: CompassRepository) {
        self.init { repository.observeHeading(near: $0) }
    }

    // The sequence and not the repository, as in `MapViewModeModel`: Swift cannot build a Kotlin `Flow` that waits.
    init(headings: @escaping (Coordinates) -> any AsyncSequence<KotlinDouble?, Never>) {
        self.headings = headings
    }

    /// Follows the compass until the calling task is cancelled; the sensor runs only meanwhile.
    func observe(near location: Coordinates) async {
        for await heading in headings(location) {
            await MainActor.run {
                guard !Task.isCancelled else { return }
                degrees = heading?.doubleValue
                onChange()
            }
        }
    }
}

private struct CompassObservation: ViewModifier {
    let compass: CompassHeading
    let mode: MapViewMode
    let location: Coordinates
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let isNeeded = mode == .threeD && scenePhase != .background
        // The location is not in the id: a fix does not start the sensor again.
        content.task(id: isNeeded) {
            if isNeeded { await compass.observe(near: location) }
        }
    }
}

extension View {
    /// Runs `compass` while this view is on the screen in 3D and the app is in the foreground.
    @MainActor
    func observesCompass(_ compass: CompassHeading, in mode: MapViewMode, near location: Coordinates) -> some View {
        modifier(CompassObservation(compass: compass, mode: mode, location: location))
    }
}
