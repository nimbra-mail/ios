import Testing
@testable import Nimbra

struct MailboxNavigationTests {
    @Test func sidebarSelectionOpensTheSameMailboxInTheTabs() {
        let keys: [ListingKey] = [
            ListingKey(account: "g1", mailbox: .starred),
            ListingKey(account: "i1", mailbox: .done),
            ListingKey(account: "g1", mailbox: .label(id: "project")),
            .every(.starred), .allInboxes
        ]
        var navigation = MailboxNavigation()
        for key in keys {
            navigation.list = .listing(key)
            #expect(navigation.tab == .mailboxes)
            #expect(navigation.mailbox == key)
            #expect(navigation.list == .listing(key))
        }
    }

    @Test func theMailboxTabOpensTheSameListInTheSidebar() {
        var navigation = MailboxNavigation(tab: .mailboxes)
        let key = ListingKey(account: "g1", mailbox: .done)
        navigation.mailbox = key
        #expect(navigation.list == .listing(key))
        navigation.tab = .inbox
        #expect(navigation.list == .inbox)
        navigation.tab = .mailboxes
        #expect(navigation.list == .listing(key))
    }

    @Test func returningToInboxOrClosingAMailboxClearsTheSelection() {
        let key = ListingKey(account: "i1", mailbox: .sent)
        var navigation = MailboxNavigation(tab: .mailboxes, mailbox: key)
        navigation.list = .inbox
        #expect(navigation.tab == .inbox)
        #expect(navigation.mailbox == nil)
        navigation.list = .listing(key)
        navigation.mailbox = nil
        #expect(navigation.list == .inbox)
    }

    @Test func theTemplatesPageIsTheSameInTheTabsAndTheSidebar() {
        var navigation = MailboxNavigation(tab: .mailboxes)
        navigation.mailboxPath = [.templates]
        #expect(navigation.list == .templates)
        navigation.list = .listing(.allInboxes)
        #expect(!navigation.showsTemplates)
        navigation.list = .templates
        #expect(navigation.tab == .mailboxes)
        #expect(navigation.mailboxPath == [.templates])
        navigation.list = .inbox
        #expect(navigation.mailboxPath.isEmpty)
    }

    @Test func inboxReaderFollowsTheSameThreadBetweenStackAndSplitLayout() {
        let first = MailThread.ID(account: "g1", thread: "first")
        let second = MailThread.ID(account: "g1", thread: "second")
        var navigation = MailboxNavigation()

        navigation.inboxPath = [second]
        #expect(navigation.readerThread == second)
        navigation.readerThread = first
        #expect(navigation.inboxPath == [first])
        navigation.inboxPath.removeAll()
        #expect(navigation.readerThread == nil)
    }

    @Test func mailboxReaderKeepsBothTheMailboxAndTheOpenThread() {
        let key = ListingKey(account: "g1", mailbox: .starred)
        let first = MailThread.ID(account: "g1", thread: "first")
        let second = MailThread.ID(account: "g1", thread: "second")
        var navigation = MailboxNavigation(tab: .mailboxes, mailbox: key)

        navigation.mailboxPath.append(.thread(second))
        #expect(navigation.readerThread == second)
        #expect(navigation.list == .listing(key))
        navigation.readerThread = first
        #expect(navigation.mailboxPath == [.mailbox(key), .thread(first)])
        #expect(navigation.mailboxThreadPath == [first])
        navigation.mailboxThreadPath.removeAll()
        #expect(navigation.mailboxPath == [.mailbox(key)])
        #expect(navigation.readerThread == nil)
    }

    @Test func switchingTabsPreservesTheirOwnReadersButChoosingANewMailboxClearsItsReader() {
        let inboxThread = MailThread.ID(account: "g1", thread: "same-id")
        let mailboxThread = MailThread.ID(account: "i1", thread: "same-id")
        let key = ListingKey(account: "i1", mailbox: .starred)
        let another = ListingKey(account: "i1", mailbox: .done)
        var navigation = MailboxNavigation(mailbox: key)
        navigation.inboxPath = [inboxThread]
        navigation.mailboxThreadPath = [mailboxThread]

        navigation.tab = .mailboxes
        #expect(navigation.readerThread == mailboxThread)
        navigation.tab = .inbox
        #expect(navigation.readerThread == inboxThread)
        navigation.list = .listing(another)
        #expect(navigation.mailbox == another)
        #expect(navigation.readerThread == nil)
        navigation.readerThread = mailboxThread
        navigation.list = .inbox
        #expect(navigation.readerThread == nil)
        #expect(navigation.mailbox == nil)
    }

