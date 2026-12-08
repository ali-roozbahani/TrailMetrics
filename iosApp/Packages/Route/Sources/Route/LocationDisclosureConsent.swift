//
//  LocationDisclosureConsent.swift
//  Route
//

import Foundation

/// Whether the user accepted the location and directions disclosure (`LocationDisclosureSheet`): until then the Route
/// screen asks for no location and sends nothing to the directions service (App Review 5.1.2(i) and 5.1.5).
public protocol LocationDisclosureConsent: AnyObject {
    var isAccepted: Bool { get }
    func accept()
}

/// The answer kept on the device, in the app's user defaults under `key`. A value of `key` in the launch arguments'
/// domain (`-locationDisclosureAccepted YES`) answers as well, without being stored: the UI tests pass it.
public final class UserDefaultsLocationDisclosureConsent: LocationDisclosureConsent {
    public static let key = "locationDisclosureAccepted"

    private let defaults: UserDefaults
    /// Accepted in this process: a `NO` in the launch arguments hides the stored value, not the user's answer.
    private var isAcceptedInThisProcess = false

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isAccepted: Bool {
        isAcceptedInThisProcess || defaults.bool(forKey: Self.key)
    }

    public func accept() {
        isAcceptedInThisProcess = true
        defaults.set(true, forKey: Self.key)
    }
}
