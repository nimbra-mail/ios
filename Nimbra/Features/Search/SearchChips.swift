import SwiftUI

/// The filters over Search's field, in one row that scrolls: From, Date, Has file and Unread,
/// then the account (with more than one) and Trash and Spam. One that is on is in the
/// accent's tint, and a tap takes it off.
struct SearchChips: View {
    @Environment(AppModel.self) private var app
    @Binding var filters: SearchFilters
    /// Opens the people, to choose who the mail is from.
    let pickSender: () -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                sender
                age
                toggle("Has file", icon: .clip, isOn: $filters.hasFile)
                toggle("Unread", icon: .mailDot, isOn: $filters.isUnread)
                if app.spaceAccounts.count > 1 { account }
                toggle("Trash and Spam", icon: .trash, isOn: $filters.anywhere)
                    .accessibilityHint(Text("Search Trash and Spam too"))
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private var sender: some View {
        Button {
            if filters.who != nil {
                filters.who = nil
            } else {
                pickSender()
            }
        } label: {
            ChipLabel(
                title: filters.who.map { Text(verbatim: $0.title) } ?? Text("From"), icon: .user,
                isSelected: filters.who != nil, trailing: filters.who == nil ? nil : .x
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(filters.who != nil ? .isSelected : [])
        .accessibilityHint(filters.who == nil ? Text(verbatim: "") : Text("Remove filter"))
    }

    private var age: some View {
        Menu {
            Picker(selection: $filters.age) {
                Text("Any time").tag(SearchFilters.Age?.none)
                ForEach(SearchFilters.Age.allCases) { age in
                    Text(age.title).tag(Optional(age))
                }
            } label: {
                Text("Date")
            }
        } label: {
            ChipLabel(title: filters.age.map { Text($0.title) } ?? Text("Date"), icon: .calendar, isSelected: filters.age != nil, trailing: .down)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Date"))
        .accessibilityValue(filters.age.map { Text($0.title) } ?? Text("Any time"))
        .accessibilityAddTraits(filters.age == nil ? [] : .isSelected)
    }

    private var account: some View {
        let searched = app.searchedAccounts
        let only = searched.count == 1 ? searched.first : nil
        return Menu {
            Picker(selection: Binding { only } set: { app.pickSearchAccount($0) }) {
                Text("All accounts").tag(Account.ID?.none)
                ForEach(app.spaceAccounts) { account in
                    Text(verbatim: account.email).tag(Optional(account.id))
                }
            } label: {
                Text("Account")
            }
        } label: {
            ChipLabel(
                title: only.flatMap(app.account).map { Text(verbatim: $0.email) } ?? Text("All accounts"), icon: .mail,
                isSelected: only != nil, trailing: .down
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Account"))
        .accessibilityValue(only.flatMap(app.account).map { Text(verbatim: $0.email) } ?? Text("All accounts"))
        .accessibilityAddTraits(only == nil ? [] : .isSelected)
    }

    private func toggle(_ title: LocalizedStringKey, icon: NimbraIcon, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            ChipLabel(title: Text(title), icon: icon, isSelected: isOn.wrappedValue, trailing: isOn.wrappedValue ? .x : nil)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }
}
