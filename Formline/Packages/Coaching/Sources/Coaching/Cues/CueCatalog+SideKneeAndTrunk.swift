// Side view, MVP: knee bend at landing (S4), deepest knee bend on the ground (S5), trunk lean (S6).
extension CueCatalog {
    static let kneeAtLandingBelow = CueTemplate(
        headline: "Land on a soft, slightly bent knee",
        whatToTry: "Let your knee be unlocked as your foot arrives, and think of quiet feet. Shortening your step a touch makes this easier.",
        whatToNotice: "Less thud through the leg and a quieter sound on the ground.",
        observation: "Your knee is straighter at landing than {typical}.",
        association: "Landing on a nearly straight knee is associated with a more abrupt landing in some studies and often goes with reaching in front; the evidence is mixed."
    )

    static let kneeAtLandingAbove = CueTemplate(
        headline: "Run tall over your landing leg",
        whatToTry: "Lift your hips as if a string were pulling the top of your head up, and let your leg be long, but not locked, as it comes down.",
        whatToNotice: "Feeling taller and springier, with your hips riding higher.",
        observation: "Your knee is more bent at landing than {typical}.",
        association: "A deep knee bend at landing is associated with a low, sitting posture that asks more of the thigh muscles; the evidence is limited."
    )

    static let stanceKneeAbove = CueTemplate(
        headline: "Stay tall through the middle of each step",
        whatToTry: "As your body passes over your foot, think of high hips and push the ground away quickly instead of sinking into it.",
        whatToNotice: "Less dip in each step and a springier feel off the ground.",
        observation: "Your knee bends more while your foot is on the ground than {typical}.",
        association: "Sinking deep on each step is associated with more work for the thighs and more bounce in some studies; leg strength work usually goes alongside this cue."
    )

    static let stanceKneeBelow = CueTemplate(
        headline: "Let your knee give as you land",
        whatToTry: "Allow the knee to bend and absorb the landing, like landing from a small hop, then push off. Stay relaxed instead of bracing.",
        whatToNotice: "A smoother, quieter step with less jarring.",
        observation: "Your knee bends less while your foot is on the ground than {typical}.",
        association: "A stiff landing leg is associated with a more abrupt landing in some studies; findings are mixed."
    )

    static let trunkLeanAbove = CueTemplate(
        headline: "Run tall and hinge less at the waist",
        whatToTry: "Lift your chest, look at the horizon, and let any lean come from the ankles so your whole body tilts as one line.",
        whatToNotice: "Easier breathing, and your hips feeling like they are under your shoulders.",
        observation: "Your trunk leans further forward than {typical}.",
        association: "A large forward lean is associated with more work for the hips and back in some studies; the evidence is mixed."
    )

    static let trunkLeanBelow = CueTemplate(
        headline: "Lean slightly forward from the ankles",
        whatToTry: "Stand tall, then tip your whole body forward a little from the ankles until you feel you want to step. Keep that slight tilt as you run, without bending at the waist.",
        whatToNotice: "A sense of falling gently forward into each step instead of sitting back.",
        observation: "Your trunk is more upright than {typical}.",
        association: "Running very upright or leaning back is associated with reaching in front and more braking in some studies; the evidence is mixed."
    )
}
