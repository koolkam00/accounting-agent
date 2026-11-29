import Foundation

/// The live gates of guided capture (spec §2.2 differentiator 2).
///
/// The raw values are stable tokens: they are what the Watch readiness summary carries. Add cases, never rename.
/// `allCases` is the order in which checks are evaluated, listed on screen and spoken about: first what the
/// runner types in while still holding the phone, then the phone itself, then the runner in the picture.
public enum LiveCheckID: String, Codable, Sendable, CaseIterable, Hashable {
    case heightEntered
    case treadmillSpeedEntered
    case storage
    case thermalState
    case frameRate
    case phoneSteady
    case phoneLevel
    case runnerVisible
    case singlePerson
    case runnerInFrame
    case runnerSize
    case cameraAngle
    case lensHeight
    case shutterSpeed

    /// What a check looks at. Once the capture is armed only `.setup` and `.device` checks can send it back to
    /// the start: outdoors the runner is meant to leave the picture then.
    public enum Category: String, Codable, Sendable, CaseIterable {
        /// Things the runner enters before walking away from the phone.
        case setup
        /// The phone: storage, temperature, frame rate, how it is propped.
        case device
        /// The runner in the picture.
        case framing
    }

    public var category: Category {
        switch self {
        case .heightEntered, .treadmillSpeedEntered: .setup
        case .storage, .thermalState, .frameRate, .phoneSteady, .phoneLevel, .shutterSpeed: .device
        case .runnerVisible, .singlePerson, .runnerInFrame, .runnerSize, .cameraAngle, .lensHeight: .framing
        }
    }

    /// Whether a failure stops the capture (`.blocking`) or only lowers confidence later (`.advisory`).
    ///
    /// Advisory by default: a second person in view (the tracker follows the runner; a gym always has other
    /// people), the lens height (it needs the field of view and a level phone to judge) and the shutter speed
    /// (the runner often cannot add light).
    public var defaultSeverity: LiveCheckSeverity {
        switch self {
        case .singlePerson, .lensHeight, .shutterSpeed: .advisory
        default: .blocking
        }
    }

    /// Short on-screen name.
    public var title: String {
        switch self {
        case .heightEntered: "Your height"
        case .treadmillSpeedEntered: "Belt speed"
        case .storage: "Free space"
        case .thermalState: "Phone temperature"
        case .frameRate: "Frame rate"
        case .phoneSteady: "Phone steady"
        case .phoneLevel: "Phone level"
        case .runnerVisible: "Runner in view"
        case .singlePerson: "One person"
        case .runnerInFrame: "Head to feet in frame"
        case .runnerSize: "Distance"
        case .cameraAngle: "Camera angle"
        case .lensHeight: "Lens height"
        case .shutterSpeed: "Light"
        }
    }

    /// SF Symbol shown next to the title (status is never colour alone: see `LiveCheckState.symbolName`).
    public var symbolName: String {
        switch self {
        case .heightEntered: "ruler"
        case .treadmillSpeedEntered: "speedometer"
        case .storage: "internaldrive"
        case .thermalState: "thermometer.medium"
        case .frameRate: "film"
        case .phoneSteady: "hand.raised.slash"
        case .phoneLevel: "level"
        case .runnerVisible: "figure.run"
        case .singlePerson: "person"
        case .runnerInFrame: "person.crop.rectangle"
        case .runnerSize: "arrow.up.left.and.arrow.down.right"
        case .cameraAngle: "angle"
        case .lensHeight: "arrow.up.and.down"
        case .shutterSpeed: "sun.max"
        }
    }
}
