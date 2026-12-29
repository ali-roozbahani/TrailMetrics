//
//  TrackingFollowing.swift
//  Tracking
//

import QuartzCore
import SharedKit

/// Runs a `TrackingGlide` frame by frame while something of it still moves, and hands each step to `show`, which gets
/// true when the map's camera has to take the step too.
@MainActor
final class TrackingFollowing {
    private(set) var glide: TrackingGlide
    /// Whether the map does not show the camera's last step yet.
    private(set) var isCameraDue = false

    private let show: (TrackingGlide, Bool) -> Void
    private lazy var frames = FrameLoop { [weak self] seconds in self?.advance(seconds: seconds) ?? false }

    init(from location: Coordinates, show: @escaping (TrackingGlide, Bool) -> Void) {
        glide = TrackingGlide(location: location)
        self.show = show
    }

    /// Makes `change` and begins the way to its end. What needs no way is shown before this returns.
    func update(movesCamera: Bool = false, _ change: (inout TrackingGlide) -> Void) {
        change(&glide)
        isCameraDue = (isCameraDue || movesCamera) && glide.camera != nil
        if glide.isAtRest {
            frames.stop()
            _ = advance(seconds: 0)
        } else {
            frames.run()
        }
    }

    /// The phone points another way, with or without a new fix: the 3D arrow turns, and with `turnsMap` the map too.
    func turn(for request: TrackingCameraRequest, compass: Double?, turnsMap: Bool, isAnimated: Bool) {
        guard request.arrowMode == .threeD else { return }
        let direction = request.arrowDirection(compass: compass)
        update(movesCamera: turnsMap) { $0.turn(to: direction, turnsCamera: turnsMap, isAnimated: isAnimated) }
    }

    /// False when everything has arrived.
    func advance(seconds: Double) -> Bool {
        glide.advance(seconds: seconds)
        show(glide, isCameraDue)
        if glide.camera?.isAtRest != false { isCameraDue = false }
        return !glide.isAtRest
    }

    func stop() {
        frames.stop()
    }
}

/// Calls `onFrame` with the seconds since the last call before each frame of the screen, until it returns false. It
/// ends with its owner: the display link, which holds its target strongly, knows the loop weakly.
@MainActor
final class FrameLoop {
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval?
    private let onFrame: (Double) -> Bool

    init(onFrame: @escaping (Double) -> Bool) {
        self.onFrame = onFrame
    }

    var isRunning: Bool { link != nil }

    func run() {
        guard link == nil else { return }
        let link = CADisplayLink(target: FrameTarget(loop: self), selector: #selector(FrameTarget.frame))
        // In every mode, so that it also runs while a finger is on the map.
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        lastTime = nil
    }

    fileprivate func frame(_ link: CADisplayLink) {
        let seconds = link.targetTimestamp - (lastTime ?? link.timestamp)
        lastTime = link.targetTimestamp
        if !onFrame(seconds) { stop() }
    }
}

@MainActor
private final class FrameTarget: NSObject {
    private weak var loop: FrameLoop?

    init(loop: FrameLoop) {
        self.loop = loop
    }

    @objc func frame(_ link: CADisplayLink) {
        guard let loop else { return link.invalidate() }
        loop.frame(link)
    }
}
