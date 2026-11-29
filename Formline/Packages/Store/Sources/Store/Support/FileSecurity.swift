import Foundation

/// Data-protection class for media files. Only applied on iOS; elsewhere files get the platform default.
public enum MediaFileProtection: String, Codable, Sendable, CaseIterable {
    /// Readable only while the device is unlocked.
    case complete
    /// Like `complete`, but a file that is already open stays readable after the device locks and new files can
    /// still be created. Default: an analysis that is running when the screen locks can finish.
    case completeUnlessOpen
    /// Readable after the first unlock following a restart (the iOS default).
    case completeUntilFirstUserAuthentication
}

/// The iOS-only file attributes Formline sets. Everything here compiles to a no-op on other platforms so the
/// callers stay free of platform checks.
enum FileSecurity {
    /// Attributes for a newly created media folder; files created inside inherit them.
    static func directoryAttributes(for protection: MediaFileProtection) -> [FileAttributeKey: Any]? {
        #if os(iOS)
        return [.protectionKey: protection.fileProtectionType]
        #else
        return nil
        #endif
    }

    /// Options for writing a media file in one step with the right protection class.
    static func writingOptions(for protection: MediaFileProtection) -> Data.WritingOptions {
        #if os(iOS)
        switch protection {
        case .complete: return [.atomic, .completeFileProtection]
        case .completeUnlessOpen: return [.atomic, .completeFileProtectionUnlessOpen]
        case .completeUntilFirstUserAuthentication: return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        }
        #else
        return [.atomic]
        #endif
    }

    /// Sets the protection class of an existing file or folder (a file moved in keeps the class it was created with).
    static func protect(itemAt url: URL, with protection: MediaFileProtection) throws {
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: protection.fileProtectionType], ofItemAtPath: url.path)
        #endif
    }

    /// Keeps a folder and everything in it out of device backups.
    static func excludeFromBackup(_ url: URL) throws {
        #if os(iOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var target = url
        try target.setResourceValues(values)
        #endif
    }
}

#if os(iOS)
extension MediaFileProtection {
    var fileProtectionType: FileProtectionType {
        switch self {
        case .complete: .complete
        case .completeUnlessOpen: .completeUnlessOpen
        case .completeUntilFirstUserAuthentication: .completeUntilFirstUserAuthentication
        }
    }
}
#endif
