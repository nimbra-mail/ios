import NimbraCore
import SwiftUI

/// People as pictures over their first names, in a row that scrolls: those the mail is from
/// most, or those a search found mail from, with how many.
struct SearchFaces: View {
    @Environment(AppModel.self) private var app
    let people: [FoundPerson]
    /// How many of the results are from each, by address; none while not all are known.
    var counts: [String: Int] = [:]
    /// What picking one does, for VoiceOver.
    var hint = Text("All mail exchanged with them")
    var size: CGFloat = 56
    let pick: (FoundPerson) -> Void
    /// Grows with the text, so a name keeps some of its letters at the largest sizes.
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 72

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(people, id: \.address) { found in
                    let person = Person(name: found.name, email: found.address)
                    let count = counts[found.address.lowercased()]
                    Button { pick(found) } label: {
                        VStack(spacing: 6) {
                            SenderAvatar(person: person, authenticity: app.vouched(found.address), size: size)
                            HStack(spacing: 4) {
                                Text(verbatim: person.firstName)
                                    .foregroundStyle(Color.textPrimary)
                                if let count {
                                    Text(count, format: .number)
                                        .foregroundStyle(Color.textTertiary)
                                        .fixedSize()
                                }
                            }
                            .nimbraText(.footnote)
                            .lineLimit(1)
                        }
                        .frame(width: width)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: found.name.isEmpty ? found.address : found.name))
                    .accessibilityValue(count.map { Text($0, format: .number) } ?? Text(verbatim: ""))
                    .accessibilityHint(hint)
                }
            }
            .padding(.horizontal, 12)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}
