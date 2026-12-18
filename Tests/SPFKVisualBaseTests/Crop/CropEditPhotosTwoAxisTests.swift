// Copyright Ryan Francesconi. All Rights Reserved.

import Foundation
import SPFKBase
import SPFKVisualBase
import Testing

/// Photos' Vertical and Horizontal set together, as measured from its export: Core Image's pitch and
/// yaw at 28 mm with each slider's sign flipped, the yaw rotation applied to the point first and the
/// pitch last, as shown, with the center fixed by a translation.
struct CropEditPhotosTwoAxisTests {
    /// IMG_1330's displayed size, the measured file.
    static let width = 3024
    static let height = 4032

    private static func rx(_ a: Double) -> (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>) {
        (SIMD3(1, 0, 0), SIMD3(0, cos(a), -sin(a)), SIMD3(0, sin(a), cos(a)))
    }

    private static func ry(_ a: Double) -> (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>) {
        (SIMD3(cos(a), 0, sin(a)), SIMD3(0, 1, 0), SIMD3(-sin(a), 0, cos(a)))
    }

    private static func apply(_ m: (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>), _ v: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3((m.0 * v).sum(), (m.1 * v).sum(), (m.2 * v).sum())
    }

    /// The reference map in a `width × height` shown picture's pixels, y down: `Rx(-pitch) · Ry(-yaw)`
    /// in its centered y-up frame, pitch `-vertical` and yaw `-horizontal`.
    static func photosMap(vertical: Double, horizontal: Double, width: Int, height: Int) -> (SIMD2<Double>) -> SIMD2<Double> {
        let w = Double(width)
        let h = Double(height)
        let focal = 28 / 43.27 * (w * w + h * h).squareRoot()
        let pitch = -vertical * .pi / 180
        let yaw = -horizontal * .pi / 180

        func project(_ p: SIMD2<Double>) -> SIMD2<Double> {
            let v = SIMD3(p.x / focal, p.y / focal, 1)
            let r = apply(rx(-pitch), apply(ry(-yaw), v))
            return SIMD2(focal * r.x / r.z, focal * r.y / r.z)
        }

        let center = project(.zero)
        return { point in
            let centered = SIMD2(point.x - w / 2, h / 2 - point.y)
            let moved = project(centered) - center
            return SIMD2(moved.x + w / 2, h / 2 - moved.y)
        }
    }

    /// Set from a reset crop under any pending orientation, the correction as shown is Photos'.
    @Test(arguments: OrientationEdit.allCases)
    func bothSlidersAsShownArePhotosTwoAxisCorrection(orientation: OrientationEdit) {
        let crop = CropEdit().perspective(
            toShownVertical: 15, horizontal: 15, orientation: orientation,
            imageWidth: Self.width, imageHeight: Self.height
        )
        let canvas = CropCanvas(crop: crop, imageWidth: Self.width, imageHeight: Self.height, orientation: orientation)
        let shown = canvas.shownSize
        let reference = Self.photosMap(vertical: 15, horizontal: 15, width: Int(shown.x), height: Int(shown.y))

        for point in [SIMD2(0.0, 0), SIMD2(shown.x, 0), shown, SIMD2(0, shown.y), SIMD2(700, 1900)] {
            let expected = reference(point)
            let actual = canvas.shownPerspective.apply(point)
            let distance = ((expected - actual) * (expected - actual)).sum().squareRoot()
            #expect(distance < 1e-6, "\(orientation) \(point): \(expected) against \(actual)")
        }
    }
}

// MARK: - Order

extension CropEditPhotosTwoAxisTests {
    static let both = CropEdit(width: 0.6, height: 0.6, vertical: 12, horizontal: -8)

    /// A quarter turn trades the axes and so the order; a mirror or half turn keeps it.
    @Test(arguments: OrientationEdit.allCases, PerspectiveOrder.allCases)
    func aQuarterTurnFlipsTheOrder(tag: OrientationEdit, order: PerspectiveOrder) {
        var crop = Self.both
        crop.perspectiveOrder = order
        let expected = tag.swapsDimensions ? order.flipped : order

        #expect(crop.unoriented(fileOrientation: tag.rawValue).perspectiveOrder == expected, "\(tag)")
        #expect(crop.oriented(fileOrientation: tag.rawValue).perspectiveOrder == expected, "\(tag)")
        #expect(crop.unoriented(fileOrientation: tag.rawValue).oriented(fileOrientation: tag.rawValue) == crop, "\(tag)")
    }

