// Side view, MVP: cadence (S1), foot landing distance (S2), shin angle at landing (S3).
extension CueCatalog {
    /// The numbers for a low cadence are personal and are added by `CueEngine`; this text is the fallback
    /// used when the runner's cadence value is not available.
    static let cadenceBelow = CueTemplate(
        headline: "Take slightly quicker, shorter steps",
        whatToTry: "On easy runs, take steps about 5 to 10 % quicker than you do now, at your usual speed. Hold it for a minute at a time and let your steps get shorter instead of pushing harder.",
        whatToNotice: "Quieter footsteps and less time hanging in the air. Your breathing should stay the same; if it climbs, you have sped up instead of shortening your step.",
        observation: "Your cadence is lower than {typical}.",
        association: "A cadence 5 to 10 % higher at the same speed is associated with lower load at the knee and hip in lab studies, so your range is worked out from your own cadence and not from a number meant for everyone."
    )

    static let cadenceAbove = CueTemplate(
        headline: "Let your stride open up behind you",
        whatToTry: "Keep your rhythm relaxed, push the ground away a little longer, and let your leg travel further behind you before it swings through. Think of pushing back, not reaching forward.",
        whatToNotice: "A little more ground covered with each step at the same effort, with your foot still landing close to under your hips.",
        observation: "Your cadence is higher than {typical}.",
        association: "Very quick, short steps are associated with a shorter push from the hips in coaching practice; the evidence is limited, so make this a gentle experiment."
    )

    static let footLandingAbove = CueTemplate(
        headline: "Land closer to under your hips",
        whatToTry: "Keep your speed and shorten your reach: let your foot come down just in front of your hips with your knee slightly bent. Slightly quicker steps often do this without any thought about the foot.",
        whatToNotice: "Softer, quieter landings, and a feeling of running over your foot instead of into it.",
        observation: "Your foot lands further ahead of your hips than {typical}.",
        association: "Landing with the foot far ahead of the hips is associated with more braking and higher load at the knee in some studies; the evidence is mixed, so keep the change small and film again."
    )

    static let footLandingBelow = CueTemplate(
        headline: "Give each step a little more room",
        whatToTry: "Relax your stride and let your knee swing forward freely so the foot lands just ahead of your hips. Run tall and let speed come from pushing back, not from rushing your feet.",
        whatToNotice: "A smoother, less choppy rhythm at the same effort.",
        observation: "Your foot lands closer to your hips than {typical}.",
        association: "A very short reach is associated with a choppy stride in coaching practice; the evidence is limited, so keep the change only if running feels easier."
    )

    static let shankAbove = CueTemplate(
        headline: "Bring your shin under you at landing",
        whatToTry: "Think of your foot coming down and back towards you, like pawing the ground, so your shin is close to upright as you land. Slightly quicker steps help.",
        whatToNotice: "Your foot meeting the ground under a bent knee, with less of a braking jolt.",
        observation: "Your shin reaches further forward at landing than {typical}.",
        association: "A shin that reaches forward at landing is associated with a long reach in front and more braking in some studies; the evidence is mixed."
    )

    static let shankBelow = CueTemplate(
        headline: "Let your lower leg swing through",
        whatToTry: "Stay relaxed below the knee and let the lower leg swing forward naturally before it comes down, instead of pulling the foot back hard under you.",
        whatToNotice: "A landing that feels unhurried, with your foot arriving just in front of your hips.",
        observation: "Your shin is tilted further back at landing than {typical}.",
        association: "A shin tilted back at landing is associated with a clipped, hurried stride in coaching practice; the evidence is limited."
    )
}
