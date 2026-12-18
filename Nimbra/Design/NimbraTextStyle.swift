import SwiftUI

/// The `iOS/…` text styles from the Figma file: Geist for the interface,
/// Instrument Serif for titles, Geist Mono for overlines. Each one scales with
/// Dynamic Type relative to the system style it stands in for.
nonisolated enum NimbraTextStyle {
    /// iOS/Large Title: a screen's serif title ("Inbox").
    case largeTitle
    /// iOS/Large Title Italic: the italic word in a large title.
    case largeTitleItalic
    /// iOS/Title: a sheet's serif title.
    case title
    /// iOS/Title Italic: the italic words in a title.
    case titleItalic
    /// iOS/Subject: an open thread's subject, in Geist as on the Mac (22/28).
    case subject
    /// The Inbox zero headline (64/66).
    case display
    case displayItalic
    /// The line under Inbox zero (20/26, serif italic).
    case quote
    case headline
    case body
    case bodyMedium
    /// iOS/Reading: a message's text, with room between lines.
    case reading
    /// iOS/Sender: a thread row's sender.
    case sender
    /// A read row's sender while unread mail stands out (Settings › Appearance): the
    /// sender's size in the regular weight.
    case senderRegular
    case subhead
    case subheadMedium
    /// An unread row's subject while unread mail stands out: the subhead in semibold.
    case subheadSemiBold
    case footnote
    case caption
    /// iOS/Tab: a tab bar label.
    case tab
    case mono
    /// iOS/Overline: Geist Mono labels ("TODAY", the date).
    case overline

    var fontName: String {
        switch self {
        case .largeTitle, .title, .display: "InstrumentSerif-Regular"
        case .largeTitleItalic, .titleItalic, .displayItalic, .quote: "InstrumentSerif-Italic"
        case .headline, .sender, .subject, .subheadSemiBold: "Geist-SemiBold"
        case .bodyMedium, .subheadMedium, .caption, .tab: "Geist-Medium"
        case .body, .reading, .subhead, .senderRegular, .footnote: "Geist-Regular"
        case .mono, .overline: "GeistMono-Medium"
        }
    }

    var size: CGFloat {
        switch self {
        case .display, .displayItalic: 64
        case .largeTitle, .largeTitleItalic: 36
        case .title, .titleItalic: 30
        case .subject: 22
        case .quote: 20
        case .headline, .body, .bodyMedium, .reading: 17
        case .sender, .senderRegular: 16
        case .subhead, .subheadMedium, .subheadSemiBold: 15
        case .footnote: 13
        case .caption, .mono: 12
        case .overline: 11
        case .tab: 10
        }
    }

    var lineHeight: CGFloat {
        switch self {
        case .display, .displayItalic: 66
        case .largeTitle, .largeTitleItalic: 40
        case .title, .titleItalic: 36
        case .subject: 28
        case .reading: 27
        case .quote: 26
        case .body, .bodyMedium: 24
        case .headline: 22
        case .sender, .senderRegular: 21
        case .subhead, .subheadMedium, .subheadSemiBold: 20
        case .footnote: 18
        case .caption, .mono: 16
        case .overline: 14
        case .tab: 12
        }
    }

    /// Figma's letter spacing (a percentage of the size) in points.
    var tracking: CGFloat {
        let percent: CGFloat = switch self {
        case .display, .displayItalic: -1.5
        case .largeTitle, .largeTitleItalic, .title, .titleItalic: -0.5
        case .headline: -1
        case .body, .bodyMedium, .reading: -0.6
        case .sender, .senderRegular: -0.8
        case .subhead, .subheadMedium, .subheadSemiBold: -0.4
        case .footnote, .caption: -0.2
        case .quote, .tab, .mono, .subject: 0
        case .overline: 8
        }
        return size * percent / 100
    }

    var relativeTo: Font.TextStyle {
        switch self {
        case .display, .displayItalic, .largeTitle, .largeTitleItalic: .largeTitle
        case .title, .titleItalic: .title
        case .subject: .title2
        case .quote: .title3
        case .headline: .headline
        case .body, .bodyMedium, .reading: .body
        case .sender, .senderRegular: .callout
        case .subhead, .subheadMedium, .subheadSemiBold: .subheadline
        case .footnote: .footnote
        case .caption, .mono, .overline: .caption
        case .tab: .caption2
        }
    }

    var font: Font { .custom(fontName, size: size, relativeTo: relativeTo) }
}

extension NimbraTextStyle {
    /// The style's font drawn `scale` times larger, still scaling with Dynamic Type (the
    /// mail text size).
    func font(scaledBy scale: CGFloat) -> Font {
        .custom(fontName, size: size * scale, relativeTo: relativeTo)
    }
}
