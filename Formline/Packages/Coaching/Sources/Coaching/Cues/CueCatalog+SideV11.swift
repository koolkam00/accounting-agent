// Side view, v1.1 (reachable only when the metric's flag is on): hip extension (S10), arm swing range (S12),
// left/right differences (S13).
extension CueCatalog {
    static let hipExtensionBelow = CueTemplate(
        headline: "Push back and finish each stride",
        whatToTry: "Run tall and think of pushing the ground behind you, letting your thigh travel back past your hip before the leg swings through. Keep your lower back from arching to get there.",
        whatToNotice: "Your glutes working, and your leg trailing behind you for a moment longer.",
        observation: "Your thigh travels less far behind you at push-off than {typical}.",
        association: "Limited hip extension is associated with tight hip flexors and a shorter push in coaching practice; the evidence is limited."
    )

    static let hipExtensionAbove = CueTemplate(
        headline: "Keep your ribs over your hips",
        whatToTry: "Stay tall with your lower ribs stacked over your pelvis so the push comes from the hip, not from arching your back. Let the leg swing through as soon as you have pushed.",
        whatToNotice: "A snappier leg recovery and a quieter lower back.",
        observation: "Your thigh travels further behind you at push-off than {typical}.",
        association: "A very long push is associated with an arched lower back and a late leg recovery in coaching practice; the evidence is limited."
    )

    static let armSwingBelow = CueTemplate(
        headline: "Let your arms swing from the shoulders",
        whatToTry: "Relax your shoulders and hands, keep your elbows bent, and drive each elbow back so the hand brushes past your hip. Let the arm open and close a little as it swings.",
        whatToNotice: "Your arms keeping time with your legs, and your shoulders staying low and loose.",
        observation: "Your arms swing through a smaller range than {typical}.",
        association: "A small arm swing is associated with a tense upper body in coaching practice; the evidence is limited."
    )

    private static let symmetryAssociation =
        "Some difference between sides is normal; a larger one is associated with one leg doing more of the work in coaching practice, and the evidence is limited."

    static let symmetryFootLanding = CueTemplate(
        headline: "Even out where your feet land",
        whatToTry: "On easy runs, tune in to one leg for ten steps, then the other, and aim for both feet to land the same distance in front of you. Single-leg strength work on both sides helps.",
        whatToNotice: "Both sides sounding and feeling the same.",
        observation: "The left/right difference in where your feet land is larger than {typical}.",
        association: symmetryAssociation
    )

    static let symmetryKneeAtLanding = CueTemplate(
        headline: "Match your landings left and right",
        whatToTry: "On easy runs, tune in to one leg for ten steps, then the other, and aim for the same soft knee on both sides as each foot arrives.",
        whatToNotice: "Landings that feel equally soft on both sides.",
        observation: "The left/right difference in how bent your knees are at landing is larger than {typical}.",
        association: symmetryAssociation
    )

    static let symmetryContactTime = CueTemplate(
        headline: "Match your rhythm left and right",
        whatToTry: "Listen to your footsteps on an easy run and aim for an even beat, with neither foot lingering on the ground. Single-leg calf and hop work on both sides helps.",
        whatToNotice: "An even, metronome-like sound from both feet.",
        observation: "The left/right difference in ground contact time is larger than {typical}.",
        association: symmetryAssociation
    )
}
