// Copyright Ryan Francesconi. All Rights Reserved.

import Foundation
import SPFKBase
import SPFKVisualBase
import Testing

struct CropCanvasTests {
    static let width = 3000
    static let height = 2000

    static let straightens: [Double] = [0, 7, -20]

    /// A centered and an off-center crop at `straighten`, each inside the picture.
    static func crops(straighten: Double) -> [CropEdit] {
        [
            CropEdit(width: 0.6, height: 0.5, straighten: straighten),
            CropEdit(centerX: 0.12, centerY: -0.09, width: 0.4, height: 0.35, straighten: straighten),
        ].map { $0.contained(imageWidth: width, imageHeight: height) }
    }

    private func isClose(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool {
        abs(a - b) < tolerance
    }

    @Test(arguments: OrientationEdit.allCases)
    func aFrameMapsBackToTheSameCrop(orientation: OrientationEdit) {
        for straighten in Self.straightens {
            for crop in Self.crops(straighten: straighten) {
                let canvas = CropCanvas(crop: crop, imageWidth: Self.width, imageHeight: Self.height, orientation: orientation)
                let back = canvas.crop(frameCenter: canvas.frameCenter, frameSize: canvas.frameSize, base: crop)

                #expect(isClose(back.centerX, crop.centerX) && isClose(back.centerY, crop.centerY), "\(orientation) \(straighten)°")
                #expect(isClose(back.width, crop.width) && isClose(back.height, crop.height), "\(orientation) \(straighten)°")
                #expect(back.straighten == crop.straighten && back.aspect == crop.aspect)
            }
        }
    }

    @Test func theBoundingBoxIsThePictureUnturnedAndGrowsToItsDiagonalAt45Degrees() {
        let flat = CropCanvas(crop: CropEdit(), imageWidth: Self.width, imageHeight: Self.height, orientation: .right)
        #expect(flat.boundingSize == flat.shownSize)
        #expect(flat.shownSize == SIMD2(2000, 3000))

        let turned = CropCanvas(crop: CropEdit(straighten: 45), imageWidth: Self.width, imageHeight: Self.height, orientation: .up)
        let side = Double(Self.width + Self.height) / 2.squareRoot()
        #expect(isClose(turned.boundingSize.x, side, 1e-6) && isClose(turned.boundingSize.y, side, 1e-6))
    }

    /// A mirror reverses the turn as shown.
    @Test func aMirrorNegatesTheShownAngle() {
        let crop = CropEdit(straighten: 7)

        for orientation in OrientationEdit.allCases {
            let canvas = CropCanvas(crop: crop, imageWidth: Self.width, imageHeight: Self.height, orientation: orientation)
            #expect(canvas.shownAngle == (orientation.isMirrored ? -7 : 7), "\(orientation)")
        }
    }

    /// The turned picture is the overlay's boundary, so a contained crop's frame lies inside it.
    @Test(arguments: OrientationEdit.allCases)
    func aContainedCropsFrameIsInsideThePicture(orientation: OrientationEdit) {
        for straighten in Self.straightens + [30, -44] {
            for crop in Self.crops(straighten: straighten) {
                let canvas = CropCanvas(crop: crop, imageWidth: Self.width, imageHeight: Self.height, orientation: orientation)
                let half = canvas.frameSize / 2
                let corners = [SIMD2(-half.x, -half.y), SIMD2(half.x, -half.y), half, SIMD2(-half.x, half.y)].map { canvas.frameCenter + $0 }

                for corner in corners {
                    #expect(Self.isInside(corner, polygon: canvas.pictureCorners), "\(orientation) \(straighten)°")
                }
            }
        }
    }

    /// Inside or on the edge of a convex polygon given clockwise on screen (y down).
    static func isInside(_ point: SIMD2<Double>, polygon: [SIMD2<Double>], tolerance: Double = 1e-6) -> Bool {
        for (index, a) in polygon.enumerated() {
            let b = polygon[(index + 1) % polygon.count]
            let edge = b - a
            let toPoint = point - a
            let cross = edge.x * toPoint.y - edge.y * toPoint.x
            let length = (edge.x * edge.x + edge.y * edge.y).squareRoot()
            if cross < -tolerance * length { return false }
        }
        return true
    }
}

// MARK: - Perspective

extension CropCanvasTests {
    static let corrections: [(Double, Double)] = [(10, 0), (0, -8), (10, -8), (-25, 20)]

