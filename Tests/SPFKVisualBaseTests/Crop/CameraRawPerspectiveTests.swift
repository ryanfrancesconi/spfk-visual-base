// Copyright Ryan Francesconi. All Rights Reserved.

import Foundation
import SPFKBase
import SPFKVisualBase
import Testing

/// A perspective converted to and from Lightroom's `crs:PerspectiveVertical` and `PerspectiveHorizontal`,
/// against values Lightroom Classic wrote.
private func distance(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
    ((a - b) * (a - b)).sum().squareRoot()
}

struct CameraRawPerspectiveTests {
    typealias SeededGenerator = CropEditContainmentPinTests.SeededGenerator

    static let width = 4896
    static let height = 3264

    static func lightroom(_ vertical: Double, _ horizontal: Double, width: Int = width, height: Int = height) -> (vertical: Double, horizontal: Double) {
        let crop = CameraRawCrop(top: 0, left: 0, bottom: 1, right: 1, angle: 0, vertical: vertical, horizontal: horizontal)
        let edit = crop.cropEdit(storedWidth: width, storedHeight: height, fileOrientation: 1)
        return (edit.vertical, edit.horizontal)
    }

    // MARK: - Units

    @Test(arguments: [(8.84, 20.0), (17.28, 40.0)])
    func singleAxisMatchesLightroom(angle: Double, value: Double) {
        let vertical = CameraRawCrop(CropEdit(vertical: angle), storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 1)
        #expect(abs(vertical.vertical - value) < 0.01)
        #expect(vertical.horizontal == 0)

        let horizontal = CameraRawCrop(CropEdit(horizontal: angle), storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 1)
        #expect(abs(horizontal.horizontal - value) < 0.01)
        #expect(horizontal.vertical == 0)
    }

    // MARK: - Frame

    /// `R-RL-V20.xmp`: Vertical +20 set on a picture turned left is stored as Horizontal -20.
    @Test func displayedVerticalOnTag8IsStoredHorizontal() {
        let crop = CameraRawCrop(CropEdit(vertical: 8.84), storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 8)
        #expect(abs(crop.vertical) < 0.01)
        #expect(abs(crop.horizontal - -20) < 0.01)
    }

    /// `D-V20.dng`: stored Horizontal -20 on a 6000×4000 tag-8 file is Vertical +20 as shown.
    @Test func storedHorizontalOnTag8ReadsAsDisplayedVertical() {
        let crop = CameraRawCrop(top: 0, left: 0, bottom: 1, right: 1, angle: 0, vertical: 0, horizontal: -20)
        let edit = crop.cropEdit(storedWidth: 6000, storedHeight: 4000, fileOrientation: 8)
        #expect(abs(edit.vertical - 8.84) < 0.01)
        #expect(abs(edit.horizontal) < 1e-9)
    }

    // MARK: - Two axes

    @Test func twoAxesReadAsOneTilt() {
        let crop = CameraRawCrop(top: 0, left: 0, bottom: 1, right: 1, angle: 0, vertical: 20, horizontal: 20)
        let edit = crop.cropEdit(storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 1)
        #expect(edit.perspectiveOrder == .combined)
        #expect(abs(edit.vertical - edit.horizontal) < 1e-12)
        // Each axis reads as it would alone.
        #expect(abs(edit.vertical - Self.lightroom(20, 0).vertical) < 1e-12)
        #expect(abs(edit.vertical - 8.84) < 0.01)

        let back = CameraRawCrop(edit, storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 1)
        #expect(abs(back.vertical - 20) < 1e-9)
        #expect(abs(back.horizontal - 20) < 1e-9)
    }

    // MARK: - The combined order

    @Test(arguments: [(12.0, 0.0), (0.0, -9.0)])
    func combinedSingleAxisIsVerticalLast(vertical: Double, horizontal: Double) {
        let combined = CropEdit(vertical: vertical, horizontal: horizontal, perspectiveOrder: .combined)
        let verticalLast = CropEdit(vertical: vertical, horizontal: horizontal, perspectiveOrder: .verticalLast)
        let a = combined.perspective(imageWidth: Self.width, imageHeight: Self.height)
        let b = verticalLast.perspective(imageWidth: Self.width, imageHeight: Self.height)
        #expect(a.row0 == b.row0)
        #expect(a.row1 == b.row1)
        #expect(a.row2 == b.row2)
    }

