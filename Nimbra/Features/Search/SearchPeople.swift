import NimbraCore
import SwiftUI

/// The People a search offers for what is typed (at most three, as on the Mac), each with
/// their picture when their mail earned one, the typed part of the name in Medium. Picking
/// one searches all the mail exchanged with them, or only from them for the From filter.
struct SearchPeople: View {
    @Environment(AppModel.self) private var app
    let people: [FoundPerson]
    let typed: String
    /// What picking one does, for VoiceOver.
    var hint = Text("All mail exchanged with them")
    let pick: (FoundPerson) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(people.enumerated()), id: \.element.address) { index, found in
                Button {
                    pick(found)
                } label: {
                    PersonRow(
                        person: Person(name: found.name, email: found.address),
                        title: .matching(found.name.isEmpty ? found.address : found.name, typed: typed),
                        subtitle: found.address,
                        divider: index > 0,
                        authenticity: app.vouched(found.address)
                    )
                    .padding(.horizontal, 20)
                }
                .buttonStyle(.plain)
                .accessibilityHint(hint)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("People"))
    }
}
