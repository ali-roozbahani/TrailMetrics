//
//  ResizeReportingView.swift
//  Tracking
//

import UIKit

/// Holds `content` at its own size and tells each new size once `content` has it. SwiftUI gives a view its new size
/// after the update that brought the new layout, and does not update it again after that.
final class ResizeReportingView<Content: UIView>: UIView {
    let content: Content
    private let onResize: (Content) -> Void

    init(content: Content, onResize: @escaping (Content) -> Void) {
        self.content = content
        self.onResize = onResize
        super.init(frame: .zero)
        addSubview(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard content.frame != bounds else { return }
        content.frame = bounds
        content.layoutIfNeeded()
        onResize(content)
    }
}
