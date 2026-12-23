//
//  MetricGridLayout.swift
//  History
//

import CoreGraphics

/// The frames of the metrics of one screen (design/history/spec.md, "Large text": the three values wrap, Detail's two
/// columns may become one). The view that uses it is `MetricGrid`.
struct MetricGridLayout {
    let maxColumns: Int
    let spacing: CGFloat

    /// The most columns, up to `maxColumns`, in which every metric fits on one line; one when none does.
    func columnCount(width: CGFloat, idealWidths: [CGFloat]) -> Int {
        let widest = idealWidths.max() ?? 0
        var count = maxColumns
        while count > 1, widest > cellWidth(width: width, cells: count) { count -= 1 }
        return max(1, count)
    }

    /// One frame per metric, in their order. The cells of a row share the whole width equally, those of an unfilled
    /// last row too, so that they stay centred; a row is as tall as its tallest cell. `height` gives a
    /// metric's height at a width.
    func frames(
        width: CGFloat, idealWidths: [CGFloat], height: (_ index: Int, _ width: CGFloat) -> CGFloat
    ) -> [CGRect] {
        let columns = columnCount(width: width, idealWidths: idealWidths)
        var frames: [CGRect] = []
        var originY: CGFloat = 0
        for rowStart in stride(from: 0, to: idealWidths.count, by: columns) {
            let row = rowStart..<min(rowStart + columns, idealWidths.count)
            let cellWidth = cellWidth(width: width, cells: row.count)
            let rowHeight = row.map { height($0, cellWidth) }.max() ?? 0
            for index in row {
                let originX = CGFloat(index - rowStart) * (cellWidth + spacing)
                frames.append(CGRect(x: originX, y: originY, width: cellWidth, height: rowHeight))
            }
            originY += rowHeight + spacing
        }
        return frames
    }

    private func cellWidth(width: CGFloat, cells: Int) -> CGFloat {
        max(0, width - spacing * CGFloat(cells - 1)) / CGFloat(cells)
    }
}