    /// Either order, the correction shown under a pending orientation, or carried through the same
    /// tag, is the same map point for point.
    @Test(arguments: OrientationEdit.allCases, PerspectiveOrder.allCases)
    func eitherOrderIsCarriedExactly(orientation: OrientationEdit, order: PerspectiveOrder) {
        var crop = Self.both
        crop.perspectiveOrder = order
        let canvas = CropCanvas(crop: crop, imageWidth: Self.width, imageHeight: Self.height, orientation: orientation)
        let displayedMap = crop.perspective(imageWidth: Self.width, imageHeight: Self.height)
        let displayed = SIMD2(Double(Self.width), Double(Self.height))
        let shownSize = canvas.shownSize

        func shown(_ point: SIMD2<Double>) -> SIMD2<Double> {
            orientation.shownUnitPoint(forDisplayed: point / displayed) * shownSize
        }

        // Read as a crop of stored pixels, `crop` oriented by the same tag lands in the same space.
        let tagged = crop.oriented(fileOrientation: orientation.rawValue)
            .perspective(imageWidth: Int(shownSize.x), imageHeight: Int(shownSize.y))

        for point in [SIMD2(0.0, 0), SIMD2(displayed.x, 0), displayed, SIMD2(900, 2900)] {
            let expected = shown(displayedMap.apply(point))
            let viaCanvas = canvas.shownPerspective.apply(shown(point))
            #expect(((expected - viaCanvas) * (expected - viaCanvas)).sum().squareRoot() < 1e-6, "\(orientation) \(order)")

            let viaTag = tagged.apply(shown(point))
            #expect(((expected - viaTag) * (expected - viaTag)).sum().squareRoot() < 1e-6, "\(orientation) \(order)")
        }
    }

    @Test(arguments: OrientationEdit.allCases)
    func aCorrectionFromNoneTakesPhotosOrderAsShown(orientation: OrientationEdit) {
        for base in [CropEdit(), CropEdit(vertical: 6), CropEdit(horizontal: -4)] {
            let crop = base.perspective(toShownVertical: 10, horizontal: -6, orientation: orientation, imageWidth: Self.width, imageHeight: Self.height)
            #expect(crop.perspectiveOrder == (orientation.swapsDimensions ? .horizontalLast : .verticalLast), "\(orientation) \(base)")
        }
    }

    /// After a Rotate, a slider touched on a crop with both angles keeps its order, so the picture holds
    /// until the angle moves.
    @Test(arguments: OrientationEdit.allCases)
    func aSecondGestureKeepsTheOrder(orientation: OrientationEdit) {
        let base = CropEdit().perspective(toShownVertical: 10, horizontal: -6, orientation: .up, imageWidth: Self.width, imageHeight: Self.height)
        let canvas = CropCanvas(crop: base, imageWidth: Self.width, imageHeight: Self.height, orientation: orientation)

        let untouched = base.perspective(
            toShownVertical: canvas.shownVertical, horizontal: canvas.shownHorizontal, orientation: orientation,
            imageWidth: Self.width, imageHeight: Self.height
        )
        #expect(untouched.perspectiveOrder == .verticalLast)
        #expect(abs(untouched.vertical - base.vertical) < 1e-12 && abs(untouched.horizontal - base.horizontal) < 1e-12)

        let moved = base.perspective(
            toShownVertical: canvas.shownVertical + 3, horizontal: canvas.shownHorizontal, orientation: orientation,
            imageWidth: Self.width, imageHeight: Self.height
        )
        #expect(moved.perspectiveOrder == .verticalLast, "\(orientation)")
    }

    @Test func resettingReturnsTheDefaultOrder() {
        let base = CropEdit(vertical: 5, horizontal: 5, perspectiveOrder: .horizontalLast)
        #expect(base.perspectiveOrder == .horizontalLast)

        let reset = base.perspective(toShownVertical: 0, horizontal: 0, orientation: .up, imageWidth: Self.width, imageHeight: Self.height)
        #expect(reset.perspectiveOrder == .verticalLast)
        #expect(reset == CropEdit())

        // One angle alone is the same picture in either order, so it carries none.
        #expect(CropEdit(vertical: 5, perspectiveOrder: .horizontalLast) == CropEdit(vertical: 5))
    }

    @Test func theOrderSurvivesCodingAndOldDataReadsAsTheDefault() throws {
        let crop = CropEdit(vertical: 5, horizontal: -3, perspectiveOrder: .horizontalLast)
        let decoded = try JSONDecoder().decode(CropEdit.self, from: JSONEncoder().encode(crop))
        #expect(decoded == crop)

        let old = #"{"centerX":0,"centerY":0,"width":1,"height":1,"straighten":0,"vertical":5,"horizontal":-3,"aspect":"freeform"}"#
        let read = try JSONDecoder().decode(CropEdit.self, from: Data(old.utf8))
        #expect(read.perspectiveOrder == .verticalLast)
    }
}
