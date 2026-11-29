#if os(iOS)
import AVFoundation
import CoreMedia
import Foundation

/// What the camera and the phone report about themselves, for the live checks.
extension CameraSession: CameraConditionsProviding {
    public func currentConditions() async -> CameraConditions {
        let selection = selectedFormat
        var conditions = CameraConditions(
            selectedFrameRate: selection?.frameRate, freeDiskBytes: Self.freeDiskBytes(),
            thermalState: Self.thermalState(ProcessInfo.processInfo.thermalState),
            fieldOfViewDegrees: selection?.format.fieldOfViewDegrees)
        if let camera = configuredCamera {
            let exposure = CMTimeGetSeconds(camera.exposureDuration)
            if exposure.isFinite, exposure > 0 { conditions.exposureDurationSeconds = exposure }
            conditions.iso = Double(camera.iso)
        }
        return conditions
    }

    /// Space the system would make available for something the user asked for, on the volume the app writes to.
    static func freeDiskBytes() -> Int64? {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }

    static func thermalState(_ state: ProcessInfo.ThermalState) -> CaptureThermalState {
        switch state {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .serious
        }
    }
}
#endif
