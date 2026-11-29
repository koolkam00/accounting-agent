extension SyncBlockReason {
    /// One sentence the app can show next to data that stays on the device, for example in Settings.
    /// User-facing, so it follows the copy rules and is linted in the tests.
    public var explanation: String {
        switch self {
        case .healthKitDerived:
            "Apple Health and Apple Watch data, and anything Formline works out from it, stays on this device."
        case .painJournal:
            "Your pain journal stays on this device."
        case .bodyMeasurements:
            "Your height and leg length stay on this device."
        case .personalHealthInformation:
            "Personal health information stays on this device."
        case .iCloudSessionSyncOff:
            "iCloud sync is off, so this stays on this device."
        }
    }
}
