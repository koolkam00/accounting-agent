import Core

/// How demanding a drill is, and the level a runner picks for their plan.
public enum DrillLevel: String, Codable, Sendable, CaseIterable, Comparable {
    case beginner
    case intermediate
    case advanced

    private var rank: Int {
        switch self {
        case .beginner: 0
        case .intermediate: 1
        case .advanced: 2
        }
    }

    public static func < (lhs: DrillLevel, rhs: DrillLevel) -> Bool { lhs.rank < rhs.rank }

    public var displayName: String {
        switch self {
        case .beginner: "Beginner"
        case .intermediate: "Intermediate"
        case .advanced: "Advanced"
        }
    }
}

public enum DrillCategory: String, Codable, Sendable, CaseIterable {
    /// Form drills such as marches and skips.
    case technique
    /// Short stretches of ordinary running with one thing to think about.
    case cuedRunning
    /// Hops and jumps.
    case plyometric
    case strength
    case mobility

    public var displayName: String {
        switch self {
        case .technique: "Technique"
        case .cuedRunning: "Running with a cue"
        case .plyometric: "Hops and jumps"
        case .strength: "Strength"
        case .mobility: "Mobility"
        }
    }
}

/// One entry of the drill library (`Resources/Drills/drills.json`).
public struct Drill: Codable, Sendable, Equatable, Identifiable {
    /// Stable kebab-case identifier, unique in the library.
    public var id: String
    public var title: String
    /// One sentence.
    public var summary: String
    public var category: DrillCategory
    public var level: DrillLevel
    /// Time to complete the whole dosage, including rests.
    public var minutes: Int
    /// For example "3 × 20 m".
    public var dosage: String
    /// Three to six short imperative lines.
    public var steps: [String]
    /// What to think about while doing it.
    public var cue: String
    /// Empty when nothing is needed.
    public var equipment: [String]
    /// True when the drill works on a treadmill or on the spot next to one; false when it needs open ground or a hill.
    public var treadmillFriendly: Bool
    public var targets: [FocusTarget]
    /// File name in `Drills/Media`. A placeholder until real media exists.
    public var media: String
    /// `v1.1` drills appear only when flag `extendedDrillLibrary` is on.
    public var release: ReleaseStage

    public init(id: String, title: String, summary: String, category: DrillCategory, level: DrillLevel, minutes: Int,
                dosage: String, steps: [String], cue: String, equipment: [String] = [], treadmillFriendly: Bool,
                targets: [FocusTarget], media: String, release: ReleaseStage = .mvp) {
        self.id = id
        self.title = title
        self.summary = summary
        self.category = category
        self.level = level
        self.minutes = minutes
        self.dosage = dosage
        self.steps = steps
        self.cue = cue
        self.equipment = equipment
        self.treadmillFriendly = treadmillFriendly
        self.targets = targets
        self.media = media
        self.release = release
    }

    public func targets(_ target: FocusTarget) -> Bool { targets.contains(target) }

    /// Every string of this drill a runner can read. Used by the copy lint.
    public var userFacingStrings: [String] {
        [title, summary, dosage, cue, category.displayName, level.displayName] + steps + equipment
    }
}
