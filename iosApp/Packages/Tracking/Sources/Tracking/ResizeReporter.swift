//
//  ResizeReporter.swift
//  Tracking
//

import UIKit

/// An invisible part of another view that tells each new size of it, once the view has it. SwiftUI gives a view its
/// new size after the update that brought the new layout, and does not update it again after that.
final class ResizeReporter: UIView {
    private let onResize: () -> Void
    private var toldSize = CGSize.zero

    init(in view: UIView, onResize: @escaping () -> Void) {
        self.onResize = onResize
        super.init(frame: view.bounds)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        isUserInteractionEnabled = false
        // Inside the view and not around it: in a container the map's logo leaves the accessibility tree.
        view.insertSubview(self, at: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != toldSize else { return }
        toldSize = bounds.size
        onResize()
    }
}
