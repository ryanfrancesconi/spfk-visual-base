// Copyright Ryan Francesconi. All Rights Reserved.

import Foundation
import SPFKBase
import SPFKVisualBase
import Testing

struct CropEditPerspectiveTests {
    typealias SeededGenerator = CropEditContainmentPinTests.SeededGenerator

    static let sizes: [(Int, Int)] = [(1200, 800), (1201, 799), (4032, 3024), (3024, 4032), (6000, 4000), (800, 800)]

    private static func length(_ v: SIMD2<Double>) -> Double {
        (v * v).sum().squareRoot()
    }

    /// Inside or on the edge of a convex polygon given clockwise on screen (y down).
    static func isInside(_ point: SIMD2<Double>, polygon: [SIMD2<Double>], tolerance: Double = 1e-6) -> Bool {
        CropCanvasTests.isInside(point, polygon: polygon, tolerance: tolerance)
    }

    private static func randomCrop(using generator: inout SeededGenerator) -> CropEdit {
        CropEdit(
            centerX: .random(in: -0.3 ... 0.3, using: &generator),
            centerY: .random(in: -0.3 ... 0.3, using: &generator),
            width: .random(in: 0.05 ... 1, using: &generator),
            height: .random(in: 0.05 ... 1, using: &generator),
            straighten: .random(in: -45 ... 45, using: &generator),
            vertical: .random(in: -30 ... 30, using: &generator),
            horizontal: .random(in: -30 ... 30, using: &generator)
        )
    }

    // MARK: - The map

    @Test func noPerspectiveIsTheIdentityMap() {
        let crop = CropEdit(width: 0.5, height: 0.5, straighten: 12)
        #expect(!crop.hasPerspective)
        #expect(crop.perspective(imageWidth: 1200, imageHeight: 800) == .identity)
        #expect(crop.pictureQuad(imageWidth: 1200, imageHeight: 800) == [SIMD2(0, 0), SIMD2(1200, 0), SIMD2(1200, 800), SIMD2(0, 800)])
    }

    @Test(arguments: sizes)
    func thePicturesCenterStaysPut(width: Int, height: Int) {
        var generator = SeededGenerator(state: UInt64(width + height))
        let center = SIMD2(Double(width), Double(height)) / 2

        for _ in 0 ..< 200 {
            let crop = Self.randomCrop(using: &generator)
            let moved = crop.perspective(imageWidth: width, imageHeight: height).apply(center)
            #expect(Self.length(moved - center) < 1e-6, "\(crop)")
        }
    }

    /// Photos' signs: Vertical +N narrows the top, Horizontal +N narrows the left.
    @Test func positiveAnglesNarrowTheTopAndTheLeft() {
        for angle in [5.0, 15, 30] {
            let up = CropEdit(vertical: angle).pictureQuad(imageWidth: 4032, imageHeight: 3024)
            #expect(Self.length(up[1] - up[0]) < Self.length(up[2] - up[3]), "vertical \(angle)")

            let down = CropEdit(vertical: -angle).pictureQuad(imageWidth: 4032, imageHeight: 3024)
            #expect(Self.length(down[1] - down[0]) > Self.length(down[2] - down[3]), "vertical \(-angle)")

            let left = CropEdit(horizontal: angle).pictureQuad(imageWidth: 4032, imageHeight: 3024)
            #expect(Self.length(left[3] - left[0]) < Self.length(left[2] - left[1]), "horizontal \(angle)")
        }
    }

    @Test func theInverseUndoesTheMapAndComposingAppliesTheOtherFirst() {
        let map = CropEdit(vertical: 17, horizontal: -9).perspective(imageWidth: 3000, imageHeight: 2000)
        let shift = Homography.translation(SIMD2(40, -7))
        let points = [SIMD2(0.0, 0), SIMD2(3000, 0), SIMD2(1234, 1777), SIMD2(-50, 2100)]

        for point in points {
            #expect(Self.length(map.inverse.apply(map.apply(point)) - point) < 1e-6)
            #expect(Self.length(map.composed(after: shift).apply(point) - map.apply(shift.apply(point))) < 1e-6)
        }
    }

    // MARK: - Containment

    @Test(arguments: sizes)
    func aContainedCropLiesInsideTheCorrectedPictureAndIsTight(width: Int, height: Int) {
        var generator = SeededGenerator(state: UInt64(width * 7 + height))
        var shrunk = 0

        for _ in 0 ..< 1000 {
            let crop = Self.randomCrop(using: &generator)
            let quad = crop.pictureQuad(imageWidth: width, imageHeight: height)
            let contained = crop.contained(imageWidth: width, imageHeight: height)

            for corner in contained.corners(imageWidth: width, imageHeight: height) {
                #expect(Self.isInside(corner, polygon: quad, tolerance: 1e-6), "\(crop)")
            }

            // At the size floor the result may still reach outside; a center outside the quad has no room.
            guard contained != crop, contained.width > 0.0101, contained.height > 0.0101 else { continue }
            shrunk += 1

            var grown = contained
            grown.width *= 1.01
            grown.height *= 1.01
            let outside = grown.corners(imageWidth: width, imageHeight: height).contains { !Self.isInside($0, polygon: quad, tolerance: 0) }
            #expect(outside, "\(crop) is not tight")
        }

        #expect(shrunk > 100)
    }