    /// One tilt about the axis `(v, h)`: it differs from both two-rotation orders, and its sign follows each axis.
    @Test func combinedIsOneTilt() {
        let point = SIMD2(100.0, 200.0)
        func moved(_ order: PerspectiveOrder) -> SIMD2<Double> {
            CropEdit(vertical: 10, horizontal: 10, perspectiveOrder: order).perspective(imageWidth: Self.width, imageHeight: Self.height).apply(point)
        }
        #expect(distance(moved(.combined), moved(.verticalLast)) > 1)
        #expect(distance(moved(.combined), moved(.horizontalLast)) > 1)

        // Lightroom's measured shape: the bottom row points along (h, v), the single-axis rows added.
        let tilt = CropEdit(vertical: 10, horizontal: 4, perspectiveOrder: .combined).perspective(imageWidth: Self.width, imageHeight: Self.height)
        #expect(abs(tilt.row2.x / tilt.row2.y - 0.4) < 1e-12)
        #expect(tilt.row2.x < 0)
    }

    @Test(arguments: OrientationEdit.allCases)
    func combinedIsEquivariant(tag: OrientationEdit) {
        let displayedWidth = tag.swapsDimensions ? Self.height : Self.width
        let displayedHeight = tag.swapsDimensions ? Self.width : Self.height
        let displayedSize = SIMD2(Double(displayedWidth), Double(displayedHeight))
        let storedSize = SIMD2(Double(Self.width), Double(Self.height))

        let crop = CropEdit(vertical: 11, horizontal: -6, perspectiveOrder: .combined)
        let stored = crop.unoriented(fileOrientation: tag.rawValue)
        #expect(stored.perspectiveOrder == .combined)

        let displayedMap = crop.perspective(imageWidth: displayedWidth, imageHeight: displayedHeight)
        let storedMap = stored.perspective(imageWidth: Self.width, imageHeight: Self.height)

        func toStored(_ point: SIMD2<Double>) -> SIMD2<Double> {
            tag.displayedUnitPoint(forShown: point / displayedSize) * storedSize
        }

        for point in [SIMD2(0.0, 0.0), SIMD2(displayedSize.x, 0), displayedSize, SIMD2(0, displayedSize.y), SIMD2(700, 1300)] {
            let carriedThenBuilt = storedMap.apply(toStored(point))
            let builtThenCarried = toStored(displayedMap.apply(point))
            #expect(distance(carriedThenBuilt, builtThenCarried) < 1e-6)
        }
    }

    @Test func combinedFlipsToItself() {
        #expect(PerspectiveOrder.combined.flipped == .combined)
    }

    // MARK: - Crop edges

    /// `R-V20-CC`: Lightroom's Constrain Crop at Vertical 20, a centered 0.938124 of its corrected frame.
    @Test func constrainedCropReadsAsOurLargestCentered() {
        let crop = CameraRawCrop(top: 0.030938, left: 0.030938, bottom: 0.969062, right: 0.969062, angle: 0, vertical: 20, horizontal: 0)
        let edit = crop.cropEdit(storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 1)

        #expect(abs(edit.width - 0.94940) < 0.00005)
        #expect(abs(edit.height - 0.94940) < 0.00005)
        #expect(abs(edit.centerX) < 1e-9)
        #expect(abs(edit.centerY) < 1e-9)

        let largest = CropEdit.largestCentered(
            aspect: Double(Self.width) / Double(Self.height),
            imageWidth: Self.width,
            imageHeight: Self.height,
            vertical: edit.vertical
        )
        #expect(abs(edit.width - largest.width) < 0.0005)
    }

