import CoreGraphics

/// How the room between the composer's header and its formatting bar is shared: the
/// address rows (From, To, Cc, Bcc, Subject, the files) take their natural height, and
/// scroll once that would leave the message too little room, as with the keyboard up on
/// a short screen (a phone in landscape).
nonisolated struct ComposeWritingLayout {
    /// The most the message keeps for itself before the rows above it scroll.
    static let messageRoom: CGFloat = 160
    /// On a screen too short for `messageRoom`, the share of it the message keeps.
    static let messageShare: CGFloat = 0.65

    let availableHeight: CGFloat
    let naturalFieldsHeight: CGFloat

    var fieldsHeight: CGFloat {
        let available = max(0, availableHeight)
        let message = min(Self.messageRoom, available * Self.messageShare)
        return min(max(0, naturalFieldsHeight), available - message)
    }
}
