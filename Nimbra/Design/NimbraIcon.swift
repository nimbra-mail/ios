import SwiftUI

/// The Lucide glyphs the Figma kit uses, as template vectors
/// (`Assets.xcassets/Icons`). They take the foreground style.
nonisolated enum NimbraIcon: String {
    case activity
    case alert
    case archive
    case back
    case ban
    case bell
    case bellOff = "bell-off"
    case bold
    case bookOpen = "book-open"
    case briefcase
    case brush
    case bullets
    case calendar
    case check
    case clip
    case clipboard
    case clock
    case clockArrowUp = "clock-arrow-up"
    case code
    case compose
    case copy
    case crescent
    case done
    case down
    case download
    case draft
    case eye
    case eyeOff = "eye-off"
    case file
    case filePlus = "file-plus"
    case fileText = "file-text"
    case folder
    case forward
    case heart
    case house
    case image
    case info
    case inbox
    case italic
    case layers
    case link
    case list
    case loader
    case key
    case lock
    case lockOpen = "lock-open"
    case mail
    case mailDot = "mail-dot"
    case mailOpen = "mail-open"
    case moon
    case more
    case news
    case next
    case numbers
    case palette
    case pen
    case pencil
    case plus
    case power
    case quote
    case reload
    case replyAll = "reply-all"
    case reply
    case rocket
    case search
    case settings
    case send
    case shield
    case shieldAlert = "shield-alert"
    case shieldCheck = "shield-check"
    case shieldX = "shield-x"
    case sidebar
    case sort
    case sparkles
    case star
    case starMinus = "star-minus"
    case sun
    case tag
    case trash
    case type
    case underline
    case undo
    case up
    case user
    case updown
    case upload
    case users
    case wifiOff = "wifi-off"
    case x
    case zap
}

/// A kit icon at a size in points, scaling with Dynamic Type.
struct Icon: View {
    let icon: NimbraIcon
    @ScaledMetric private var size: CGFloat

    init(_ icon: NimbraIcon, size: CGFloat = 20) {
        self.icon = icon
        _size = ScaledMetric(wrappedValue: size)
    }

    var body: some View {
        Image(icon.rawValue)
            .resizable()
            .renderingMode(.template)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
