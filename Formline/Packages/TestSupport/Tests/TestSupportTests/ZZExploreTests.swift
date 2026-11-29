import Core
import XCTest
import TestSupport

/// TEMPORARY exploration (reviewer). Removed before the review is finished.
final class ZZExploreTests: XCTestCase {
    func testPrintStrideTable() throws {
        for (name, base) in [("typical", SyntheticRunnerConfig.typical), ("forefoot", .forefoot), ("fast", .fast), ("overstrider", .overstrider)] {
            var config = base
            config.fps = 1000
            config.durationSeconds = 2
            let run = try SyntheticRunner(config: config).generate()
            let ppm = config.resolvedPixelsPerMeter
            let ground = config.imageSize.height / 2 + config.runnerHeightMeters / 2 * ppm
            let near = run.truth.passes[0].nearSide ?? .right
            let contacts = run.truth.events.filter { $0.kind == .initialContact && $0.side == near }
            let toeOffs = run.truth.events.filter { $0.kind == .toeOff && $0.side == near }
            guard contacts.count >= 2 else { continue }
            let t0 = contacts[0].time
            let t1 = contacts[1].time
            let to = toeOffs.first { $0.time > t0 }?.time ?? 0
            print("\n=== \(name): near \(near) IC \(t0) TO \(to) nextIC \(t1); truth \(run.truth.values.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key.rawValue)=\(String(format: "%.3f", $0.value))" }.joined(separator: " "))")
            print("   t(ms)   hipY   kneeX  kneeY  ankX   ankY   heelX  heelY  toeX   toeY  kneeFlex  (cm, x relative to hip, + forward; y above ground)")
            let frames = run.cleanTrack.frames
            var index = Int((t0 * 1000).rounded()) - 20
            while Double(index) / 1000 <= t1 + 0.02 {
                let f = frames[index]
                func rel(_ j: JointName) -> (Double, Double) {
                    let p = f.position(j)!
                    let hip = f.position(.hip(near))!
                    return ((p.x - hip.x) / ppm * 100, (ground - p.y) / ppm * 100)
                }
                let hip = rel(.hip(near)), knee = rel(.knee(near)), ank = rel(.ankle(near)), heel = rel(.heel(near)), toe = rel(.bigToe(near))
                let flex = 180 - (Angles.angleAtVertex(f.position(.hip(near))!, vertex: f.position(.knee(near))!, f.position(.ankle(near))!) ?? 0)
                let mark = abs(f.timestamp - t0) < 0.0005 ? " <IC" : (abs(f.timestamp - to) < 0.0005 ? " <TO" : (abs(f.timestamp - t1) < 0.0005 ? " <IC" : ""))
                print(String(format: "%7.0f %6.1f %6.1f %6.1f %6.1f %6.1f %6.1f %6.2f %6.1f %6.2f %7.1f%@",
                             (f.timestamp - t0) * 1000, hip.1, knee.0, knee.1, ank.0, ank.1, heel.0, heel.1, toe.0, toe.1, flex, mark))
                index += 20
            }
        }
    }
}