    @Test(arguments: OrientationEdit.allCases)
    func roundTripUnderEveryTag(tag: OrientationEdit) {
        var generator = SeededGenerator(state: UInt64(tag.rawValue))

        for _ in 0 ..< 20 {
            let lightroomVertical = Double(Int.random(in: -27 ... 27, using: &generator))
            var lightroomHorizontal = Double(Int.random(in: -27 ... 27, using: &generator))
            if lightroomHorizontal == 0 { lightroomHorizontal = 5 }
            let angles = Self.lightroom(lightroomVertical, lightroomHorizontal)

            let storedCrop = CropEdit(
                centerX: Double.random(in: -0.05 ... 0.05, using: &generator),
                centerY: Double.random(in: -0.05 ... 0.05, using: &generator),
                width: Double.random(in: 0.3 ... 0.5, using: &generator),
                height: Double.random(in: 0.3 ... 0.5, using: &generator),
                straighten: Double.random(in: -5 ... 5, using: &generator),
                vertical: angles.vertical,
                horizontal: angles.horizontal,
                perspectiveOrder: .combined
            )
            let crop = storedCrop.oriented(fileOrientation: tag.rawValue)
            #expect(crop.perspectiveOrder == .combined || lightroomVertical == 0)

            let raw = CameraRawCrop(crop, storedWidth: Self.width, storedHeight: Self.height, fileOrientation: tag.rawValue)
            let back = raw.cropEdit(storedWidth: Self.width, storedHeight: Self.height, fileOrientation: tag.rawValue)

            #expect(abs(back.centerX - crop.centerX) < 1e-6)
            #expect(abs(back.centerY - crop.centerY) < 1e-6)
            #expect(abs(back.width - crop.width) < 1e-6)
            #expect(abs(back.height - crop.height) < 1e-6)
            #expect(abs(back.straighten - crop.straighten) < 1e-6)
            #expect(abs(back.vertical - crop.vertical) < 1e-6)
            #expect(abs(back.horizontal - crop.horizontal) < 1e-6)
            #expect(back.perspectiveOrder == crop.perspectiveOrder)
        }
    }

    /// Reading does not round, though Lightroom only ever writes whole numbers.
    @Test func readKeepsAFractionalValue() {
        let crop = CameraRawCrop(top: 0, left: 0, bottom: 1, right: 1, angle: 0, vertical: 25.5, horizontal: 0)
        let edit = crop.cropEdit(storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 1)
        let back = CameraRawCrop(edit, storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 1)
        #expect(abs(back.vertical - 25.5) < 1e-9)
    }

    // MARK: - Zero perspective

    @Test func noPerspectiveIsTodaysConversion() {
        let crop = CropEdit(centerX: 0.1, centerY: -0.05, width: 0.5, height: 0.6, straighten: 3)
        let raw = CameraRawCrop(crop, storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 6)
        #expect(raw.vertical == 0)
        #expect(raw.horizontal == 0)

        let stored = crop.unoriented(fileOrientation: 6).contained(imageWidth: Self.width, imageHeight: Self.height)
        let corners = stored.corners(imageWidth: Self.width, imageHeight: Self.height)
        #expect(raw.top == corners[0].y / Double(Self.height))
        #expect(raw.left == corners[0].x / Double(Self.width))
        #expect(raw.bottom == corners[2].y / Double(Self.height))
        #expect(raw.right == corners[2].x / Double(Self.width))
        #expect(raw.angle == -stored.straighten)
    }

    // MARK: - Codable

