import Testing
@testable import Nimbra

/// Settings plays a sound as it is picked; the sound is freed on an audio thread when it
/// ends, which trapped while the preview was main-actor isolated.
@MainActor
struct NotificationSoundPreviewTests {
    @Test func everySoundPlaysToItsEndWithoutTrapping() async throws {
        for option in NotificationSoundOption.allCases where option != .systemDefault {
            option.preview()
        }
        // Long enough for each sound to end and run its completion.
        try await Task.sleep(for: .seconds(4))
    }
}