    static func perspectiveCrops() -> [CropEdit] {
        corrections.flatMap { vertical, horizontal in
            [0.0, 7, -20].flatMap { straighten in
                [
                    CropEdit(width: 0.6, height: 0.5, straighten: straighten, vertical: vertical, horizontal: horizontal),
                    CropEdit(centerX: 0.08, centerY: -0.06, width: 0.4, height: 0.35, straighten: straighten, vertical: vertical, horizontal: horizontal),
                ].map { $0.contained(imageWidth: width, imageHeight: height) }
            }
        }
    }

    /// A displayed pixel as shown under `orientation`.
    private func shownPoint(_ point: SIMD2<Double>, orientation: OrientationEdit, shownSize: SIMD2<Double>) -> SIMD2<Double> {
        let displayed = SIMD2(Double(Self.width), Double(Self.height))
        return orientation.shownUnitPoint(forDisplayed: point / displayed) * shownSize
    }

    /// The shown correction is the displayed one carried through the pending orientation.
    @Test(arguments: OrientationEdit.allCases)
    func theShownCorrectionIsTheDisplayedOneOriented(orientation: OrientationEdit) {
        for (vertical, horizontal) in Self.corrections {
            let crop = CropEdit(vertical: vertical, horizontal: horizontal)
            let canvas = CropCanvas(crop: crop, imageWidth: Self.width, imageHeight: Self.height, orientation: orientation)
            let displayedMap = crop.perspective(imageWidth: Self.width, imageHeight: Self.height)

            for point in [SIMD2(0.0, 0), SIMD2(3000, 0), SIMD2(1200, 1700), SIMD2(3000, 2000)] {
                let expected = shownPoint(displayedMap.apply(point), orientation: orientation, shownSize: canvas.shownSize)
                let actual = canvas.shownPerspective.apply(shownPoint(point, orientation: orientation, shownSize: canvas.shownSize))
                #expect(((expected - actual) * (expected - actual)).sum().squareRoot() < 1e-6, "\(orientation) V\(vertical) H\(horizontal)")
            }
        }
    }

    /// Worked by hand: a turn carries the narrowed edge to another side, and a mirror swaps left and right.
    @Test(arguments: OrientationEdit.allCases)
    func theShownAnglesFollowTheOrientation(orientation: OrientationEdit) {
        let crop = CropEdit(vertical: 10, horizontal: -8)
        let canvas = CropCanvas(crop: crop, imageWidth: Self.width, imageHeight: Self.height, orientation: orientation)
        let expected: (Double, Double) = switch orientation {
        case .up: (10, -8)
        case .upMirrored: (10, 8)
        case .down: (-10, 8)
        case .downMirrored: (-10, -8)
        case .right: (-8, -10)
        case .left: (8, 10)
        case .rightMirrored: (8, -10)
        case .leftMirrored: (-8, 10)
        }

        #expect(canvas.shownVertical == expected.0 && canvas.shownHorizontal == expected.1, "\(orientation): \(canvas.shownVertical), \(canvas.shownHorizontal)")
    }

    @Test(arguments: OrientationEdit.allCases)
    func aFrameWithPerspectiveMapsBackAndLiesInsideThePicture(orientation: OrientationEdit) {
        for crop in Self.perspectiveCrops() {
            let canvas = CropCanvas(crop: crop, imageWidth: Self.width, imageHeight: Self.height, orientation: orientation)
            let back = canvas.crop(frameCenter: canvas.frameCenter, frameSize: canvas.frameSize, base: crop)

            #expect(isClose(back.centerX, crop.centerX) && isClose(back.centerY, crop.centerY), "\(orientation) \(crop)")
            #expect(isClose(back.width, crop.width) && isClose(back.height, crop.height), "\(orientation) \(crop)")
            #expect(back.vertical == crop.vertical && back.horizontal == crop.horizontal && back.perspectiveOrder == crop.perspectiveOrder)

            let half = canvas.frameSize / 2
            let corners = [SIMD2(-half.x, -half.y), SIMD2(half.x, -half.y), half, SIMD2(-half.x, half.y)].map { canvas.frameCenter + $0 }
            for corner in corners {
                #expect(Self.isInside(corner, polygon: canvas.pictureCorners), "\(orientation) \(crop)")
            }

            let box = canvas.boundingSize
            for corner in canvas.pictureCorners {
                #expect(corner.x >= -1e-6 && corner.y >= -1e-6 && corner.x <= box.x + 1e-6 && corner.y <= box.y + 1e-6)
            }
        }
    }
}
