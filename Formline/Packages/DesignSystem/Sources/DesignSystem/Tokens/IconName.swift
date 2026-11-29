import Foundation

/// SF Symbol names used by Formline, as constants, so a typo cannot silently render an empty image.
///
/// Every name was checked against Apple's SF Symbols availability list and exists in SF Symbols 5 or
/// earlier, i.e. on iOS 17 / watchOS 10 / macOS 14 and later (the app's minimum is iOS 18 / watchOS 11).
public enum IconName {
    // MARK: Band status
    public static let bandTypical = "checkmark.circle.fill"
    public static let bandWatch = "eye.fill"
    public static let bandOutside = "flag.fill"
    public static let bandNotMeasured = "minus.circle"

    // MARK: Confidence tier (how full the circle is)
    public static let confidenceHigh = "circle.fill"
    public static let confidenceMedium = "circle.bottomhalf.filled"
    public static let confidenceLow = "circle.dotted"
    public static let confidenceNotReported = "circle.slash"

    // MARK: Comparison verdict
    public static let verdictRealChange = "arrow.up.arrow.down"
    public static let verdictWithinNoise = "plusminus"
    public static let verdictNotComparable = "nosign"

    // MARK: Evidence grade (the letter is in the symbol)
    public static let evidenceA = "a.circle.fill"
    public static let evidenceB = "b.circle.fill"
    public static let evidenceC = "c.circle.fill"

    // MARK: Banners
    public static let info = "info.circle.fill"
    public static let caution = "exclamationmark.triangle.fill"

    // MARK: Analysis stages
    public static let stageDone = "checkmark.circle.fill"
    public static let stageCurrent = "arrow.right.circle.fill"
    public static let stageUpcoming = "circle"

    // MARK: Product
    public static let focus = "scope"
    public static let runner = "figure.run"
    public static let camera = "video.fill"
    public static let watch = "applewatch"
    public static let shoe = "shoe.fill"
    public static let drill = "figure.walk"
    public static let history = "clock"
    public static let compare = "arrow.left.arrow.right"
    public static let trend = "chart.xyaxis.line"
    public static let evidence = "book.fill"
    public static let privacy = "lock.fill"
    public static let settings = "gearshape.fill"

    // MARK: Actions and navigation
    public static let disclosure = "chevron.right"
    public static let expand = "chevron.down"
    public static let add = "plus"
    public static let close = "xmark"
    public static let retry = "arrow.clockwise"
    public static let share = "square.and.arrow.up"
    public static let delete = "trash"
    public static let help = "questionmark.circle"
    public static let play = "play.fill"
    public static let pause = "pause.fill"

    /// Every constant above. Tests check the list is well formed; keep it in sync when adding a name.
    public static let all: [String] = [
        bandTypical, bandWatch, bandOutside, bandNotMeasured,
        confidenceHigh, confidenceMedium, confidenceLow, confidenceNotReported,
        verdictRealChange, verdictWithinNoise, verdictNotComparable,
        evidenceA, evidenceB, evidenceC,
        info, caution,
        stageDone, stageCurrent, stageUpcoming,
        focus, runner, camera, watch, shoe, drill, history, compare, trend, evidence, privacy, settings,
        disclosure, expand, add, close, retry, share, delete, help, play, pause,
    ]
}
