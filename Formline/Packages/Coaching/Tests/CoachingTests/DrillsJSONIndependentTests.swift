import Core
import FormlineResources
import XCTest
@testable import Coaching

/// Reads `drills.json` as plain JSON, without `DrillLibrary`, `Drill` or `FocusCatalog`, so a mistake shared by
/// the decoder and the file cannot hide. The expectations here are written the way a running coach would read
/// the library: is each drill a drill, and does it move the metric the way its target says?
final class DrillsJSONIndependentTests: XCTestCase {
    private struct RawDrill {
        let fields: [String: Any]
        var id: String { fields["id"] as? String ?? "?" }
        var release: String { fields["release"] as? String ?? "?" }
        var level: String { fields["level"] as? String ?? "?" }
        var steps: [String] { fields["steps"] as? [String] ?? [] }
        var equipment: [String] { fields["equipment"] as? [String] ?? [] }
        var treadmillFriendly: Bool { fields["treadmillFriendly"] as? Bool ?? false }
        /// "S1:belowBand" style keys.
        var targets: Set<String> {
            let raw = fields["targets"] as? [[String: String]] ?? []
            return Set(raw.map { "\($0["metric"] ?? "?"):\($0["direction"] ?? "?")" })
        }
        var texts: [String] {
            ["title", "summary", "dosage", "cue"].compactMap { fields[$0] as? String } + steps + equipment
        }
    }

    private func rawDrills() throws -> [RawDrill] {
        let json = try JSONSerialization.jsonObject(with: FormlineResources.data(for: .drills))
        let root = try XCTUnwrap(json as? [String: Any])
        XCTAssertEqual(root["version"] as? Int, 1)
        return try XCTUnwrap(root["drills"] as? [[String: Any]]).map(RawDrill.init)
    }

    private func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// The 20 MVP side Focus pairs, written out by hand: S1–S8 and their second quantities, above and below.
    private let mvpSidePairs: [String] = ["S1", "S2", "S3", "S4", "S5", "S6", "S7", "S7.ratio", "S8", "S8.duty"]
        .flatMap { ["\($0):aboveBand", "\($0):belowBand"] }

    // MARK: - Shape

    /// Spec §2.3: "[MVP] … 40 drills", "[v1.1] … 60 drills".
    func testTheFileHoldsFortyMVPDrillsAndTwentyMoreForV11() throws {
        let drills = try rawDrills()
        XCTAssertEqual(drills.filter { $0.release == "mvp" }.count, 40)
        XCTAssertEqual(drills.filter { $0.release == "v1.1" }.count, 20)
        XCTAssertEqual(drills.count, 60)
    }

    func testEveryRawRecordIsCompleteAndConsistent() throws {
        let drills = try rawDrills()
        let keys: Set<String> = ["id", "title", "summary", "category", "level", "minutes", "dosage", "steps", "cue",
                                 "equipment", "treadmillFriendly", "targets", "media", "release"]
        XCTAssertEqual(Set(drills.map(\.id)).count, drills.count, "ids are unique")
        XCTAssertEqual(Set(drills.compactMap { $0.fields["title"] as? String }).count, drills.count, "titles are unique")
        for drill in drills {
            XCTAssertEqual(Set(drill.fields.keys), keys, drill.id)
            XCTAssertTrue(matches("^[a-z0-9]+(-[a-z0-9]+)*$", drill.id), drill.id)
            XCTAssertEqual(drill.fields["media"] as? String, drill.id + ".mp4", "placeholder media is named after the drill")
            XCTAssertTrue(["beginner", "intermediate", "advanced"].contains(drill.level), drill.id)
            XCTAssertTrue(["technique", "cuedRunning", "plyometric", "strength", "mobility"].contains(drill.fields["category"] as? String ?? ""), drill.id)
            let minutes = try XCTUnwrap(drill.fields["minutes"] as? Int, drill.id)
            XCTAssertTrue((2...6).contains(minutes), "\(drill.id): \(minutes) min; a drill is a few minutes, not a workout")
            XCTAssertTrue((3...6).contains(drill.steps.count), "\(drill.id): \(drill.steps.count) steps")
            for step in drill.steps {
                XCTAssertTrue(matches("^[A-Z]", step), "\(drill.id): a step starts with a capital: \(step)")
                XCTAssertTrue(step.hasSuffix(".") || step.hasSuffix("?"), "\(drill.id): a step is a sentence: \(step)")
                XCTAssertLessThanOrEqual(step.count, 130, "\(drill.id): a step is short enough to read mid-session: \(step)")
            }
            XCTAssertTrue((drill.fields["summary"] as? String ?? "").hasSuffix("."), drill.id)
            XCTAssertTrue((drill.fields["cue"] as? String ?? "").hasSuffix("."), drill.id)
            XCTAssertFalse(drill.targets.isEmpty, drill.id)
            XCTAssertFalse(drill.targets.contains { $0.contains("?") }, drill.id)
        }
    }

