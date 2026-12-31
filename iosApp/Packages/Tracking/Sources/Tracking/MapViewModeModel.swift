//
//  MapViewModeModel.swift
//  Tracking
//

import Foundation
import SharedKit

/// The view of the tracking map, 2D or 3D: the stored choice, 3D until it is read, and from the first tap on the button
/// the one made here.
@MainActor
final class MapViewModeModel: ObservableObject {
    @Published private var chosen: MapViewMode?
    @Published private var stored: MapViewMode?

    private let modes: any AsyncSequence<MapViewMode?, Never>
    private let current: () -> MapViewMode?
    private let store: (MapViewMode) async throws -> Void
    private(set) var writing: Task<Void, Never>?

    private var known: MapViewMode? { chosen ?? stored ?? current() }

    var mode: MapViewMode { known ?? .threeD }

    /// False while `mode` only stands in for the stored choice.
    var isRead: Bool { known != nil }

    /// The view the button switches to.
    var otherMode: MapViewMode { mode == .twoD ? .threeD : .twoD }

    convenience init(repository: MapViewModeRepository) {
        self.init(
            modes: repository.mapViewMode,
            current: { repository.mapViewMode.value },
            store: { try await repository.setMapViewMode(mode: $0) }
        )
    }

    // The sequence and not the repository, as in `AppThemeModel`: Swift cannot build a Kotlin `StateFlow` that emits.
    init(
        modes: any AsyncSequence<MapViewMode?, Never>,
        current: @escaping () -> MapViewMode? = { nil },
        store: @escaping (MapViewMode) async throws -> Void
    ) {
        self.modes = modes
        self.current = current
        self.store = store
    }

    /// Follows the stored choice until the calling task is cancelled.
    func observe() async {
        for await newMode in modes {
            await MainActor.run {
                if let newMode, newMode != stored { stored = newMode }
            }
        }
    }

    /// Shows the other view at once and stores it. When storing fails, the view stays for this session and `onFailed`
    /// is called.
    func onSwitchClicked(onFailed: @escaping @MainActor () -> Void) {
        let newMode = otherMode
        chosen = newMode
        let previousWrite = writing
        let store = store
        writing = Task {
            // The repository orders the calls as they reach it, and two Tasks can reach it in either order.
            await previousWrite?.value
            do {
                try await store(newMode)
            } catch {
                onFailed()
            }
        }
    }
}
