//
//  PrivacyPolicy.swift
//  Route
//

import Foundation

/// The app's privacy policy, `docs/privacy-policy.html` as GitHub Pages publishes it (docs/release/ios-app-store.md,
/// section 2). The same address is on Android and in the store listings.
enum PrivacyPolicy {
    static let address = "https://ali-roozbahani.github.io/TrailMetrics/privacy-policy.html"

    /// The policy's URL; nil only if `address` were not a URL, which a package test rules out.
    static var url: URL? { URL(string: address) }
}
