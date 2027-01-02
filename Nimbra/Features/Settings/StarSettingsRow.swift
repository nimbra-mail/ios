/// A row of Settings › Lists and swipes › Star.
nonisolated enum StarSettingsRow {
    case starredFirst, collapse, autoStar, senderList

    /// The rows of the group, in order. Only Starred first has a section to cut, and the
    /// list of senders is there while their switch is on, as on the Mac.
    static func shown(starredFirst: Bool, autoStar: Bool) -> [StarSettingsRow] {
        [.starredFirst, starredFirst ? .collapse : nil, .autoStar, autoStar ? .senderList : nil].compactMap(\.self)
    }
}
