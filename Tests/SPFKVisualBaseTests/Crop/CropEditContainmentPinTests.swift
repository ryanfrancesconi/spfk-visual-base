// Copyright Ryan Francesconi. All Rights Reserved.

import Foundation
import SPFKBase
import SPFKVisualBase
import Testing

/// With no perspective, containment must equal the axis-aligned rule exactly, bit for bit, so every
/// render and save of a crop without perspective is unchanged.
struct CropEditContainmentPinTests {
    /// SplitMix64, so the draws are the same every run.
    struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    static let sizes: [(Int, Int)] = [(1200, 800), (1201, 799), (4032, 3024), (3024, 4032), (800, 800)]

    // MARK: - Reference: the rule against the picture's four sides

    private static func referenceContained(_ crop: CropEdit, imageWidth: Int, imageHeight: Int) -> CropEdit {
        let center = crop.pixelCenter(imageWidth: imageWidth, imageHeight: imageHeight)
        let limits = SIMD2(Double(imageWidth), Double(imageHeight))
        var scale = 1.0

        let halfWidth = crop.width * Double(imageWidth) / 2
        let halfHeight = crop.height * Double(imageHeight) / 2
        let radians = crop.straighten * .pi / 180
        let c = cos(radians)
        let s = sin(radians)
        let offsets = [(-halfWidth, -halfHeight), (halfWidth, -halfHeight), (halfWidth, halfHeight), (-halfWidth, halfHeight)].map { dx, dy in
            SIMD2(c * dx + s * dy, -s * dx + c * dy)
        }

        for offset in offsets {
            for axis in 0 ..< 2 where offset[axis] != 0 {
                let room = offset[axis] > 0 ? limits[axis] - center[axis] : center[axis]
                scale = min(scale, max(0, room) / abs(offset[axis]))
            }
        }

        guard scale < 1 else { return crop }

        var result = crop
        result.width = crop.width * scale
        result.height = crop.height * scale
        return result.sanitized
    }

    private static func referenceLargestCentered(aspect: Double, imageWidth: Int, imageHeight: Int, straighten: Double) -> CropEdit {
        let width = Double(imageWidth)
        let height = Double(imageHeight)
        let radians = straighten * .pi / 180
        let c = abs(cos(radians))
        let s = abs(sin(radians))
        let keptHeight = min(width / (aspect * c + s), height / (aspect * s + c))

        return CropEdit(width: aspect * keptHeight / width, height: keptHeight / height, straighten: straighten)
    }

    // MARK: - Tests

    @Test(arguments: sizes)
    func containedWithoutPerspectiveIsTheAxisAlignedRule(width: Int, height: Int) {
        var generator = SeededGenerator(state: UInt64(width * 10000 + height))

        for _ in 0 ..< 2000 {
            let crop = CropEdit(
                centerX: .random(in: -0.5 ... 0.5, using: &generator),
                centerY: .random(in: -0.5 ... 0.5, using: &generator),
                width: .random(in: 0.01 ... 1, using: &generator),
                height: .random(in: 0.01 ... 1, using: &generator),
                straighten: .random(in: -45 ... 45, using: &generator)
            )

            #expect(crop.contained(imageWidth: width, imageHeight: height) == Self.referenceContained(crop, imageWidth: width, imageHeight: height), "\(crop)")
        }
    }

    @Test(arguments: sizes)
    func largestCenteredWithoutPerspectiveIsTheAxisAlignedRule(width: Int, height: Int) {
        var generator = SeededGenerator(state: UInt64(width * 10000 + height + 1))

        for _ in 0 ..< 2000 {
            let aspect = Double.random(in: 0.2 ... 5, using: &generator)
            let straighten = Double.random(in: -45 ... 45, using: &generator)

            let actual = CropEdit.largestCentered(aspect: aspect, imageWidth: width, imageHeight: height, straighten: straighten)
            let expected = Self.referenceLargestCentered(aspect: aspect, imageWidth: width, imageHeight: height, straighten: straighten)
            #expect(actual == expected, "\(aspect) \(straighten)°")
        }
    }
}
