import Core
import Foundation

/// The validated drill library. Build it with `decode(_:)` from `drills.json`.
public struct DrillLibrary: Sendable, Equatable {
    /// `version` field of the file.
    public let version: Int
    /// Every drill in file order, whatever its release. Use `drills(flags:)` for what a runner may see.
    public let allDrills: [Drill]
    private let indexByID: [String: Int]

    /// Validates the drills: unique kebab-case ids, 3–6 steps, 1–20 minutes, at least one target, and every
    /// target a Focus-eligible pair.
    public init(version: Int, drills: [Drill]) throws {
        try DrillValidator.validate(drills)
        self.version = version
        self.allDrills = drills
        self.indexByID = Dictionary(uniqueKeysWithValues: drills.enumerated().map { ($0.element.id, $0.offset) })
    }

    /// Decodes and validates `drills.json`. Throws `DrillLibraryError`.
    public static func decode(_ data: Data) throws -> DrillLibrary {
        let file: DrillFile
        do {
            file = try JSONDecoder().decode(DrillFile.self, from: data)
        } catch {
            throw DrillLibraryError.malformed(String(describing: error))
        }
        return try DrillLibrary(version: file.version, drills: file.drills.map { try $0.drill() })
    }

    /// True when a runner may see the drill: MVP drills always, v1.1 drills only with `extendedDrillLibrary`.
    public func isAvailable(_ drill: Drill, flags: FeatureFlags) -> Bool {
        switch drill.release {
        case .mvp: true
        case .v1_1: flags.isEnabled(.extendedDrillLibrary)
        case .v2: false
        }
    }

    /// The drills a runner may see, in file order.
    public func drills(flags: FeatureFlags) -> [Drill] {
        allDrills.filter { isAvailable($0, flags: flags) }
    }

    /// Available drills that target this pair: easiest level first, file order within a level.
    public func drills(for target: FocusTarget, flags: FeatureFlags) -> [Drill] {
        let matching = drills(flags: flags).enumerated().filter { $0.element.targets(target) }
        return matching
            .sorted { ($0.element.level, $0.offset) < ($1.element.level, $1.offset) }
            .map(\.element)
    }

    /// Available drills for a Focus item: easiest level first, file order within a level.
    public func drills(for item: FocusItem, flags: FeatureFlags) -> [Drill] {
        drills(for: FocusTarget(item), flags: flags)
    }

    /// Looks a drill up by id, whatever its release.
    public func drill(id: String) -> Drill? {
        indexByID[id].map { allDrills[$0] }
    }
}
