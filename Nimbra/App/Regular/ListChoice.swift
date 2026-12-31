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
    /// The calendar, a page of its own over the mail: the bar's folders offer it, and the list
    /// under it stays where it was, so it is never the one shown.
    case calendar
}

extension AppModel {
    /// The threads a list column shows, in its order (the inbox as its filter lets through).
    func threads(in choice: ListChoice) -> [MailThread] {
        switch choice {
        case .inbox: inboxFilter.apply(inboxThreads)
        case .listing(let key): listings[key]?.threads ?? []
        case .scheduled, .templates, .calendar: []
        }
    }

    /// The mailbox a list column lists; none for the Scheduled list and the templates.
    func listingKey(_ choice: ListChoice) -> ListingKey? {
        switch choice {
        case .inbox: inboxKey
        case .listing(let key): key
        case .scheduled, .templates, .calendar: nil
        }
    }

    /// Whether the list, or a group in it, shows the conversation.
    func isShown(_ id: MailThread.ID, in choice: ListChoice) -> Bool {
        threads(in: choice).contains { $0.id == id } || foundCopies(of: id).keys.contains { $0.key == listingKey(choice) }
    }

    /// Where the thread column goes from `id`: in its open group, the group's; else those of
    /// the list with a row of their own, on either side of its row or its group's.
    func neighbours(of id: MailThread.ID, in choice: ListChoice) -> (previous: MailThread.ID?, next: MailThread.ID?) {
        guard let key = listingKey(choice) else { return (nil, nil) }
        var rows = entries(in: key, threads: threads(in: choice))
        if let ref = openGroup, ref.key == key {
            let members = members(of: ref.sender, in: key, previous: groupRows[ref] ?? [])
            // The one left goes on in the list.
            if members.count > 1, members.contains(where: { $0.id == id }) { rows = members.map(ListEntry.thread) }
        }
        guard let index = rows.firstIndex(where: { $0.threads.contains { $0.id == id } }) else { return (nil, nil) }
        return (
            rows[..<index].last { $0.threads.count == 1 }?.id,
            rows[(index + 1)...].first { $0.threads.count == 1 }?.id
        )
    }

    /// Whether the list has nothing to show yet: no threads, and its first page still coming.
    func isLoading(_ choice: ListChoice) -> Bool {
        switch choice {
        case .inbox: !isInEmptySpace && inboxThreads.isEmpty && inboxListing?.isListed != true
        case .listing(let key): (listings[key]?.threads ?? []).isEmpty && listings[key]?.isListed != true
        case .scheduled, .templates, .calendar: false
        }
    }

    /// Whether the list names accounts to sign in to in its mail's place (`SignInList`).
    func listsAccountsToSignIn(_ choice: ListChoice) -> Bool {
        switch choice {
        case .inbox: !inboxAccountsToSignIn.isEmpty
        case .listing(let key): !accountsToSignIn(for: key).isEmpty
        case .scheduled, .templates, .calendar: false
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
        case .scheduled, .templates, .calendar: false
        }
    }
}
