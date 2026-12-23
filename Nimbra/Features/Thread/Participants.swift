import NimbraCore
import SwiftUI

/// Overlapping faces and "Mira, Jonah and you · 3 messages".
struct Participants: View {
    let people: [Person]
    let messageCount: Int
    /// What each person's mail here says about them, for their picture.
    let authenticity: (Person) -> Authenticity
    /// Whether the person wrote one of the account's own copies here.
    var ownCopy: (Person) -> Bool = { _ in false }
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: -5) {
                ForEach(people.prefix(3), id: \.email) { person in
                    SenderAvatar(person: person, authenticity: authenticity(person), ownCopy: ownCopy(person), size: 24)
                        .padding(2)
                        .background(Color.bgList, in: .circle)
                }
            }
            .padding(-2)
            Text(verbatim: "\(names) · \(count)")
                .nimbraText(.footnote)
                .foregroundStyle(Color.textTertiary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    /// Others by first name, the signed-in person as "you".
    private var names: String {
        let mine = Set(app.allAccounts.map { $0.email.lowercased() })
        let others = people.filter { !mine.contains($0.email.lowercased()) }.map(\.firstName)
        let you = String(localized: "you")
        let all = people.contains { mine.contains($0.email.lowercased()) } ? others + [you] : others
        return all.formatted(.list(type: .and))
    }

    /// "3 messages", "1 message".
    private var count: String {
        String(AttributedString(localized: "^[\(messageCount) message](inflect: true)").characters)
    }
}