    @Test func aGroupBesideTheThreadGoesWithItsList() {
        let done = ListingKey(account: "g1", mailbox: .done)
        let trash = ListingKey(account: "g1", mailbox: .trash)
        let group = SenderGroupRef(key: done, sender: "news@shop.example.com")
        let thread = MailThread.ID(account: "g1", thread: "t1")
        var navigation = MailboxNavigation()
        navigation.list = .listing(done)
        navigation.listGroup = group
        navigation.readerThread = thread
        // Picking a thread keeps the group open under it.
        #expect(navigation.listGroup == group)
        #expect(navigation.readerThread == thread)
        navigation.list = .listing(trash)
        #expect(navigation.listGroup == nil)
        #expect(navigation.mailboxPath == [.mailbox(trash)])

        navigation.list = .inbox
        let inInbox = SenderGroupRef(key: ListingKey(account: "g1", mailbox: .inbox), sender: "news@shop.example.com")
        navigation.listGroup = inInbox
        #expect(navigation.inboxGroup == inInbox)
        navigation.list = .listing(trash)
        #expect(navigation.inboxGroup == nil)
    }

    @Test func theScheduledListFollowsBetweenTheTabsAndTheSidebar() {
        let scheduled = ScheduledList(account: "g1")
        let key = ListingKey(account: "g1", mailbox: .sent)
        var navigation = MailboxNavigation(tab: .mailboxes)
        navigation.mailboxPath = [.scheduled(scheduled)]
        #expect(navigation.list == .scheduled(scheduled))
        #expect(navigation.mailbox == nil)
        #expect(navigation.readerThread == nil)

        navigation.list = .listing(key)
        #expect(navigation.mailbox == key)
        #expect(navigation.scheduled == nil)
        navigation.list = .scheduled(.every)
        #expect(navigation.tab == .mailboxes)
        #expect(navigation.mailboxPath == [.scheduled(.every)])
        // Nothing opens beside it: a notification's thread is the Inbox's.
        navigation.readerThread = nil
        #expect(navigation.list == .scheduled(.every))
        navigation.readerThread = MailThread.ID(account: "g1", thread: "first")
        #expect(navigation.tab == .inbox)
        navigation.list = .inbox
        #expect(navigation.scheduled == nil)
    }

    @Test func unopenedMailboxesTabDoesNotBorrowTheHiddenInboxReader() {
        let thread = MailThread.ID(account: "g1", thread: "first")
        var navigation = MailboxNavigation(tab: .mailboxes, inboxThread: thread)
        #expect(navigation.list == .inbox)
        #expect(navigation.readerThread == nil)
        navigation.readerThread = nil
        #expect(navigation.inboxThread == thread)
        navigation.readerThread = thread
        #expect(navigation.tab == .inbox)
        #expect(navigation.readerThread == thread)
    }

    @Test func gatekeeperStaysUnderItsMailBetweenTheLayouts() {
        let thread = MailThread.ID(account: "g1", thread: "first")
        var navigation = MailboxNavigation()
        navigation.inboxPages = [.gatekeeper, .thread(thread)]
        #expect(navigation.showsGatekeeper)
        #expect(navigation.readerThread == thread)
        // Beside the list, the answered mail closes and the list stays.
        navigation.readerThread = nil
        #expect(navigation.inboxPages == [.gatekeeper])
        navigation.showsGatekeeper = false
        #expect(navigation.inboxPages.isEmpty)

        navigation.list = .listing(.allInboxes)
        navigation.showsGatekeeper = true
        navigation.readerThread = thread
        #expect(navigation.mailboxPath == [.mailbox(.allInboxes), .gatekeeper, .thread(thread)])
        // The same pages where the mailbox's list has a stack of its own (the Duo).
        #expect(navigation.mailboxPages == [.gatekeeper, .thread(thread)])
        navigation.mailboxPages = [.gatekeeper]
        #expect(navigation.showsGatekeeper)
        #expect(navigation.readerThread == nil)
        navigation.mailboxPages = []
        #expect(navigation.mailboxPath == [.mailbox(.allInboxes)])
        navigation.showsGatekeeper = true
        navigation.list = .inbox
        #expect(!navigation.showsGatekeeper)
    }
}
