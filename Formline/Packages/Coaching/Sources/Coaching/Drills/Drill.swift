import Core

/// How demanding a drill is, and the level a runner picks for their plan.
public enum DrillLevel: String, Codable, Sendable, CaseIterable, Comparable {
    /// New to drills. Sessions are at most 12 minutes.
    case beginner
    /// Comfortable with skips and single-leg work.
    case intermediate
    /// Used to bounding and single-leg hops.
    case advanced

    private var rank: Int {
        switch self {
        case .beginner: 0
        case .intermediate: 1
        case .advanced: 2
        }
    }

    /// Beginner < intermediate < advanced.
    public static func < (lhs: DrillLevel, rhs: DrillLevel) -> Bool { lhs.rank < rhs.rank }

    /// User-facing name of the level.
    public var displayName: String {
        switch self {
        case .beginner: "Beginner"
        case .intermediate: "Intermediate"
        case .advanced: "Advanced"
        }
    }
}

/// The kind of work a drill is. Maintenance plans pick by category.
public enum DrillCategory: String, Codable, Sendable, CaseIterable {
    /// Form drills such as marches and skips.
    case technique
    /// Short stretches of ordinary running with one thing to think about.
    case cuedRunning
    /// Hops and jumps.
    case plyometric
    /// Bodyweight strength and control.
    case strength
    /// Stretches and range-of-motion work.
    case mobility

    /// User-facing name of the category.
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
    /// Display name, e.g. "A-March".
    public var title: String
    /// One sentence.
    public var summary: String
    /// The kind of work this is.
    public var category: DrillCategory
    /// How demanding the drill is.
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
    /// The Focus pairs this drill works on. A drill is offered only for these.
    public var targets: [FocusTarget]
    /// File name in `Drills/Media`. A placeholder until real media exists.
    public var media: String
    /// `v1.1` drills appear only when flag `extendedDrillLibrary` is on.
    public var release: ReleaseStage

    /// Creates a drill. `DrillLibrary` validates drills when it is built; this initializer does not.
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

    /// True when the drill works on this Focus pair.
    public func targets(_ target: FocusTarget) -> Bool { targets.contains(target) }

    /// Every string of this drill a runner can read. Used by the copy lint.
    public var userFacingStrings: [String] {
        [title, summary, dosage, cue, category.displayName, level.displayName] + steps + equipment
    }
}
