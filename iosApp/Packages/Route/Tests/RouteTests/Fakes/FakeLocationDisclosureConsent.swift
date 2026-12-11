//
//  FakeLocationDisclosureConsent.swift
//  RouteTests
//

import Route

final class FakeLocationDisclosureConsent: LocationDisclosureConsent {
    var isAccepted: Bool
    private(set) var acceptCallCount = 0

    init(isAccepted: Bool) {
        self.isAccepted = isAccepted
    }

    func accept() {
        acceptCallCount += 1
        isAccepted = true
    }
}
