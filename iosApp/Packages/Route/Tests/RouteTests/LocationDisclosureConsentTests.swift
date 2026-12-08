//
//  LocationDisclosureConsentTests.swift
//  RouteTests
//

import Route
import XCTest

final class LocationDisclosureConsentTests: XCTestCase {
    private let suiteName = "LocationDisclosureConsentTests"
    private var defaults: UserDefaults?

    override func setUpWithError() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        self.defaults = defaults
    }

    override func tearDown() {
        defaults?.removePersistentDomain(forName: suiteName)
    }

    func test_isAccepted_isFalseUntilAccepted() throws {
        let consent = UserDefaultsLocationDisclosureConsent(defaults: try XCTUnwrap(defaults))

        XCTAssertFalse(consent.isAccepted)
    }

    func test_accept_isKept_forTheNextLaunch() throws {
        let defaults = try XCTUnwrap(defaults)

        UserDefaultsLocationDisclosureConsent(defaults: defaults).accept()

        XCTAssertTrue(UserDefaultsLocationDisclosureConsent(defaults: defaults).isAccepted)
        XCTAssertTrue(defaults.bool(forKey: UserDefaultsLocationDisclosureConsent.key))
    }

    /// The UI tests' `-locationDisclosureAccepted NO` argument hides the stored value; an answer given in the process
    /// still counts.
    func test_accept_counts_evenWhenTheStoredValueReadsFalse() throws {
        let defaults = try XCTUnwrap(defaults)
        let consent = UserDefaultsLocationDisclosureConsent(defaults: defaults)

        consent.accept()
        defaults.set(false, forKey: UserDefaultsLocationDisclosureConsent.key)

        XCTAssertTrue(consent.isAccepted)
    }
}