    @Test(arguments: sizes)
    func theLargestCenteredCropFillsTheCorrectedPicture(width: Int, height: Int) {
        var generator = SeededGenerator(state: UInt64(width * 13 + height))

        for _ in 0 ..< 500 {
            let aspect = Double.random(in: 0.3 ... 3, using: &generator)
            let crop = CropEdit.largestCentered(
                aspect: aspect, imageWidth: width, imageHeight: height,
                straighten: .random(in: -45 ... 45, using: &generator),
                vertical: .random(in: -30 ... 30, using: &generator),
                horizontal: .random(in: -30 ... 30, using: &generator)
            )
            let quad = crop.pictureQuad(imageWidth: width, imageHeight: height)
            let corners = crop.corners(imageWidth: width, imageHeight: height)

            #expect(abs(crop.width * Double(width) / (crop.height * Double(height)) - aspect) < 1e-9)
            for corner in corners {
                #expect(Self.isInside(corner, polygon: quad), "\(crop)")
            }

            guard crop.width < 1 - 1e-9, crop.height < 1 - 1e-9 else { continue }

            var grown = crop
            grown.width *= 1.01
            grown.height *= 1.01
            #expect(grown.corners(imageWidth: width, imageHeight: height).contains { !Self.isInside($0, polygon: quad, tolerance: 0) }, "\(crop)")
        }
    }

    @Test func croppingToAnAspectKeepsThePerspective() {
        let crop = CropEdit.cropping(
            to: .ratio4x5, displayedWidth: 4032, displayedHeight: 3024, straighten: 5, vertical: 10, horizontal: -6, perspectiveOrder: .horizontalLast
        )
        #expect(crop.vertical == 10 && crop.horizontal == -6 && crop.perspectiveOrder == .horizontalLast && crop.aspect == .ratio4x5)

        let applied = CropEdit(vertical: 10, horizontal: -6, perspectiveOrder: .horizontalLast)
            .applyingAspect(.square, swapped: false, displayedWidth: 4032, displayedHeight: 3024, orientation: .up)
        #expect(applied.vertical == 10 && applied.horizontal == -6 && applied.perspectiveOrder == .horizontalLast)
        for corner in applied.corners(imageWidth: 4032, imageHeight: 3024) {
            #expect(Self.isInside(corner, polygon: applied.pictureQuad(imageWidth: 4032, imageHeight: 3024)))
        }
    }

    // MARK: - Editing

    @Test(arguments: OrientationEdit.allCases)
    func correctingAsShownReadsBackAsShown(orientation: OrientationEdit) {
        let base = CropEdit(centerX: 0.05, centerY: -0.04, width: 0.6, height: 0.5, straighten: 4)
        let corrected = base.perspective(toShownVertical: 12, horizontal: -7, orientation: orientation, imageWidth: 3000, imageHeight: 2000)
        let canvas = CropCanvas(crop: corrected, imageWidth: 3000, imageHeight: 2000, orientation: orientation)

        #expect(canvas.shownVertical == 12 && canvas.shownHorizontal == -7, "\(orientation)")
        #expect(corrected.centerX == base.centerX && corrected.centerY == base.centerY && corrected.straighten == base.straighten)

        let back = base.perspective(toShownVertical: 0, horizontal: 0, orientation: orientation, imageWidth: 3000, imageHeight: 2000)
        #expect(back == base)
    }

    // MARK: - Values

    @Test func anglesAreClampedAndPartOfIdentity() {
        let crop = CropEdit(vertical: 45, horizontal: .nan)
        #expect(crop.vertical == 30 && crop.horizontal == 0)
        #expect(!crop.isIdentity && crop.hasPerspective)
        #expect(CropEdit(horizontal: -31).horizontal == -30)
    }

    @Test func theAnglesSurviveCodingAndOldDataReadsAsNone() throws {
        let crop = CropEdit(centerX: 0.1, width: 0.5, height: 0.4, straighten: 3, vertical: 12.5, horizontal: -4.2, aspect: .ratio4x5)
        let decoded = try JSONDecoder().decode(CropEdit.self, from: JSONEncoder().encode(crop))
        #expect(decoded == crop)

        let old = Data(#"{"centerX":0,"centerY":0,"width":0.5,"height":0.5,"straighten":2,"aspect":"freeform"}"#.utf8)
        let read = try JSONDecoder().decode(CropEdit.self, from: old)
        #expect(read.vertical == 0 && read.horizontal == 0 && read.straighten == 2)
    }
}
