import Foundation

/// Angle helpers for 2D keypoints. All public angles are in DEGREES.
///
/// Image space has +y pointing DOWN (see `Vector2`), which mirrors the usual maths picture. Every sign convention
/// below is therefore stated in terms of the vectors themselves (`cross`, `forward`, `gravityDown`), never in
/// terms of "clockwise".
public enum Angles {
    /// Radians → degrees.
    public static func degrees(fromRadians radians: Double) -> Double { radians * 180 / Double.pi }
    /// Degrees → radians.
    public static func radians(fromDegrees degrees: Double) -> Double { degrees * Double.pi / 180 }

    /// Wraps any angle into `(−180, 180]`.
    public static func wrappedDegrees(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return degrees }
        let wrapped = degrees - 360 * (degrees / 360).rounded(.down)     // 0 ..< 360
        return wrapped > 180 ? wrapped - 360 : wrapped
    }

    /// The included angle ∠(a, vertex, c) between the rays `vertex→a` and `vertex→c`, in `0…180`.
    /// 180 = the three points are in line with the vertex in the middle (a straight limb).
    ///
    /// Knee example (S4): `kneeFlexion = 180 − angleAtVertex(hip, vertex: knee, ankle)`; see `flexion(_:vertex:_:)`.
    /// `nil` when either ray has zero length or a coordinate is non-finite.
    public static func angleAtVertex(_ a: Vector2, vertex: Vector2, _ c: Vector2) -> Double? {
        guard let angle = signedAngle(from: a - vertex, to: c - vertex) else { return nil }
        return abs(angle)
    }

    /// Joint flexion in the app's canonical convention: `180 − angleAtVertex`, so 0 = straight (spec §4.1).
    public static func flexion(_ proximal: Vector2, vertex: Vector2, _ distal: Vector2) -> Double? {
        angleAtVertex(proximal, vertex: vertex, distal).map { 180 - $0 }
    }

    /// Signed angle that rotates `from` onto `to`, in `(−180, 180]`: `atan2(from × to, from · to)`.
    ///
    /// The sign is the sign of `from.cross(to)`. With +y down (image space) a positive angle is a turn from +x
    /// towards +y, i.e. clockwise as seen on screen; in a y-up maths frame the same number is counter-clockwise.
    /// Example: `from = (1, 0)`, `to = (0, 1)` → `+90`.
    /// `nil` when either vector has zero length or a coordinate is non-finite.
    public static func signedAngle(from: Vector2, to: Vector2) -> Double? {
        guard isUsable(from), isUsable(to) else { return nil }
        let angle = degrees(fromRadians: atan2(from.cross(to), from.dot(to)))
        return angle == -180 ? 180 : angle      // atan2(−0, −1) is −π; keep the documented half-open range
    }

    /// Unit vector along the direction of travel: perpendicular to gravity, pointing the way the runner moves.
    ///
    /// "Horizontal" always means perpendicular to `gravityDown`, never the raw image x-axis, so a tilted phone
    /// does not tilt the measurement. For a level phone (`gravityDown = (0, 1)`) this is `(+1, 0)` for
    /// `.leftToRight` and `(−1, 0)` for `.rightToLeft`.
    /// `nil` when gravity is zero/non-finite or lies along the image x-axis (no usable left/right).
    public static func forwardAxis(gravityDown: Vector2, direction: TravelDirection) -> Vector2? {
        guard isUsable(gravityDown) else { return nil }
        let down = gravityDown.normalized
        var horizontal = Vector2(x: down.y, y: -down.x)         // down rotated a quarter turn
        guard abs(horizontal.x) > 1e-9 else { return nil }
        if horizontal.x < 0 { horizontal = horizontal * -1 }    // now pointing towards +x
        return horizontal * direction.sign
    }

    /// Signed tilt of a body segment away from the vertical (gravity) line, in `−90…+90` degrees.
    ///
    /// **Definition.** Split `segment` (a vector from the segment's near end to its far end) into a vertical part
    /// `v = segment · ĝ` along gravity and a horizontal part `h = segment · f̂` along the direction of travel, where
    /// `f̂` is `forward` with any component along gravity removed. The result is `atan2(h, |v|)`.
    ///
    /// **Sign convention (S3, S6 and S10 depend on it).** POSITIVE when the segment's far end (the head of the
    /// vector, i.e. the SECOND joint named) is displaced towards `forward` relative to its near end; negative when
    /// it is displaced backwards; 0 when the segment is exactly vertical. Because `|v|` is used, it does not matter
    /// whether the segment points down (shank, thigh) or up (trunk) — only which end is the far end. Swapping the
    /// two ends flips the sign.
    ///
    /// Worked example with a level phone, `gravityDown = (0, 1)`, runner moving left→right, `forward = (1, 0)`
    /// (image pixels, +y down):
    /// - **S3 shank at initial contact**, knee `(100, 200)`, ankle `(110, 300)`: `segment = ankle − knee = (10, 100)`
    ///   → `atan2(10, 100) = +5.71°`. Positive = ankle AHEAD of the knee ("reaching").
    /// - **S6 trunk lean**, hipMid `(100, 200)`, shoulderMid `(108, 120)`: `segment = shoulderMid − hipMid = (8, −80)`
    ///   → `atan2(8, 80) = +5.71°`. Positive = leaning FORWARD.
    /// - **S10 thigh at toe-off**, hip `(100, 200)`, knee `(80, 290)`: `segment = knee − hip = (−20, 90)`
    ///   → `−12.53°`. The knee is BEHIND the hip, so hip extension is the negated value, `+12.53°`.
    /// - The same pixels with the runner moving right→left, `forward = (−1, 0)`, give the opposite signs.
    ///
    /// The range is limited to ±90° because the reference is the gravity LINE, not a direction: a segment tilted
    /// past horizontal is reported by its acute angle. That is the right reading for a shank at contact, a trunk and
    /// a thigh at toe-off; do not use it for a shank in mid-swing.
    ///
    /// - Returns: `nil` when `segment`, `gravityDown` or `forward` has zero length or a non-finite coordinate, or
    ///   when `forward` is parallel to gravity (no horizontal direction).
    public static func angleFromVertical(segment: Vector2, gravityDown: Vector2, forward: Vector2) -> Double? {
        guard isUsable(segment), isUsable(gravityDown), isUsable(forward) else { return nil }
        let down = gravityDown.normalized
        let forwardHorizontal = forward - down * forward.dot(down)
        guard forwardHorizontal.length > 1e-9 * forward.length else { return nil }
        let horizontal = segment.dot(forwardHorizontal.normalized)
        let vertical = segment.dot(down)
        return degrees(fromRadians: atan2(horizontal, abs(vertical)))
    }

    private static func isUsable(_ vector: Vector2) -> Bool {
        vector.x.isFinite && vector.y.isFinite && vector.length > 0
    }
}
