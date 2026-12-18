// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-visual-base

import Foundation

/// How a perspective correction's two angles combine, in the space they are in. It matters only when
/// both angles are set.
public enum PerspectiveOrder: String, Codable, Sendable, CaseIterable {
    /// The horizontal rotation, then the vertical: Photos' order for its sliders as shown.
    case verticalLast
    /// The vertical rotation, then the horizontal: what ``verticalLast`` becomes under a quarter turn.
    case horizontalLast
    /// One tilt about the axis `(vertical, horizontal)` by their length: Lightroom's two-axis correction,
    /// which has no order.
    case combined

    /// The order under a quarter turn, which trades the axes.
    public var flipped: PerspectiveOrder {
        switch self {
        case .verticalLast: .horizontalLast
        case .horizontalLast: .verticalLast
        case .combined: .combined
        }
    }
}
