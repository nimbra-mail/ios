import SwiftUI

/// Star and Stop starring, by address, for a conversation's senders (Settings › Lists and swipes ›
/// Star). Nothing where it is not offered.
struct StarSenderItems: View {
    let id: MailThread.ID
    /// Only these; nil for each of the conversation's (`starrableSenders`).
    var people: [Person]?
    /// The kit's glyph beside each, as the menu's other items have them or not.
    var showsIcons = true
    @Environment(AppModel.self) private var app

    var body: some View {
        ForEach(people ?? app.starrableSenders(of: id), id: \.email) { person in
            let listed = app.isStarredSender(person.email)
            Button {
                Task { await app.toggleStarSender(of: id, from: person) }
            } label: {
                if showsIcons {
                    Label { title(person, listed: listed) } icon: {
                        Image((listed ? NimbraIcon.starMinus : .star).rawValue)
                    }
                } else {
                    title(person, listed: listed)
                }
            }
        }
    }

    private func title(_ person: Person, listed: Bool) -> Text {
        let address = AppModel.shownAddress(person.email)
        return listed ? Text("Stop starring \(address)") : Text("Star \(address)")
    }
}
