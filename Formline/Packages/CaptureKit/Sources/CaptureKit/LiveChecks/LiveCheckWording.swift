import Foundation

/// Every sentence a live check can show or say. One case per verdict, so the copy lint covers all of them.
/// `message` says what the app sees; `hint` says what to do, short enough to be spoken from across the room.
enum LiveCheckWording: String, CaseIterable, Sendable {
    case heightOK, heightMissing, heightImplausible
    case beltSpeedOK, beltSpeedMissing, beltSpeedImplausible
    case storageOK, storageLow, storageFull, storageUnknown
    case thermalOK, thermalWarm, thermalHot, thermalUnknown
    case frameRateHigh, frameRateSixty, frameRateLow, frameRateUnknown
    case steadyOK, steadySlight, steadyMoving, steadyUnknown
    case levelOK, levelRolledSlight, levelRolled, levelUpSlight, levelUp, levelDownSlight, levelDown, levelFlat, levelUnknown
    case runnerSeen, runnerNotSeen
    case onePerson, severalPeople, peopleUnknown
    case inFrameOK, headCut, feetCut, sideCut, inFrameUnknown
    case sizeOK, sizeSlightlySmall, sizeTooSmall, sizeSlightlyLarge, sizeTooLarge, sizeUnknown
    case angleOK, angleSlightlyOff, angleOff, angleUnknown, angleNotChecked
    case lensOK, lensSlightlyHigh, lensHigh, lensSlightlyLow, lensLow, lensUnknown
    case lightOK, lightDim, lightTooDim, lightUnknown

    var message: String {
        switch self {
        case .heightOK: "Height entered."
        case .heightMissing: "Your height is needed to measure distances."
        case .heightImplausible: "That height looks off."
        case .beltSpeedOK: "Belt speed entered."
        case .beltSpeedMissing: "The belt speed is needed for speed and step length."
        case .beltSpeedImplausible: "That belt speed looks off."
        case .storageOK: "Enough free space."
        case .storageLow: "This iPhone is nearly full."
        case .storageFull: "Not enough free space to record."
        case .storageUnknown: "Checking free space."
        case .thermalOK: "Phone temperature is fine."
        case .thermalWarm: "The phone is getting warm."
        case .thermalHot: "The phone is too warm to record at full speed."
        case .thermalUnknown: "Checking the phone temperature."
        case .frameRateHigh: "High frame rate."
        case .frameRateSixty: "60 frames per second. Ground contact time will be an estimate."
        case .frameRateLow: "The frame rate is too low to time your steps."
        case .frameRateUnknown: "Checking the frame rate."
        case .steadyOK: "The phone is steady."
        case .steadySlight: "The phone is moving a little."
        case .steadyMoving: "The phone is moving."
        case .steadyUnknown: "Checking that the phone is steady."
        case .levelOK: "The phone is level."
        case .levelRolledSlight: "The phone is leaning slightly to one side."
        case .levelRolled: "The phone is leaning to one side."
        case .levelUpSlight: "The lens is pointing slightly up."
        case .levelUp: "The lens is pointing up."
        case .levelDownSlight: "The lens is pointing slightly down."
        case .levelDown: "The lens is pointing down."
        case .levelFlat: "The phone is lying too flat."
        case .levelUnknown: "Checking that the phone is level."
        case .runnerSeen: "Runner in view."
        case .runnerNotSeen: "Nobody in the picture yet."
        case .onePerson: "One person in view."
        case .severalPeople: "More than one person is in view."
        case .peopleUnknown: "Waiting for someone to step in."
        case .inFrameOK: "Head to feet are in the picture."
        case .headCut: "Your head is out of the picture."
        case .feetCut: "Your feet are out of the picture."
        case .sideCut: "You are at the edge of the picture."
        case .inFrameUnknown, .sizeUnknown, .angleUnknown: "Waiting for the runner."
        case .sizeOK: "Good distance."
        case .sizeSlightlySmall: "You look a little small in the picture."
        case .sizeTooSmall: "You are too small in the picture."
        case .sizeSlightlyLarge: "You fill most of the picture."
        case .sizeTooLarge: "You are too close to the camera."
        case .angleOK: "The camera is square to you."
        case .angleSlightlyOff: "The camera is slightly off to one side."
        case .angleOff: "The camera is not side-on."
        case .angleNotChecked: "Camera angle is not checked for this view."
        case .lensOK: "The lens is at hip height."
        case .lensSlightlyHigh: "The lens is a little above hip height."
        case .lensHigh: "The lens is well above hip height."
        case .lensSlightlyLow: "The lens is a little below hip height."
        case .lensLow: "The lens is well below hip height."
        case .lensUnknown: "Lens height is checked once the phone is level and you are in view."
        case .lightOK: "Enough light for sharp limbs."
        case .lightDim: "The light is a little dim, so fast-moving feet may blur."
        case .lightTooDim: "Too dark for sharp limbs."
        case .lightUnknown: "Checking the light."
        }
    }

    var hint: String? {
        switch self {
        case .heightMissing: "Enter your height on the phone."
        case .heightImplausible: "Check the height you entered."
        case .beltSpeedMissing: "Enter the belt speed on the phone."
        case .beltSpeedImplausible: "Check the belt speed you entered."
        case .storageLow: "Free up some space soon."
        case .storageFull: "Free up some space on this iPhone."
        case .thermalWarm: "Keep the phone out of direct sun."
        case .thermalHot: "Let the phone cool down first."
        case .frameRateSixty: "Choose a higher frame rate if your phone offers one."
        case .frameRateLow: "Choose a higher frame rate."
        case .steadySlight: "Prop the phone on something solid."
        case .steadyMoving: "Prop the phone on something solid and let go."
        case .levelRolledSlight: "Straighten the phone a little."
        case .levelRolled: "Straighten the phone until it stands upright."
        case .levelUpSlight: "Tip the phone forward a little."
        case .levelUp: "Tip the phone forward until the lens looks straight ahead."
        case .levelDownSlight: "Tip the phone back a little."
        case .levelDown: "Tip the phone back until the lens looks straight ahead."
        case .levelFlat: "Stand the phone upright."
        case .runnerNotSeen: "Step into the picture."
        case .severalPeople: "Ask others to step out of the picture, or stand closest to the camera."
        case .headCut: "Step back until your head is in the picture."
        case .feetCut: "Step back until your feet are in the picture."
        case .sideCut: "Move to the middle of the picture."
        case .sizeSlightlySmall: "Move the phone a little closer."
        case .sizeTooSmall: "Move the phone closer."
        case .sizeSlightlyLarge: "Move the phone back a little."
        case .sizeTooLarge: "Move the phone further back."
        case .angleSlightlyOff: "Turn the phone to face your path squarely."
        case .angleOff: "Stand side-on, and turn the phone to face your path squarely."
        case .lensSlightlyHigh: "Lower the phone a little."
        case .lensHigh: "Lower the phone to hip height."
        case .lensSlightlyLow: "Raise the phone a little."
        case .lensLow: "Raise the phone to hip height."
        case .lightDim: "Find brighter light if you can."
        case .lightTooDim: "Move to brighter light."
        default: nil
        }
    }
}
