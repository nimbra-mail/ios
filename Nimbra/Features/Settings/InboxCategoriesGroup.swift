import NimbraCore
import SwiftUI

/// An account's page · how its inbox is divided: off, categories, or Important and Other;
/// which of it notifies; and for Gmail, whether Nimbra also moves mail in Gmail itself, which
/// is asked first with what it does there.
struct InboxCategoriesGroup: View {
    let account: Account
    @Environment(AppModel.self) private var app
    @State private var asksGmail = false

    var body: some View {
        if let categories = app.categories[account.id] {
            let isDivided = categories.style != .off
            GroupCard {
                SettingsMenuRow(
                    title: Text("Inbox categories"), icon: .inbox, divider: false,
                    options: CategoryStyle.allCases, selection: style(categories)
                ) { Text($0.label) }
                if isDivided {
                    SettingsToggleRow(title: Text("Notify only for important mail"), icon: .bell, isOn: importantOnly(categories))
                }
                if isDivided, account.kind == .gmail {
                    SettingsToggleRow(title: Text("Sort on Gmail too"), icon: .sort, isOn: sortsOnGmail(categories))
                }
            }
            .alert(Text("Sort on Gmail too?"), isPresented: $asksGmail) {
                Button("Cancel", role: .cancel) {}
                Button("Continue") { Task { await app.setSortsOnGmail(true, for: account.id) } }
            } message: {
                Text("Nimbra will move automated mail out of Primary in Gmail itself, so it moves on every device you use. Turning this off later doesn’t move it back.")
            }
            GroupFootnote("Categories (People, Notifications, Newsletters) or Important and Other.")
            if isDivided {
                GroupFootnote(importantWords(categories.style))
            }
            if isDivided, account.kind == .gmail {
                GroupFootnote(gmailWords)
            }
        }
    }

    private func importantWords(_ style: CategoryStyle) -> Text {
        let what = style == .importantOther ? String(localized: "Only Important.") : String(localized: "Only People and Notifications.")
        return Text(verbatim: String(localized: "Notify only for important mail") + ": " + what)
    }

    private var gmailWords: Text {
        let what = String(localized: "Moves automated mail out of Primary in Gmail itself, and lets you pick where a sender’s mail goes.")
        return Text(verbatim: String(localized: "Sort on Gmail too") + ": " + what)
    }

    private func style(_ categories: InboxCategories) -> Binding<CategoryStyle> {
        Binding(get: { categories.style }, set: { picked in
            Task { await app.setCategoryStyle(picked, for: account.id) }
        })
    }

    private func importantOnly(_ categories: InboxCategories) -> Binding<Bool> {
        Binding(get: { categories.importantOnly }, set: { on in
            Task { await app.setImportantOnly(on, for: account.id) }
        })
    }

    /// On only once the person said yes to it.
    private func sortsOnGmail(_ categories: InboxCategories) -> Binding<Bool> {
        Binding(get: { categories.sortOnGmail }, set: { on in
            if on { asksGmail = true } else { Task { await app.setSortsOnGmail(false, for: account.id) } }
        })
    }
}