    /// A drill measured out in metres, or one that needs a hill or a painted line, cannot be done on a treadmill.
    func testDrillsThatNeedOpenGroundAreNotMarkedTreadmillFriendly() throws {
        for drill in try rawDrills() {
            let dosage = drill.fields["dosage"] as? String ?? ""
            let needsGround = matches(#"\d+ m\b"#, dosage) || dosage.contains("walk back") || dosage.contains("walk down")
                || drill.equipment.contains { $0.contains("hill") || $0.contains("line") }
            if needsGround {
                XCTAssertFalse(drill.treadmillFriendly, "\(drill.id) needs open ground")
            }
        }
    }

    // MARK: - Coverage, counted from the raw file

    /// "Every Focus-eligible (metric, direction) pair for the MVP side metrics must be targeted by at least
    /// 3 MVP drills, including at least one beginner drill."
    func testEveryMVPSidePairHasThreeMVPDrillsWithABeginnerOne() throws {
        let mvp = try rawDrills().filter { $0.release == "mvp" }
        XCTAssertEqual(mvpSidePairs.count, 20)
        for pair in mvpSidePairs {
            let drills = mvp.filter { $0.targets.contains(pair) }
            XCTAssertGreaterThanOrEqual(drills.count, 3, pair)
            XCTAssertTrue(drills.contains { $0.level == "beginner" }, "\(pair) needs a beginner drill")
        }
    }

    /// Every target key is a real catalog key and a real direction; S9 (foot strike), S11 and Watch metrics are
    /// never targeted, because the app recommends no foot strike and coaches nothing from a descriptive number.
    func testTargetsUseRealCatalogKeysAndNeverFootStrike() throws {
        for drill in try rawDrills() {
            for target in drill.targets {
                let parts = target.split(separator: ":").map(String.init)
                XCTAssertEqual(parts.count, 2, target)
                XCTAssertNotNil(MetricID(rawValue: parts[0]), "\(drill.id): \(target)")
                XCTAssertTrue(["aboveBand", "belowBand"].contains(parts[1]), "\(drill.id): \(target)")
                XCTAssertFalse(parts[0].hasPrefix("S9") || parts[0].hasPrefix("S11") || parts[0].hasPrefix("W"), "\(drill.id): \(target)")
            }
        }
    }

    // MARK: - Does each drill move the metric the way its target says?

    /// For these metrics the two directions call for opposite changes (quicker vs slower steps, more vs less
    /// bounce, shorter vs longer contact), so one drill cannot be right for both.
    func testNoDrillClaimsBothDirectionsOfAMetricWhoseDirectionsAreOpposites() throws {
        for drill in try rawDrills() {
            for metric in ["S1", "S2", "S3", "S7", "S7.ratio", "S8", "S8.duty", "S10", "R3"] {
                XCTAssertFalse(drill.targets.contains("\(metric):aboveBand") && drill.targets.contains("\(metric):belowBand"),
                               "\(drill.id) claims to both raise and lower \(metric)")
            }
        }
    }

    /// A coach's blacklist: what each kind of drill does, and therefore which targets it must never claim.
    /// "A drill for cadence below band should raise cadence", and so on.
    func testDrillsNeverTargetADirectionTheyPushTheWrongWay() throws {
        let wrongWay: [(drills: [String], why: String, never: [String])] = [
            (["metronome-run", "quick-feet"], "quicker, shorter steps",
             ["S1:aboveBand", "S2:belowBand", "S3:belowBand", "S7:belowBand", "S7.ratio:belowBand", "S8:belowBand",
              // A quicker beat at the same speed shortens the float more than the contact.
              "S8.duty:aboveBand"]),
            (["relaxed-strides", "bounding", "walking-lunge"], "longer strides",
             ["S1:belowBand", "S2:aboveBand", "S3:aboveBand"]),
            (["pogo-hops", "jump-rope", "single-leg-pogo", "ankling"], "short, springy contacts",
             ["S8:belowBand", "S8.duty:belowBand", "S5:belowBand", "S4:belowBand"]),
            (["jump-and-stick", "quiet-feet-run", "soft-knee-squat"], "soft, giving landings",
             ["S8:aboveBand", "S8.duty:aboveBand", "S4:aboveBand"]),
            (["low-ceiling-run"], "less bounce", ["S7:belowBand", "S7.ratio:belowBand", "S8:aboveBand", "S8.duty:aboveBand"]),
            (["high-knees", "a-skip", "bounding", "pogo-hops", "jump-rope"], "more spring off the ground",
             ["S7:aboveBand", "S7.ratio:aboveBand"]),
            (["lean-and-go", "hill-strides"], "more forward lean", ["S6:aboveBand"]),
            (["hill-strides"], "quick steps up a slope", ["S1:aboveBand"]),
            (["hip-flexor-stretch", "couch-stretch", "glute-bridge", "hip-thrust", "prone-leg-lift"], "more hip extension", ["S10:aboveBand"]),
            (["pelvic-tilts"], "less arching into hip extension", ["S10:belowBand"]),
            (["narrow-path-run"], "a narrower step", ["R3:belowBand"]),
            (["straddle-the-line-run", "clamshell", "side-lying-leg-raise"], "a wider step", ["R3:aboveBand"]),
            (["clamshell", "side-lying-leg-raise", "side-plank", "level-hips-run", "banded-side-steps"], "a steadier pelvis",
             ["R1.left:belowBand", "R1.right:belowBand"]),
            (["calf-raises", "calf-stretch"], "the calf, not the knee at landing", ["S4:aboveBand", "S4:belowBand"]),
        ]
        let drills = try rawDrills()
        for rule in wrongWay {
            for id in rule.drills {
                let drill = try XCTUnwrap(drills.first { $0.id == id }, "the rule names a drill that is not in the file: \(id)")
                for target in rule.never {
                    XCTAssertFalse(drill.targets.contains(target), "\(id) gives \(rule.why), so it cannot be a drill for \(target)")
                }
            }
        }
    }

    /// The signature drill for a pair must actually be offered for it.
    func testEachPairOffersTheDrillACoachWouldReachForFirst() throws {
        let expected: [String: [String]] = [
            "S1:belowBand": ["metronome-run"],
            "S1:aboveBand": ["relaxed-strides"],
            "S2:aboveBand": ["metronome-run", "a-march"],
            "S3:aboveBand": ["a-march", "b-skip"],
            "S4:belowBand": ["quiet-feet-run", "jump-and-stick"],
            "S5:aboveBand": ["pogo-hops", "wall-sit"],
            "S5:belowBand": ["jump-and-stick"],
            "S6:belowBand": ["lean-and-go"],
            "S6:aboveBand": ["a-march", "front-plank"],
            "S7:aboveBand": ["low-ceiling-run", "metronome-run"],
            "S7:belowBand": ["a-skip", "pogo-hops"],
            "S8:aboveBand": ["pogo-hops", "quick-feet"],
            "S8.duty:aboveBand": ["pogo-hops", "jump-rope"],
            "S8:belowBand": ["quiet-feet-run"],
            "S10:belowBand": ["hip-flexor-stretch", "glute-bridge"],
            "S12.elbow:belowBand": ["standing-arm-swings"],
            "R1.left:aboveBand": ["side-plank", "hip-hike", "clamshell"],
            "R1.right:aboveBand": ["side-plank", "hip-hike", "clamshell"],
            "R3:belowBand": ["straddle-the-line-run"],
            "R3:aboveBand": ["narrow-path-run"],
        ]
        let drills = try rawDrills()
        for (pair, ids) in expected.sorted(by: { $0.key < $1.key }) {
            for id in ids {
                XCTAssertTrue(drills.first { $0.id == id }?.targets.contains(pair) ?? false, "\(id) should be offered for \(pair)")
            }
        }
    }

    // MARK: - Copy

    /// Spec S1: "Never a universal 180." The metronome drill is set from the runner's own cadence, and no drill
    /// text contains any number that could be read as a cadence to hit.
    func testNoDrillNamesACadenceNumber() throws {
        let drills = try rawDrills()
        let metronome = try XCTUnwrap(drills.first { $0.id == "metronome-run" })
        XCTAssertTrue(metronome.steps.contains { $0.contains("above the cadence Formline measured for you") })
        for drill in drills {
            for text in drill.texts {
                XCTAssertFalse(matches(#"\b1[4-9]\d\b|\b2[0-2]\d\b"#, text), "\(drill.id): a cadence-sized number in “\(text)”")
                XCTAssertFalse(matches(#"(?i)\bspm\b|steps per minute"#, text), "\(drill.id): \(text)")
            }
        }
    }

    /// Contract A.11, checked with Core's `CopySafety` alone on every string value in the file (ids and media
    /// names included), and with a second list of words a drill has no business using.
    func testEveryRawStringPassesCopySafetyAndMakesNoClaims() throws {
        func strings(_ json: Any) -> [String] {
            switch json {
            case let text as String: [text]
            case let array as [Any]: array.flatMap(strings)
            case let object as [String: Any]: object.values.flatMap(strings)
            default: []
            }
        }
        let all = strings(try JSONSerialization.jsonObject(with: FormlineResources.data(for: .drills)))
        XCTAssertGreaterThan(all.count, 1_300)
        for text in all {
            XCTAssertEqual(CopySafety.violations(in: text), [], text)
            XCTAssertFalse(matches(#"(?i)\b(injur\w*|pain(ful|s)?|risk\w*|protect\w*|safe(r|ly|ty)?|fix(es|ed)?|correct|proper(ly)?|should|because|leads? to)\b"#, text), text)
        }
    }

    /// Hard drills say so by their level: hops on one leg, bounds and sweeping skips are never beginner drills.
    func testDemandingDrillsAreNotOfferedAsBeginnerDrills() throws {
        let drills = try rawDrills()
        for id in ["bounding", "single-leg-pogo", "b-skip", "straight-leg-bounds"] {
            XCTAssertEqual(drills.first { $0.id == id }?.level, "advanced", id)
        }
        for id in ["a-skip", "hill-strides", "skater-hops", "slow-calf-lowers", "side-plank", "couch-stretch"] {
            XCTAssertNotEqual(drills.first { $0.id == id }?.level, "beginner", id)
        }
    }
}
