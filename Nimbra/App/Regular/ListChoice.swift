import SwiftUI

/// What the list column shows beside the sidebar: the inbox of the account shown (its
/// split inbox category, `app.split`), another mailbox's list, the Scheduled list or the
/// mail templates.
nonisolated enum ListChoice: Hashable, Sendable {
    case inbox
    case listing(ListingKey)
    /// Its messages are drafts: they open in Compose, never in the thread column.
    case scheduled(ScheduledList)
    /// A tap starts a message, in Compose too.
    case templates
}

extension AppModel {
    /// The threads a list column shows, in its order (the inbox as its filter lets through).
    func threads(in choice: ListChoice) -> [MailThread] {
        switch choice {
        case .inbox: inboxFilter.apply(inboxThreads)
        case .listing(let key): listings[key]?.threads ?? []
        case .scheduled, .templates: []
        }
    }

    /// Whether the list has nothing to show yet: no threads, and its first page still coming.
    func isLoading(_ choice: ListChoice) -> Bool {
        switch choice {
        case .inbox: !isInEmptySpace && inboxThreads.isEmpty && inboxListing?.isListed != true
        case .listing(let key): (listings[key]?.threads ?? []).isEmpty && listings[key]?.isListed != true
        case .scheduled, .templates: false
        }
    }

    /// Whether the list names accounts to sign in to in its mail's place (`SignInList`).
    func listsAccountsToSignIn(_ choice: ListChoice) -> Bool {
        switch choice {
        case .inbox: !inboxAccountsToSignIn.isEmpty
        case .listing(let key): !accountsToSignIn(for: key).isEmpty
        case .scheduled, .templates: false
        }
    }

    /// Whether the list is known to be empty: Inbox zero, for the account's inbox and for
    /// All inboxes alike, and an empty Space's (no account yet: the sidebar says what to do).
    /// Not while someone waits in Gatekeeper: their mail opens beside the list.
    func isInboxZero(_ choice: ListChoice) -> Bool {
        switch choice {
        case .inbox: isInEmptySpace || (inboxThreads.isEmpty && inboxListing?.isListed == true && waitingMail(in: inboxKey).isEmpty && inboxAccountsToSignIn.isEmpty)
        case .listing(let key):
            key == .allInboxes && (listings[key]?.threads ?? []).isEmpty && listings[key]?.isListed == true && waitingMail(in: key).isEmpty
        case .scheduled, .templates: false
        }
    }
}
