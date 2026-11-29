// Side view, MVP: bounce (S7), bounce per step (S7.ratio), ground contact time (S8), share of stride on the ground (S8.duty).
extension CueCatalog {
    static let bounceAbove = CueTemplate(
        headline: "Send your effort forward, not up",
        whatToTry: "Imagine a low ceiling just above your head and glide under it. Slightly quicker steps bring bounce down without forcing it.",
        whatToNotice: "The horizon staying steadier and your steps sounding lighter.",
        observation: "You rise and fall more with each step than {typical}.",
        association: "More bounce is associated with more energy spent going up and down instead of forward; this band is a coaching convention, so use it as a guide."
    )

    static let bounceBelow = CueTemplate(
        headline: "Add a little spring to each step",
        whatToTry: "Run tall and push the ground away firmly so you feel a brief float between steps. A few skips or relaxed strides before your run help you find it.",
        whatToNotice: "A light pop off the ground and a moment in the air between steps.",
        observation: "You rise and fall less with each step than {typical}.",
        association: "A very flat stride is associated with a shuffle and little push-off in coaching practice; the evidence is limited."
    )

    static let bounceRatioAbove = CueTemplate(
        headline: "Turn bounce into distance",
        whatToTry: "Keep your head level and think about pushing back along the ground so each step carries you forward. A slight lean from the ankles helps.",
        whatToNotice: "More ground covered for the same effort, with less up and down.",
        observation: "Your bounce is larger for the length of your step than {typical}.",
        association: "A lower ratio is associated with better running economy in some studies; this band is a coaching convention."
    )

    static let bounceRatioBelow = CueTemplate(
        headline: "Let your stride have some spring",
        whatToTry: "Stay tall and let yourself come off the ground a little more with each push, instead of skimming along it.",
        whatToNotice: "A relaxed, elastic rhythm instead of a shuffle.",
        observation: "Your bounce is smaller for the length of your step than {typical}.",
        association: "A very flat stride for its length is associated with long, reaching steps in coaching practice; the evidence is limited."
    )

    static let contactTimeAbove = CueTemplate(
        headline: "Get off the ground a little sooner",
        whatToTry: "Think of the ground as hot: land, then pick the foot up quickly. Keep your steps light and slightly quicker instead of pushing harder.",
        whatToNotice: "Lighter, quicker footsteps and a springier rhythm.",
        observation: "Your feet stay on the ground longer than {typical}.",
        association: "Shorter contact at the same speed is associated with better running economy in some studies; springy calves and ankles are part of it, so the drills matter as much as the cue."
    )

    static let contactTimeBelow = CueTemplate(
        headline: "Relax and let your foot settle",
        whatToTry: "Soften your ankles and let the whole foot meet the ground before you push. Stay tall and loose instead of bouncing off the ground.",
        whatToNotice: "Calmer, quieter steps at the same pace, with less tension in your calves.",
        observation: "Your feet leave the ground sooner than {typical}.",
        association: "Very short contact is associated with a stiff, bouncy stride that asks a lot of the calves; this band is a coaching convention, so change only if running feels tense."
    )

    static let dutyFactorAbove = CueTemplate(
        headline: "Spend less of each stride on the ground",
        whatToTry: "Pick your feet up quickly after landing and let yourself float a little between steps. A few small hops before a run help you feel it.",
        whatToNotice: "A clear moment in the air between steps.",
        observation: "You spend a larger share of each stride on the ground than {typical}.",
        association: "A smaller share at the same speed is associated with a springier stride; this band is a coaching convention."
    )

    static let dutyFactorBelow = CueTemplate(
        headline: "Stay grounded a moment longer",
        whatToTry: "Ease the bounce: let your foot land, roll through, and push back along the ground instead of springing straight up.",
        whatToNotice: "Less float and less effort in the calves at the same pace.",
        observation: "You spend a smaller share of each stride on the ground than {typical}.",
        association: "A small share is associated with a bouncy stride; this band is a coaching convention, so change only if running feels tense."
    )
}
