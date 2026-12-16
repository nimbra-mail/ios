import AudioToolbox
import Foundation

extension NotificationSoundOption {
    /// Plays the sound once, as Settings picks it.
    func preview() {
        guard self != .systemDefault else {
            AudioServicesPlaySystemSound(1007)
            return
        }
        let file = rawValue as NSString
        guard let url = Bundle.main.url(forResource: file.deletingPathExtension, withExtension: file.pathExtension) else { return }
        var sound: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(url as CFURL, &sound) == kAudioServicesNoError else { return }
        let played = sound
        AudioServicesPlaySystemSoundWithCompletion(played) { AudioServicesDisposeSystemSoundID(played) }
    }
}
