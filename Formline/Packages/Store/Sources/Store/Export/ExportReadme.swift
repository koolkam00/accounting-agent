import Foundation

/// Text of the `README.txt` in an export. User-facing copy: linted against `CopySafety` in the tests.
public enum ExportReadme {
    /// The pain banner. Shown wherever pain data is shown, and an export shows it.
    public static let painNote = "Formline describes how you move. It can't tell you why something hurts. "
        + "If pain is new, sharp, or not settling, see a physiotherapist or doctor."

    /// The whole README for one export: what the folder is, what each file holds, and how to read the values.
    public static func text(for manifest: ExportManifest) -> String {
        var lines: [String] = [
            "Formline data export",
            "====================",
            "",
            "Exported: \(ExportTimestamp.string(from: manifest.exportedAt)) (UTC)",
            "Format version: \(manifest.formatVersion)",
            "",
            "This folder is a copy of everything Formline keeps on this iPhone. Formline wrote it on this device",
            "and sent nothing anywhere. The files are not encrypted: keep the folder somewhere you trust, and",
            "look at what is in it before you share it with anyone.",
            "",
            "Files",
            "-----",
        ]
        for file in ExportFile.allCases {
            lines.append(file.fileName)
            lines.append("    \(file.explanation)")
        }
        lines.append("\(ExportFile.mediaDirectoryName)/")
        if manifest.includesMedia {
            lines.append("    Videos/      the clips you filmed or imported")
            lines.append("    PoseTracks/  the body positions Formline found in each clip")
            lines.append("    Thumbnails/  small preview images")
            lines.append("    Each file is named after the id of its session in \(ExportFile.sessions.fileName).")
        } else {
            lines.append("    Not included: this export was made without videos, pose tracks and thumbnails.")
        }
        lines += [
            "",
            "Reading the files",
            "-----------------",
            "The .json files are plain text. Dates are UTC in ISO 8601 form, to the millisecond.",
            "Angles are degrees of flexion (0 = straight). Lengths are centimetres. Times inside a clip are",
            "seconds from the start of the clip; times inside a workout are seconds from the start of the workout.",
            "",
        ]
        return lines.joined(separator: "\n")
    }
}
