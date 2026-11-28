import NimbraCore
import SwiftUI

/// The People a search offers for what is typed: the accounts' contacts first, each with
/// their picture, the typed part of the name in Medium. Picking one searches their mail.
struct SearchPeople: View {
    let people: [FoundPerson]
    let typed: String
    let pick: (FoundPerson) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(people, id: \.address) { found in
                Button {
                    pick(found)
                } label: {
                    PersonRow(
                        person: Person(name: found.name, email: found.address),
                        title: .matching(found.name.isEmpty ? found.address : found.name, typed: typed),
                        subtitle: found.address,
                        divider: true
                    )
                    .padding(.horizontal, 20)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("People"))
    }
}
