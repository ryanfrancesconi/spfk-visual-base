// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-visual-base

import Foundation

/// A projective map of the plane: a 3×3 matrix acting on homogeneous points `(x, y, 1)`.
///
/// Defined up to scale, as every homography is: two values whose matrices differ by a factor map
/// every point alike but do not compare equal.
public struct Homography: Sendable, Hashable {
    public var row0: SIMD3<Double>
    public var row1: SIMD3<Double>
    public var row2: SIMD3<Double>

    public init(_ row0: SIMD3<Double>, _ row1: SIMD3<Double>, _ row2: SIMD3<Double>) {
        self.row0 = row0
        self.row1 = row1
        self.row2 = row2
    }

    public static let identity = Homography(SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1))

    public static func translation(_ offset: SIMD2<Double>) -> Homography {
        Homography(SIMD3(1, 0, offset.x), SIMD3(0, 1, offset.y), SIMD3(0, 0, 1))
    }

    /// `point` mapped, as `(x, y)` divided by the homogeneous `w`.
    public func apply(_ point: SIMD2<Double>) -> SIMD2<Double> {
        let p = SIMD3(point.x, point.y, 1)
        let w = (row2 * p).sum()
        return SIMD2((row0 * p).sum() / w, (row1 * p).sum() / w)
    }

    /// The homogeneous `w` of `point` mapped: positive in front of the camera.
    public func weight(_ point: SIMD2<Double>) -> Double {
        (row2 * SIMD3(point.x, point.y, 1)).sum()
    }

    /// The adjugate, which is the inverse up to scale and needs no division.
    public var inverse: Homography {
        let (a, b, c) = (row0, row1, row2)

        func cross(_ u: SIMD3<Double>, _ v: SIMD3<Double>) -> SIMD3<Double> {
            SIMD3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
        }

        // The adjugate's columns are the cross products of row pairs.
        let c0 = cross(b, c)
        let c1 = cross(c, a)
        let c2 = cross(a, b)
        return Homography(SIMD3(c0.x, c1.x, c2.x), SIMD3(c0.y, c1.y, c2.y), SIMD3(c0.z, c1.z, c2.z))
    }

    /// This map performed after `other`: the matrix product `self · other`.
    public func composed(after other: Homography) -> Homography {
        let columns = (
            SIMD3(other.row0.x, other.row1.x, other.row2.x),
            SIMD3(other.row0.y, other.row1.y, other.row2.y),
            SIMD3(other.row0.z, other.row1.z, other.row2.z)
        )

        func row(_ r: SIMD3<Double>) -> SIMD3<Double> {
            SIMD3((r * columns.0).sum(), (r * columns.1).sum(), (r * columns.2).sum())
        }

        return Homography(row(row0), row(row1), row(row2))
    }
}
