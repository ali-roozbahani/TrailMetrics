//
//  HistoryView.swift
//  History
//
//  Created by Ali Roozbahani on 09.09.26.
//

import DesignSystem
import SharedKit
import SwiftUI

public struct HistoryView: View {
    @StateObject private var viewModel = HistoryViewModel()
    @State private var activityPendingDelete: ActivitySummary?
    /// Made again only when the activities or the calendar change: `body` runs for every published change.
    @State private var monthSections: [ActivityMonthSection] = []

    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    let onActivitySelected: (Int64) -> Void
    let onGoToRoute: () -> Void

    /// `onGoToRoute`: the empty state's button.
    public init(onActivitySelected: @escaping (Int64) -> Void, onGoToRoute: @escaping () -> Void) {
        self.onActivitySelected = onActivitySelected
        self.onGoToRoute = onGoToRoute
    }

    public var body: some View {
        // The error alert sits on this container, one view level above the
        // delete-confirmation alert on `content`, so the two `.alert` modifiers don't
        // compete on the same view.
        ZStack {
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TrailColor.background)
        .onChange(of: viewModel.activities, initial: true) { _, activities in
            monthSections = activityMonthSections(of: activities, calendar: calendar)
        }
        .onChange(of: calendar) { _, calendar in
            monthSections = activityMonthSections(of: viewModel.activities, calendar: calendar)
        }
        .alert(
            Text("error_alert_title", bundle: .module),
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { isPresented in if !isPresented { viewModel.onErrorDismissed() } }
            ),
            presenting: viewModel.errorMessage
        ) { _ in
            Button { viewModel.onErrorDismissed() } label: { Text("ok_button", bundle: .module) }
        } message: { message in
            Text(message)
        }
    }

    private var content: some View {
        Group {
            if viewModel.isLoading {
                ProgressView()
                    .tint(TrailColor.onSurfaceVariant)
            } else if viewModel.isEmpty {
                HistoryEmptyView(onGoToRoute: onGoToRoute)
            } else {
                activityList
            }
        }
        .navigationTitle(Text("History", bundle: .module))
        // Not `.large`: it keeps an empty bar row above the title (owner decision of 2026-12-22).
        .toolbarTitleDisplayMode(.inlineLarge)
        .task {
            await viewModel.observe()
        }
        .alert(
            Text("delete_activity_title", bundle: .module),
            isPresented: Binding(
                get: { activityPendingDelete != nil },
                set: { isPresented in if !isPresented { activityPendingDelete = nil } }
            )
        ) {
            Button(role: .destructive) {
                if let activity = activityPendingDelete {
                    viewModel.onDeleteActivity(activity)
                }
                activityPendingDelete = nil
            } label: {
                Text("delete_button", bundle: .module)
            }
            Button(role: .cancel) {} label: { Text("cancel_button", bundle: .module) }
        } message: {
            Text("delete_activity_message", bundle: .module)
        }
    }

    private var activityList: some View {
        List {
            ForEach(monthSections) { section in
                // A row, not a `Section` header: a plain list pins its headers, over the images of the cards.
                Text(ActivityDateFormat(locale: locale, calendar: calendar).monthText(section.monthStart))
                    .font(TrailFont.titleSmall)
                    .foregroundStyle(TrailColor.onSurfaceVariant)
                    .accessibilityAddTraits(.isHeader)
                    .historyListRow(top: Self.monthTopInset, side: TrailSpacing.space4 + TrailSpacing.space1)
                ForEach(section.activities, id: \.id) { activity in
                    activityRow(activity)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // The month headers are lower than a list's smallest row.
        .environment(\.defaultMinListRowHeight, 0)
    }

    private func activityRow(_ activity: ActivitySummary) -> some View {
        Button {
            onActivitySelected(activity.id)
        } label: {
            HistoryCard(activity: activity, snapshotURL: viewModel.snapshotURL(for: activity))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("history.activityRow")
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            // The system's destructive color, not `error`: iOS draws the icon white, 1.70:1 on the dark theme's `error`
            // (owner decision of 2026-12-22).
            Button(role: .destructive) {
                activityPendingDelete = activity
            } label: {
                Label { Text("delete_button", bundle: .module) } icon: { Image(systemName: "trash") }
            }
        }
        .historyListRow(top: Self.rowInset, side: TrailSpacing.space4)
    }

    /// Half of the space between two cards.
    fileprivate static let rowInset = TrailSpacing.space3 / 2
    private static let monthTopInset = rowInset + TrailSpacing.space2
}

private extension View {
    /// A row of the History list on the screen's own background: no separator, `side` at both ends.
    func historyListRow(top: CGFloat, side: CGFloat) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: side, bottom: HistoryView.rowInset, trailing: side))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}
