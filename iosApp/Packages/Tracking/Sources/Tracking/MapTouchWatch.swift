//
//  MapTouchWatch.swift
//  Tracking
//

import UIKit.UIGestureRecognizerSubclass

/// Says when a finger is on the map. The SDK reports a gesture only when it begins on a map at rest, so the app has to
/// stop its own frame-by-frame move as soon as the map is touched, or the user could not move a map that follows.
/// It recognizes nothing itself and leaves every touch to the map.
final class MapTouchWatch: UIGestureRecognizer {
    /// Longer than between the two taps of a zoom: a move between them would keep the second one from the SDK.
    private static let settlingTime = Duration.milliseconds(400)

    private(set) var isTouched = false
    var onTouch: () -> Void = {}
    /// The last finger left the map and none came back at once.
    var onSettled: () -> Void = {}
    private var settling: Task<Void, Never>?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    func cancel() {
        settling?.cancel()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        settling?.cancel()
        guard !isTouched else { return }
        isTouched = true
        onTouch()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if numberOfTouches <= touches.count { state = .failed }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if numberOfTouches <= touches.count { state = .failed }
    }

    /// Also comes when the system ends the touches without telling.
    override func reset() {
        super.reset()
        guard isTouched else { return }
        isTouched = false
        settling = Task { [weak self] in
            do { try await Task.sleep(for: Self.settlingTime) } catch { return }
            self?.onSettled()
        }
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
