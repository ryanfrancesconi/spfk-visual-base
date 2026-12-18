// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-visual-base

import Foundation

extension CropEdit {
    /// The 35 mm equivalent focal length every correction assumes, whatever the lens: Photos' and
    /// Core Image's `CIPerspectiveRotate` default.
    public static let perspectiveFocalLength = 28.0

    /// The correction as a map from the displayed picture's pixels to the corrected picture's, both
    /// in the `imageWidth × imageHeight` frame, y down. The picture's center stays where it is.
    ///
    /// A camera rotation by `vertical` about the picture's horizontal axis and `horizontal` about its
    /// vertical one, composed in ``perspectiveOrder``: `Rx · Ry` for ``PerspectiveOrder/verticalLast``,
    /// Photos' two-axis correction, or one rotation about their sum for ``PerspectiveOrder/combined``.
    /// One axis alone is `CIPerspectiveRotate` with pitch `-vertical` and yaw `-horizontal`.
    public func perspective(imageWidth: Int, imageHeight: Int) -> Homography {
        guard hasPerspective else { return .identity }

        let width = Double(imageWidth)
        let height = Double(imageHeight)
        let focal = Self.perspectiveFocalLength / 43.27 * (width * width + height * height).squareRoot()

        // Pixels, y down, to the picture's center, y up; and back.
        let toCentered = Homography(SIMD3(1, 0, -width / 2), SIMD3(0, -1, height / 2), SIMD3(0, 0, 1))
        let fromCentered = Homography(SIMD3(1, 0, width / 2), SIMD3(0, -1, height / 2), SIMD3(0, 0, 1))

        let pitch = Self.rotationX(vertical * .pi / 180)
        let yaw = Self.rotationY(horizontal * .pi / 180)
        let rotation: Homography = switch perspectiveOrder {
        case .verticalLast: pitch.composed(after: yaw)
        case .horizontalLast: yaw.composed(after: pitch)
        case .combined: Self.rotation(about: SIMD2(vertical, horizontal) * .pi / 180)
        }
        let projected = Homography(
            rotation.row0 * SIMD3(1, 1, focal),
            rotation.row1 * SIMD3(1, 1, focal),
            rotation.row2 * SIMD3(1 / focal, 1 / focal, 1)
        )
        let movedCenter = projected.apply(.zero)

        return fromCentered
            .composed(after: .translation(-movedCenter))
            .composed(after: projected)
            .composed(after: toCentered)
    }

    /// The displayed picture's top left, top right, bottom right and bottom left corners under
    /// ``perspective(imageWidth:imageHeight:)``.
    public func pictureQuad(imageWidth: Int, imageHeight: Int) -> [SIMD2<Double>] {
        let map = perspective(imageWidth: imageWidth, imageHeight: imageHeight)
        let width = Double(imageWidth)
        let height = Double(imageHeight)
        return [SIMD2(0, 0), SIMD2(width, 0), SIMD2(width, height), SIMD2(0, height)].map(map.apply)
    }

    /// These angles and their order as they read once the picture is carried by `map`, a unit-point map
    /// that turns or mirrors it (``OrientationEdit/shownUnitPoint(forDisplayed:)`` and its inverse). Exact:
    /// each rotation is carried on its own, and a quarter turn trades their axes and so their order.
    public func perspectiveAngles(carriedBy map: (SIMD2<Double>) -> SIMD2<Double>) -> (vertical: Double, horizontal: Double, order: PerspectiveOrder) {
        let origin = map(SIMD2(0.5, 0.5))
        let xAxis = map(SIMD2(1.5, 0.5)) - origin
        let yAxis = map(SIMD2(0.5, 1.5)) - origin
        let determinant = xAxis.x * yAxis.y - yAxis.x * xAxis.y

        // The rotation's axis in y-down pixels is (-vertical, horizontal). A mirror reverses the rotation.
        let carried = (xAxis * -vertical + yAxis * horizontal) * determinant
        let swaps = abs(xAxis.y) > abs(xAxis.x)
        return (vertical: -carried.x, horizontal: carried.y, order: swaps ? perspectiveOrder.flipped : perspectiveOrder)
    }

