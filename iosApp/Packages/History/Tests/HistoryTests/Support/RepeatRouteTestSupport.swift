//
//  RepeatRouteTestSupport.swift
//  HistoryTests
//

import SharedKit

/// The real use case, leaving its routes in `requests`.
func makeRepeatRouteUseCase(requests: RepeatRouteRequests = RepeatRouteRequests()) -> RepeatRouteUseCase {
    RepeatRouteUseCase(requests: requests, defaultDispatcher: SwiftTestScope().dispatcher)
}
