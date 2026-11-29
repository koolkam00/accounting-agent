import Foundation

/// What the runner told us about themselves. Stored on device only.
public struct RunnerProfile: Codable, Sendable, Equatable {
    public var heightCm: Double?
    /// User override. When nil, leg length is `0.53 × height` (ASSUMPTIONS.md).
    public var legLengthCmOverride: Double?
    public var displayName: String?

    public init(heightCm: Double? = nil, legLengthCmOverride: Double? = nil, displayName: String? = nil) {
        self.heightCm = heightCm
        self.legLengthCmOverride = legLengthCmOverride
        self.displayName = displayName
    }

    public static let legLengthToHeightRatio = 0.53

    public var legLengthCm: Double? {
        if let legLengthCmOverride, legLengthCmOverride > 0 { return legLengthCmOverride }
        guard let heightCm, heightCm > 0 else { return nil }
        return heightCm * Self.legLengthToHeightRatio
    }

    public var heightMeters: Double? { heightCm.map { $0 / 100 } }
    public var legLengthMeters: Double? { legLengthCm.map { $0 / 100 } }
}

public struct DisplayPreferences: Codable, Sendable, Equatable {
    public var units: UnitSystem
    public var angleConvention: AngleConvention
    /// Simple results by default; Detailed shows every metric with bands and intervals.
    public var prefersDetailedResults: Bool

    public init(units: UnitSystem = .metric, angleConvention: AngleConvention = .flexion, prefersDetailedResults: Bool = false) {
        self.units = units
        self.angleConvention = angleConvention
        self.prefersDetailedResults = prefersDetailedResults
    }
}

public enum ShoeRole: String, Codable, Sendable, CaseIterable {
    case trainer
    case racer
    case trail
    case other
}

public struct Shoe: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: UUID
    public var brand: String
    public var model: String
    public var nickname: String?
    public var role: ShoeRole
    public var addedAt: Date
    public var retiredAt: Date?
    /// Distance already on the shoe when it was added.
    public var startingKilometers: Double

    public init(id: UUID = UUID(), brand: String, model: String, nickname: String? = nil, role: ShoeRole = .trainer,
                addedAt: Date, retiredAt: Date? = nil, startingKilometers: Double = 0) {
        self.id = id
        self.brand = brand
        self.model = model
        self.nickname = nickname
        self.role = role
        self.addedAt = addedAt
        self.retiredAt = retiredAt
        self.startingKilometers = startingKilometers
    }

    public var displayName: String {
        if let nickname, !nickname.isEmpty { return nickname }
        return "\(brand) \(model)"
    }
}

/// Whether the runner was fresh or tired when the clip was filmed (Fresh-vs-Tired comparisons).
public enum FatigueState: String, Codable, Sendable, CaseIterable {
    case fresh
    case tired
    case unspecified
}

/// [v1.1, flag `painJournal`] Device-only. Never synced, never exported to iCloud.
public struct PainEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var date: Date
    public var region: String
    public var side: BodySide?
    /// 0–10 self-rating.
    public var intensity: Int
    public var note: String?

    public init(id: UUID = UUID(), date: Date, region: String, side: BodySide? = nil, intensity: Int, note: String? = nil) {
        self.id = id
        self.date = date
        self.region = region
        self.side = side
        self.intensity = min(10, max(0, intensity))
        self.note = note
    }
}
