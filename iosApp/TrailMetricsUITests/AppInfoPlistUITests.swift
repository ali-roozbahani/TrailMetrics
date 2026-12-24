//
//  AppInfoPlistUITests.swift
//  TrailMetricsUITests
//

import XCTest

/// The app's `Info.plist` keys that App Review and App Store Connect read, and the location purpose string as the
/// system alert shows it. The keys are read from the source file (`iosApp/TrailMetrics/Info.plist`): the target
/// generates no Info.plist (`GENERATE_INFOPLIST_FILE = NO`), so the built file carries the source keys.
final class AppInfoPlistUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Export compliance: HTTPS through the system only, so the exempt answer is in the app and App Store Connect does
    /// not ask at each upload. The database lives in Documents, so the app must not share that folder with the user.
    func test_infoPlist_declaresExemptEncryption_andSharesNoDocuments() throws {
        let plist = try Self.appInfoPlist()

        XCTAssertEqual(
            plist["ITSAppUsesNonExemptEncryption"] as? Bool,
            false,
            "ITSAppUsesNonExemptEncryption is not NO"
        )
        XCTAssertNotEqual(plist["UIFileSharingEnabled"] as? Bool, true, "UIFileSharingEnabled exposes Documents")
        XCTAssertNotEqual(
            plist["LSSupportsOpeningDocumentsInPlace"] as? Bool,
            true,
            "LSSupportsOpeningDocumentsInPlace exposes Documents"
        )
        XCTAssertEqual(plist["UIBackgroundModes"] as? [String], ["location"], "Background modes changed")
    }

    /// The real app asks for location on its first launch; the system alert shows the purpose string of the plist.
    /// The location answer is reset before and after, so no other test sees it.
    @MainActor
    func test_locationAlert_showsThePurposeString() throws {
        let purpose = try XCTUnwrap(
            Self.appInfoPlist()["NSLocationWhenInUseUsageDescription"] as? String,
            "No location purpose string"
        )
        XCTAssertTrue(
            purpose.contains("screen off"),
            "The purpose string does not mention recording with the screen off"
        )
        XCTAssertTrue(
            purpose.contains("how far you are from a route you repeat"),
            "The purpose string does not name the distance check of a repeated route"
        )
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        addTeardownBlock { @MainActor in app.resetAuthorizationStatus(for: .location) }

        app.launchArguments += XCUIApplication.localeArguments() + XCUIApplication.noScenarioArguments
        app.launchArguments += XCUIApplication.disclosureAcceptedArguments
        app.launch()

        let alert = Springboard().app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "No location alert on the first launch")
        // A text query by identifier is limited to 128 characters; the purpose string is longer.
        let purposeText = alert.staticTexts.matching(NSPredicate(format: "label == %@", purpose)).firstMatch
        XCTAssertTrue(purposeText.exists, "The location alert does not show the plist's purpose string")
        // Answered here, so the alert is not left up for the next test.
        Springboard().answerLocationAlertWithDontAllow()
    }

    private static func appInfoPlist() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("TrailMetrics/Info.plist")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try XCTUnwrap(plist as? [String: Any], "Info.plist is not a dictionary")
    }
}
