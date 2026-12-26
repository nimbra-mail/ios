import AVFoundation

/// Whether the app may use the camera: iOS's answer, asked only when a screen needs it
/// (`PhoneSetupFlow`). Tests pass their own.
nonisolated struct CameraAccess: Sendable {
    /// Asks the first time, then says what was answered.
    let request: @Sendable () async -> Bool

    static let system = CameraAccess {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
    }
}
