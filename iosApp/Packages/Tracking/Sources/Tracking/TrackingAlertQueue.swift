//
//  TrackingAlertQueue.swift
//  Tracking
//

/// One alert of the Tracking screen.
enum TrackingAlert: Equatable {
    /// An error message (`RouteUiError.message`).
    case error(String)
    /// The unsaved-session warning; its OK marks the warning shown.
    case sessionNotSaved
    /// "Discard this recording?", asked from the stop sheet and from the finish card.
    case discardQuestion
}

enum TrackingAlertAnswer {
    /// OK or Cancel.
    case closed
    /// Discard.
    case confirmed
}

/// The alerts TrackingView shows, one at a time and in order. One alert and not two (owner decision of
/// 2026-11-26: the warning is never lost behind an error alert): SwiftUI may not present a second `.alert` while
/// another is up. The iOS 26.5 simulator did present it after the first one's OK; the order here does not depend
/// on that.
///
/// - The warning is queued once and nothing replaces it: it waits behind the alert on screen and shows after its OK.
/// - Errors keep their behavior: at most one error is kept, and a newer error replaces the older one in its place.
/// - The discard question is queued once, as the warning. It goes with the stop sheet that asked it.
///
/// The stop sheet covers the screen, and a covered view cannot present: an alert is shown by the sheet while the sheet
/// is up and by the screen otherwise. While the sheet is coming up or going away, neither is asked to show one, so the
/// sheet and an alert are never asked for in the same moment; the alert waits.
struct TrackingAlertQueue {
    private(set) var alerts: [TrackingAlert] = []
    /// From the first appearance of the sheet's content until its closing animation has ended. Not the sheet's
    /// visibility: that is the view model's stop request alone.
    private var isSheetUp = false

    /// The alert to show: the oldest one kept.
    var current: TrackingAlert? { alerts.first }

    /// The alert the screen itself shows; `isSheetRequested` says whether the stop sheet is asked for.
    func alertOnScreen(isSheetRequested: Bool) -> TrackingAlert? {
        isSheetRequested || isSheetUp ? nil : current
    }

    /// The alert the stop sheet shows over itself.
    func alertOnSheet(isSheetRequested: Bool) -> TrackingAlert? {
        isSheetRequested && isSheetUp ? current : nil
    }

    mutating func sheetAppeared() {
        isSheetUp = true
    }

    mutating func sheetWentAway() {
        isSheetUp = false
        alerts.removeAll { $0 == .discardQuestion }
    }

    mutating func enqueue(_ alert: TrackingAlert) {
        switch alert {
        case .sessionNotSaved, .discardQuestion:
            if !alerts.contains(alert) { alerts.append(alert) }
        case .error:
            if let index = alerts.firstIndex(where: \.isError) {
                alerts[index] = alert
            } else {
                alerts.append(alert)
            }
        }
    }

    /// The answer to `alert`: removes it when it is still the one on screen, so a second call for the same answer, or a
    /// call for an alert a newer error already replaced, removes nothing. Returns whether it removed it.
    @discardableResult
    mutating func dismiss(_ alert: TrackingAlert) -> Bool {
        guard current == alert else { return false }
        alerts.removeFirst()
        return true
    }
}

private extension TrackingAlert {
    var isError: Bool {
        guard case .error = self else { return false }
        return true
    }
}
