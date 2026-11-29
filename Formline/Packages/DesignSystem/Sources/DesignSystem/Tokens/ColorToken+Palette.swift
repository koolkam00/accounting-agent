import Foundation

extension ColorToken {
    /// The palette as data: `0xRRGGBB` for the light and dark appearance.
    /// Changing a value here is safe as long as `ContrastTests` stays green.
    var hexPair: (light: UInt32, dark: UInt32) {
        switch self {
        case .surface: (0xF5F7FA, 0x0B1220)
        case .surfaceRaised: (0xFFFFFF, 0x162033)
        case .textPrimary: (0x0F1B2D, 0xF2F5F9)
        case .textSecondary: (0x465366, 0xB4BECC)

        case .accent: (0x0F55CC, 0x7FB2FF)
        case .accentPressed: (0x0B3F99, 0xA9CBFF)
        case .accentSubtle: (0xE3ECFC, 0x13284D)
        case .onAccent: (0xFFFFFF, 0x0B1220)
        case .border: (0x74808F, 0x7A8799)

        case .bandTypical: (0x0A6B60, 0x62D6C6)
        case .bandTypicalBackground: (0xE1F3F0, 0x0E302D)
        case .bandWatch: (0x4A45B0, 0xB2AEFF)
        case .bandWatchBackground: (0xECEBFA, 0x25244F)
        case .bandOutside: (0x96296A, 0xF4A0CC)
        case .bandOutsideBackground: (0xFAE9F2, 0x3D1B2E)
        case .bandNotMeasured: (0x465366, 0xB4BECC)
        case .bandNotMeasuredBackground: (0xE9EDF2, 0x222D40)

        case .confidenceHigh: (0x0D3E8C, 0x9CC4FF)
        case .confidenceHighBackground: (0xE2ECFB, 0x14294A)
        case .confidenceMedium: (0x35506F, 0xB0C6DE)
        case .confidenceMediumBackground: (0xE8EEF5, 0x1E2C40)
        case .confidenceLow: (0x545F70, 0xB8C0CC)
        case .confidenceLowBackground: (0xEDF0F3, 0x242D3B)
        case .confidenceNotReported: (0x5B6470, 0xAEB5BF)
        case .confidenceNotReportedBackground: (0xF0F1F3, 0x22272F)

        case .verdictRealChange: (0x0F55CC, 0x7FB2FF)
        case .verdictRealChangeBackground: (0xE3ECFC, 0x13284D)
        case .verdictWithinNoise: (0x465366, 0xB4BECC)
        case .verdictWithinNoiseBackground: (0xE9EDF2, 0x222D40)
        case .verdictNotComparable: (0x5F5A52, 0xC2BBB0)
        case .verdictNotComparableBackground: (0xF1EEEA, 0x2E2A25)

        case .evidenceA: (0x0F1B2D, 0xF2F5F9)
        case .evidenceABackground: (0xDFE5EC, 0x2A3549)
        case .evidenceB: (0x33425A, 0xC9D2DE)
        case .evidenceBBackground: (0xE7EBF0, 0x253042)
        case .evidenceC: (0x545F70, 0xB8C0CC)
        case .evidenceCBackground: (0xEDF0F3, 0x242D3B)

        case .info: (0x0B5CAD, 0x8CC4F5)
        case .infoBackground: (0xE4F0FA, 0x11293F)
        case .caution: (0x854700, 0xF2C078)
        case .cautionBackground: (0xFBF0DB, 0x3A2A10)
        }
    }
}
