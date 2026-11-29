// Rear view, v1.1 (reachable only with flag `rearView`): hip drop (R1), knee line (R2), step width (R3).
// `{side}` is the foot on the ground.
extension CueCatalog {
    static let pelvicDropAbove = CueTemplate(
        headline: "Keep your hips level over your {side} leg",
        whatToTry: "When your {side} foot is on the ground, think of your waistband staying level, like carrying a full glass on each hip. Run tall and hold the cue for short stretches.",
        whatToNotice: "Your {side} hip feeling firm under you, and less side-to-side sway.",
        observation: "Your pelvis drops more on the opposite side when your {side} foot is down than {typical}.",
        association: "A larger drop is associated with the knee and trunk also moving more from side to side in some studies; these are links seen across runners, not a statement about which comes first."
    )

    static let pelvicDropBelow = CueTemplate(
        headline: "Let your hips move a little",
        whatToTry: "Relax your waist and lower back and let your pelvis tilt slightly with each step instead of holding it rigid.",
        whatToNotice: "A looser, more fluid stride without extra side-to-side sway.",
        observation: "Your pelvis moves less when your {side} foot is down than {typical}.",
        association: "A very still pelvis is associated with a stiff trunk in coaching practice; the evidence is limited."
    )

    /// Used for both directions: the cue is the same whichever way the knee sits off the line.
    static let kneeLine = CueTemplate(
        headline: "Keep your {side} knee tracking over your foot",
        whatToTry: "As your {side} foot lands, think of the kneecap pointing straight ahead, in line with the middle of the foot. Keep your hips level and avoid forcing the knee outwards.",
        whatToNotice: "Your hip, knee and foot feeling stacked in one line as you pass over the foot.",
        observation: "Your {side} knee sits further from the line between hip and ankle than {typical}.",
        association: "A knee that drifts away from that line is associated with higher load at the knee in some studies; the evidence is mixed, and hip strength work usually goes alongside this cue."
    )

    static let stepWidthBelow = CueTemplate(
        headline: "Run on either side of a line",
        whatToTry: "Imagine a line on the ground between your feet and land each foot just to its own side of it. On a track, straddle a lane line for short stretches.",
        whatToNotice: "Your feet no longer landing in front of each other, and your hips feeling steadier.",
        observation: "Your feet land closer to your midline than {typical}.",
        association: "A very narrow step is associated with more hip drop and more load on the outside of the leg in some studies; the evidence is mixed."
    )

    static let stepWidthAbove = CueTemplate(
        headline: "Bring your feet in under your hips",
        whatToTry: "Let your feet land under your hip joints instead of out to the sides, like running along a narrow path. Keep your hips level and relaxed.",
        whatToNotice: "Less side-to-side rocking and a straighter line of travel.",
        observation: "Your feet land wider apart than {typical}.",
        association: "A wide step is associated with more side-to-side movement in coaching practice; the evidence is limited."
    )
}
