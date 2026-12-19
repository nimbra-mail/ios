import SwiftUI

// The sun's and the moon's light over Inbox zero, as the Mac draws them (`list.rs`). They
// are light, not theme colors, so they are the same in every theme and appearance.

extension Color {
    /// The sun's face, warm white into amber.
    static let sunTop = Color(red: 0xFF / 255, green: 0xFA / 255, blue: 0xF0 / 255)
    static let sunBottom = Color(red: 0xFF / 255, green: 0xC2 / 255, blue: 0x7A / 255)
    /// The sun's glow around it.
    static let sunGlow = Color(red: 0xFF / 255, green: 0xC9 / 255, blue: 0x8A / 255)
    /// The moon's glow around it, a cool white.
    static let moonGlow = Color(red: 0xF3 / 255, green: 0xEE / 255, blue: 0xFF / 255)
}