extension ZZExploreTests {
    func testCompareIndependentMeasurement() throws {
        var outdoor = SyntheticRunnerConfig.outdoorOutAndBack
        outdoor.durationSeconds = 8
        var leftNear = SyntheticRunnerConfig.typical
        leftNear.treadmillNearSide = .left
        var rolled = SyntheticRunnerConfig.typical
        rolled.cameraRollDegrees = 6
        var midfoot = SyntheticRunnerConfig.typical
        midfoot.footStrikeAngleDegrees = 4
        var flat = SyntheticRunnerConfig.typical
        flat.footStrikeAngleDegrees = 0
        var outdoorForefoot = SyntheticRunnerConfig.forefoot
        outdoorForefoot.environment = .outdoor
        outdoorForefoot.durationSeconds = 8
        outdoorForefoot.firstPassDirection = .rightToLeft
        var asym = SyntheticRunnerConfig.typical
        asym.contactTimeAsymmetryMs = 20
        asym.footLandingAsymmetryFraction = 0.04
        let cases: [(String, SyntheticRunnerConfig)] = [
            ("typical", .typical), ("leftNear", leftNear), ("rolled", rolled), ("midfoot4", midfoot), ("flat0", flat), ("forefoot", .forefoot),
            ("overstrider", .overstrider), ("stiff", .stiffLanding), ("bouncy", .bouncy), ("back", .backwardLean), ("slow", .slow), ("fast", .fast),
            ("outdoor", outdoor), ("outdoorForefootRL", outdoorForefoot), ("asym", asym),
        ]
        for (name, base) in cases {
            var config = base
            config.fps = 1000
            if config.environment == .treadmill { config.durationSeconds = 4 }
            let run = try SyntheticRunner(config: config).generate()
            let m = IndependentGaitMeasurement(run: run)
            print("\n=== \(name): passes \(m.passes.map { "\($0.frames) \($0.direction) near \($0.nearSide)" }) truthPasses \(run.truth.passes.map { "\($0.firstFrameIndex)...\($0.lastFrameIndex) \($0.direction) \($0.nearSide!)" })")
            // events
            var maxICError = 0.0, maxTOError = 0.0, matched = 0
            let truthIC = run.truth.events.filter { $0.kind == .initialContact }
            let truthTO = run.truth.events.filter { $0.kind == .toeOff }
            for c in m.contacts {
                if let t = c.initialContact, let e = truthIC.filter({ $0.side == c.side }).min(by: { abs($0.time - t) < abs($1.time - t) }) {
                    maxICError = max(maxICError, abs(e.time - t)); matched += 1
                }
                if let t = c.toeOff, let e = truthTO.filter({ $0.side == c.side }).min(by: { abs($0.time - t) < abs($1.time - t) }) {
                    maxTOError = max(maxTOError, abs(e.time - t))
                }
            }
            print("   contacts found \(m.contacts.count) (IC known \(m.contacts.filter { $0.initialContact != nil }.count), TO known \(m.contacts.filter { $0.toeOff != nil }.count)); truth IC \(truthIC.count) TO \(truthTO.count); max |ΔIC| \(maxICError * 1000) ms, max |ΔTO| \(maxTOError * 1000) ms")
            // metrics
            let legCm = run.profile.legLengthCm!
            var s2: [Double] = [], s3: [Double] = [], s4: [Double] = [], s5: [Double] = [], s6: [Double] = [], s9: [Double] = [], s8: [Double] = [], duty: [Double] = []
            for c in m.contacts {
                let pass = m.passes[c.passIndex]
                if let ic = c.initialContact, let to = c.toeOff {
                    s8.append((to - ic) * 1000)
                    if let next = m.contacts.first(where: { $0.side == c.side && $0.passIndex == c.passIndex && ($0.initialContact ?? -1) > ic })?.initialContact {
                        duty.append(100 * (to - ic) / (next - ic))
                    }
                }
                guard c.side == pass.nearSide, let ic = c.initialContact else { continue }
                if let v = m.footLandingMeters(c) { s2.append(100 * v * 100 / legCm) }
                if let v = m.shankAngleDegrees(c) { s3.append(v) }
                if let v = m.kneeFlexionDegrees(side: c.side, at: ic, pass: pass) { s4.append(v) }
                if let v = m.peakStanceKneeFlexionDegrees(c) { s5.append(v) }
                if let v = m.meanStanceTrunkLeanDegrees(c) { s6.append(v) }
                if let v = m.footAngleDegrees(side: c.side, at: ic, pass: pass) { s9.append(v - (run.capture.calibration?.standingFootAngle(c.side) ?? 0)) }
            }
            var vo: [Double] = []
            var intervals = 0, seconds = 0.0
            for p in m.passes.indices {
                let ics = m.contacts.filter { $0.passIndex == p }.compactMap(\.initialContact).sorted()
                for (a, b) in zip(ics, ics.dropFirst()) { if let v = m.verticalOscillationCm(from: a, to: b, pass: m.passes[p]) { vo.append(v) } }
                if ics.count >= 2 { intervals += ics.count - 1; seconds += ics.last! - ics.first! }
            }
            let cadence = Double(intervals) / seconds * 60
            let speed = run.capture.treadmillBeltSpeedMetersPerSecond ?? m.overgroundSpeed() ?? 0
            let step = 100 * speed / (cadence / 60)
            let med = IndependentGaitMeasurement.median
            let mine: [(MetricID, Double?)] = [(.cadence, cadence), (.footLandingDistance, med(s2)), (.shankAngleAtIC, med(s3)), (.kneeFlexionAtIC, med(s4)),
                                               (.peakStanceKneeFlexion, med(s5)), (.trunkLean, med(s6)), (.verticalOscillation, med(vo)),
                                               (.verticalRatio, med(vo).map { 100 * $0 / step }), (.groundContactTime, med(s8)), (.dutyFactor, med(duty)),
                                               (.footStrikeAngle, med(s9)), (.speed, speed), (.stepLength, step)]
            for (id, value) in mine {
                let truth = run.truth.values[id]
                print(String(format: "   %-9@ mine %10.4f  truth %10.4f  diff %+.5f", id.rawValue as NSString, value ?? .nan, truth ?? .nan, (value ?? .nan) - (truth ?? .nan)))
            }
            print("   pattern \(run.truth.footStrikePattern)  n(s2)=\(s2.count) n(s5)=\(s5.count) n(vo)=\(vo.count) n(s8)=\(s8.count) n(duty)=\(duty.count)")
        }
    }
}

extension ZZExploreTests {
    func testDetailContacts() throws {
        var outdoorForefoot = SyntheticRunnerConfig.forefoot
        outdoorForefoot.environment = .outdoor
        outdoorForefoot.durationSeconds = 8
        outdoorForefoot.firstPassDirection = .rightToLeft
        var asym = SyntheticRunnerConfig.typical
        asym.contactTimeAsymmetryMs = 20
        asym.footLandingAsymmetryFraction = 0.04
        var asym2 = SyntheticRunnerConfig.typical
        asym2.contactTimeAsymmetryMs = 20
        var asym3 = SyntheticRunnerConfig.typical
        asym3.footLandingAsymmetryFraction = 0.04
        for (name, base) in [("outdoorForefootRL", outdoorForefoot), ("asym", asym), ("asymCT", asym2), ("asymLanding", asym3)] {
            var config = base
            config.fps = 1000
            if config.environment == .treadmill { config.durationSeconds = 2 }
            let run = try SyntheticRunner(config: config).generate()
            let m = IndependentGaitMeasurement(run: run)
            print("\n=== \(name)")
            for e in run.truth.events { print("   truth \(e.kind) \(e.side) t=\(String(format: "%.5f", e.time)) frame \(e.frameIndex)") }
            for c in m.contacts {
                print("   mine \(c.side) pass \(c.passIndex) IC \(c.initialContact.map { String(format: "%.5f", $0) } ?? "nil") TO \(c.toeOff.map { String(format: "%.5f", $0) } ?? "nil") planted \(m.frames[c.firstPlantedFrame].timestamp)...\(m.frames[c.lastPlantedFrame].timestamp)")
            }
        }
    }
}
