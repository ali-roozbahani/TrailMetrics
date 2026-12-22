//
//  RouteViewModel+Streak.swift
//  Route
//

import SharedKit

extension RouteViewModel {
    /// Keeps `streak` up to date until the calling task is cancelled, which leaves the last value on screen. Called
    /// again each time the screen comes back: the flow's wait for midnight does not count the device's sleep.
    public func observeStreak() async {
        for await newStreak in observeStreakUseCase.invoke() {
            await MainActor.run { streak = newStreak }
        }
    }
}