    @Test func decodesWithoutPerspectiveKeys() throws {
        let json = Data(#"{"top":0.1,"left":0.2,"bottom":0.9,"right":0.8,"angle":1.5}"#.utf8)
        let crop = try JSONDecoder().decode(CameraRawCrop.self, from: json)
        #expect(crop == CameraRawCrop(top: 0.1, left: 0.2, bottom: 0.9, right: 0.8, angle: 1.5))

        let carrying = CameraRawCrop(top: 0.1, left: 0.2, bottom: 0.9, right: 0.8, angle: 1.5, vertical: 20, horizontal: -7)
        let decoded = try JSONDecoder().decode(CameraRawCrop.self, from: JSONEncoder().encode(carrying))
        #expect(decoded == carrying)
    }

    // MARK: - Limit and snap

    /// Each axis is limited on its own to the file's reach; the pair's combined tilt is not.
    @Test func combinesAxesLimitsEachAxisAndSnaps() {
        let crop = CropEdit().perspective(
            toShownVertical: 20, horizontal: -20, orientation: .up,
            imageWidth: Self.width, imageHeight: Self.height, combinesAxes: true
        )
        let reach = CropEdit.cameraRawPerspectiveReach(imageWidth: Self.width, imageHeight: Self.height)
        #expect(crop.vertical == reach)
        #expect(crop.horizontal == -reach)
        #expect(crop.perspectiveOrder == .combined)

        let raw = CameraRawCrop(crop, storedWidth: Self.width, storedHeight: Self.height, fileOrientation: 1)
        #expect(abs(raw.vertical - 40) < 1e-9)
        #expect(abs(raw.horizontal + 40) < 1e-9)
    }

    @Test func combinesAxesSnapsToALightroomValue() {
        let crop = CropEdit().perspective(
            toShownVertical: 8.9, horizontal: 0, orientation: .up,
            imageWidth: Self.width, imageHeight: Self.height, combinesAxes: true
        )
        #expect(crop.vertical == Self.lightroom(20, 0).vertical)
        #expect(crop.horizontal == 0)
    }

    /// The snap is in the stored frame, which a quarter turn swaps and signs.
    @Test(arguments: OrientationEdit.allCases)
    func combinesAxesSnapsInTheStoredFrame(tag: OrientationEdit) {
        let displayedWidth = tag.swapsDimensions ? Self.height : Self.width
        let displayedHeight = tag.swapsDimensions ? Self.width : Self.height
        let crop = CropEdit().perspective(
            toShownVertical: 7.3, horizontal: -3.1, orientation: .up,
            imageWidth: displayedWidth, imageHeight: displayedHeight, combinesAxes: true
        )
        let raw = CameraRawCrop(crop, storedWidth: Self.width, storedHeight: Self.height, fileOrientation: tag.rawValue)
        #expect(abs(raw.vertical - raw.vertical.rounded()) < 1e-9)
        #expect(abs(raw.horizontal - raw.horizontal.rounded()) < 1e-9)
    }

    /// One axis moving leaves the other's angle bit-identical, all the way to the reach.
    @Test(arguments: [false, true])
    func movingOneAxisLeavesTheOtherBitIdentical(movesHorizontal: Bool) {
        let first = CropEdit().perspective(
            toShownVertical: movesHorizontal ? 17.3 : 0, horizontal: movesHorizontal ? 0 : -17.3, orientation: .up,
            imageWidth: Self.width, imageHeight: Self.height, combinesAxes: true
        )

        for step in 0 ... 40 {
            let moving = Double(step) * 0.5
            let moved = first.perspective(
                toShownVertical: movesHorizontal ? first.vertical : moving, horizontal: movesHorizontal ? moving : first.horizontal,
                orientation: .up, imageWidth: Self.width, imageHeight: Self.height, combinesAxes: true
            )
            if movesHorizontal {
                #expect(moved.vertical == first.vertical, "at \(moving)")
            } else {
                #expect(moved.horizontal == first.horizontal, "at \(moving)")
            }
        }
    }

    /// The slider's end is the largest single-axis value Lightroom stores within the limit.
    @Test(arguments: [(4896, 3264), (4000, 3000), (3000, 4000)])
    func theReachIsTheLargestStorableValue(width: Int, height: Int) {
        let reach = CropEdit.cameraRawPerspectiveReach(imageWidth: width, imageHeight: height)
        let value = CameraRawCrop.lightroomPerspective(vertical: reach, horizontal: 0, imageWidth: width, imageHeight: height).vertical

        #expect(abs(value - value.rounded()) < 1e-6)
        #expect(reach <= CropEdit.cameraRawPerspectiveLimit)
        let next = CameraRawCrop.perspectiveAngles(lightroomVertical: value.rounded() + 1, lightroomHorizontal: 0, imageWidth: width, imageHeight: height)
        #expect(next.vertical > CropEdit.cameraRawPerspectiveLimit)

        let end = CropEdit().perspective(
            toShownVertical: reach, horizontal: 0, orientation: .up, imageWidth: width, imageHeight: height, combinesAxes: true
        )
        #expect(abs(end.vertical - reach) < 1e-9)
    }

    @Test func theReachOnAThreeByTwoFileIsLightroom40() {
        let reach = CropEdit.cameraRawPerspectiveReach(imageWidth: Self.width, imageHeight: Self.height)
        #expect(abs(reach - Self.lightroom(40, 0).vertical) < 1e-9)
    }

    @Test func withoutCombinesAxesNothingChanges() {
        let crop = CropEdit().perspective(toShownVertical: 20, horizontal: 20, orientation: .up, imageWidth: Self.width, imageHeight: Self.height)
        #expect(crop.vertical == 20)
        #expect(crop.horizontal == 20)
        #expect(crop.perspectiveOrder == .verticalLast)
    }
}
