import SwiftUI

/// The mail a filter's search catches now, the newest: to look at, not to open.
struct CaughtMailView: View {
    let accountID: Account.ID
    let query: String
    let count: Int
    @Environment(AppModel.self) private var app
    @State private var messages: [MailThread]?
    @State private var isAll = true
    @State private var isUnavailable = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let messages {
                    if !isAll || messages.count < count {
                        GroupFootnote("The newest ones. Your own mail is never filtered.")
                            .padding(.horizontal, 20)
                    }
                    ForEach(messages) { message in
                        ThreadRow(thread: message, showsPlace: true)
                            .accessibilityElement(children: .combine)
                    }
                } else if isUnavailable {
                    MessagesUnavailable { await load() }
                } else {
                    LoadingRows()
                }
            }
            .padding(.bottom, 24)
        }
        .background(Color.surfaceRaised)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { NavTitle(title: title) }
        }
        .task { if messages == nil { await load() } }
    }

    private var title: Text {
        count >= FilterForm.mostCounted
            ? Text("500 or more existing messages match")
            : Text("\(count) messages", comment: "The title of the mail a filter catches now.")
    }

    private func load() async {
        isUnavailable = false
        guard let found = await app.caught(by: query, in: accountID) else {
            isUnavailable = !Task.isCancelled
            return
        }
        (messages, isAll) = found
    }
}
