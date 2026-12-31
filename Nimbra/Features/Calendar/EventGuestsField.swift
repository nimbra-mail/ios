import NimbraCore
import SwiftUI

/// Who is invited: a chip each, and a field that suggests the people the user writes to. A
/// whole address invites someone new.
struct EventGuestsField: View {
    @Environment(AppModel.self) private var app
    @Binding var guests: [EventGuest]
    /// The calendar account they are invited from.
    let account: String?
    @State private var typed = ""
    @State private var found: [Person] = []

    var body: some View {
        GroupCard {
            VStack(alignment: .leading, spacing: 0) {
                if !guests.isEmpty {
                    FlowLayout(spacing: 8, lineSpacing: 4) {
                        ForEach(guests, id: \.email) { guest in
                            Button { guests.removeAll { $0.email == guest.email } } label: {
                                ChipLabel(title: Text(verbatim: guest.shownName), isSelected: true, trailing: .x)
                                    .lineLimit(1)
                                    .frame(minHeight: 44)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel(Text("Remove \(guest.shownName)"))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                }
                TextField("Invite people", text: $typed, prompt: Text.fieldPrompt("Invite people"))
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .onSubmit(submit)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                ForEach(found, id: \.email) { person in
                    Button { add(person) } label: {
                        PersonRow(
                            person: person, title: .matching(person.name.isEmpty ? person.email : person.name, typed: typed), subtitle: person.email,
                            authenticity: app.vouched(person.email)
                        )
                        .padding(.horizontal, 16)
                        .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .task(id: typed) { found = await app.guests(for: typed, besides: guests, from: account) }
    }

    private func submit() {
        let address = typed.trimmingCharacters(in: .whitespaces)
        if isEmailAddress(text: address) { add(Person(name: "", email: address)) } else if let person = found.first { add(person) }
    }

    private func add(_ person: Person) {
        typed = ""
        guard !guests.contains(where: { $0.email.caseInsensitiveCompare(person.email) == .orderedSame }) else { return }
        guests.append(EventGuest(email: person.email, name: person.name, answer: .waiting, optional: false, unreached: false))
    }
}