    // MARK: - Containment

    /// ``contained(imageWidth:imageHeight:)`` against the corrected picture's quad.
    func containedInPictureQuad(imageWidth: Int, imageHeight: Int) -> CropEdit {
        let limit = Self.scaleLimit(
            quad: pictureQuad(imageWidth: imageWidth, imageHeight: imageHeight),
            inside: SIMD2(Double(imageWidth), Double(imageHeight)) / 2,
            center: pixelCenter(imageWidth: imageWidth, imageHeight: imageHeight),
            offsets: cornerOffsets(imageWidth: imageWidth, imageHeight: imageHeight)
        )
        guard limit < 1 else { return self }

        var result = self
        result.width = width * limit
        result.height = height * limit
        return result.sanitized
    }

    /// ``largestCentered(aspect:imageWidth:imageHeight:straighten:vertical:horizontal:perspectiveOrder:)`` for this
    /// crop's straighten and perspective, against the corrected picture's quad.
    func largestCenteredInPictureQuad(aspect: Double, imageWidth: Int, imageHeight: Int) -> CropEdit {
        let width = Double(imageWidth)
        let height = Double(imageHeight)
        let center = SIMD2(width, height) / 2

        // The quad can reach past the frame, which a crop's fractions cannot.
        let keptHeight = min(
            Self.scaleLimit(
                quad: pictureQuad(imageWidth: imageWidth, imageHeight: imageHeight),
                inside: center,
                center: center,
                offsets: Self.turnedOffsets(halfWidth: aspect / 2, halfHeight: 0.5, straighten: straighten)
            ),
            height,
            width / aspect
        )

        var result = self
        result.centerX = 0
        result.centerY = 0
        result.width = aspect * keptHeight / width
        result.height = keptHeight / height
        return result.sanitized
    }

    /// The largest `t` for which every `center + t × offset` lies inside the convex `quad`, which
    /// contains `reference`. Each corner against each edge's half-plane bounds `t` linearly.
    static func scaleLimit(quad: [SIMD2<Double>], inside reference: SIMD2<Double>, center: SIMD2<Double>, offsets: [SIMD2<Double>]) -> Double {
        var limit = Double.infinity

        for (index, a) in quad.enumerated() {
            let edge = quad[(index + 1) % quad.count] - a
            var normal = SIMD2(-edge.y, edge.x)
            if (normal * (reference - a)).sum() < 0 {
                normal = -normal
            }

            let room = max(0, (normal * (center - a)).sum())

            for offset in offsets {
                let toward = (normal * offset).sum()
                if toward < 0 {
                    limit = min(limit, room / -toward)
                }
            }
        }

        return limit
    }

    /// The rotation about the in-plane axis `axis`, in a y-up frame, by its length in radians (Rodrigues).
    /// One component alone is ``rotationX(_:)`` or ``rotationY(_:)`` exactly.
    private static func rotation(about axis: SIMD2<Double>) -> Homography {
        if axis.y == 0 { return rotationX(axis.x) }
        if axis.x == 0 { return rotationY(axis.y) }

        let angle = (axis * axis).sum().squareRoot()
        let x = axis.x / angle
        let y = axis.y / angle
        let c = cos(angle)
        let s = sin(angle)
        let t = 1 - c

        return Homography(
            SIMD3(c + t * x * x, t * x * y, s * y),
            SIMD3(t * x * y, c + t * y * y, -s * x),
            SIMD3(-s * y, s * x, c)
        )
    }

    /// The rotation by `angle` radians about x, in a y-up frame.
    private static func rotationX(_ angle: Double) -> Homography {
        Homography(SIMD3(1, 0, 0), SIMD3(0, cos(angle), -sin(angle)), SIMD3(0, sin(angle), cos(angle)))
    }

    /// The rotation by `angle` radians about y, in a y-up frame.
    private static func rotationY(_ angle: Double) -> Homography {
        Homography(SIMD3(cos(angle), 0, sin(angle)), SIMD3(0, 1, 0), SIMD3(-sin(angle), 0, cos(angle)))
    }
}
