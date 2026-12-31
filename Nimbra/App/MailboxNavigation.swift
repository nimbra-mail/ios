/// The mailbox and reader shown by the signed-in window, shared by its adaptive layouts.
nonisolated struct MailboxNavigation {
    enum MailboxPage: Hashable, Sendable {
        case mailbox(ListingKey)
        case scheduled(ScheduledList)
        case thread(MailThread.ID)
        /// Who waits for an answer in the inbox under it (`GatekeeperView`).
        case gatekeeper
        /// The mail templates (`TemplatesView`), every account's.
        case templates
        /// The conversations of a group, over the list it is in (`SenderGroupView`).
        case senderGroup(SenderGroupRef)
    }

    var tab: AppTab = .inbox
    var inboxPath: [MailThread.ID] = []
    var mailboxPath: [MailboxPage] = []
    /// Gatekeeper is open over the Inbox, under the thread if there is one.
    var showsInboxGatekeeper = false
    /// The group open over the Inbox, under the thread if there is one.
    var inboxGroup: SenderGroupRef?

    init(tab: AppTab = .inbox, mailbox: ListingKey? = nil, inboxThread: MailThread.ID? = nil) {
        self.tab = tab
        self.mailbox = mailbox
        self.inboxThread = inboxThread
    }

    /// The mailbox opened from Mailboxes, also while the Inbox tab is shown.
    var mailbox: ListingKey? {
        get {
            mailboxPath.firstMailbox
        }
        set {
            if newValue != mailbox || (newValue == nil && (scheduled != nil || showsTemplates)) { mailboxPath = newValue.map { [.mailbox($0)] } ?? [] }
        }
    }

    /// The Scheduled list, opened from Mailboxes as a mailbox is.
    var scheduled: ScheduledList? {
        guard case .scheduled(let list) = mailboxPath.first else { return nil }
        return list
    }

    /// The Templates page is open, from Mailboxes as a mailbox is.
    var showsTemplates: Bool { mailboxPath.first == .templates }

    /// The conversation stack in the mailbox shown beside Mailboxes on the Duo.
    var mailboxThreadPath: [MailThread.ID] {
        get {
            mailboxPath.compactMap { page in
                guard case .thread(let id) = page else { return nil }
                return id
            }
        }
        set {
            guard let mailbox else { return }
            let under = mailboxPath.dropFirst().filter { page in
                if case .thread = page { false } else { true }
            }
            mailboxPath = [.mailbox(mailbox)] + under + newValue.map(MailboxPage.thread)
        }
    }

    /// What is open over the mailbox shown beside Mailboxes on the Duo: Gatekeeper when it is
    /// open, then the threads.
    var mailboxPages: [MailboxPage] {
        get { mailbox == nil ? [] : Array(mailboxPath.dropFirst()) }
        set {
            guard let mailbox else { return }
            mailboxPath = [.mailbox(mailbox)] + newValue
        }
    }

    /// The Inbox's stack: Gatekeeper when it is open, then the threads.
    var inboxPages: [MailboxPage] {
        get {
            (showsInboxGatekeeper ? [.gatekeeper] : []) + (inboxGroup.map { [.senderGroup($0)] } ?? [])
                + inboxPath.map(MailboxPage.thread)
        }
        set {
            showsInboxGatekeeper = newValue.contains(.gatekeeper)
            inboxGroup = newValue.lazy.compactMap { page in
                if case .senderGroup(let ref) = page { ref } else { nil }
            }.first
            inboxPath = newValue.compactMap { page in
                guard case .thread(let id) = page else { return nil }
                return id
            }
        }
    }

    /// The Inbox lists `key` now: a group left open in another inbox goes.
    mutating func leaveInboxGroup(for key: ListingKey?) {
        if let group = inboxGroup, group.key != key { inboxGroup = nil }
    }

    /// Gatekeeper is open over the list shown, where the thread is beside it.
    var showsGatekeeper: Bool {
        get {
            switch list {
            case .inbox: showsInboxGatekeeper
            case .listing: mailboxPath.contains(.gatekeeper)
            case .scheduled, .templates, .calendar: false
            }
        }
        set {
            guard newValue != showsGatekeeper else { return }
            switch list {
            case .inbox: showsInboxGatekeeper = newValue
            case .listing(let key): mailboxPath = [.mailbox(key)] + (newValue ? [.gatekeeper] : []) + mailboxThreadPath.map(MailboxPage.thread)
            case .scheduled, .templates, .calendar: break
            }
        }
    }

    /// The group open over the list shown, where the thread is beside it.
    var listGroup: SenderGroupRef? {
        get {
            switch list {
            case .inbox: inboxGroup
            case .listing: mailboxPath.lazy.compactMap { page in
                if case .senderGroup(let ref) = page { ref } else { nil }
            }.first
            case .scheduled, .templates, .calendar: nil
            }
        }
        set {
            guard newValue != listGroup else { return }
            switch list {
            case .inbox: inboxGroup = newValue
            case .listing(let key):
                let under: [MailboxPage] = mailboxPath.contains(.gatekeeper) ? [.gatekeeper] : []
                mailboxPath = [.mailbox(key)] + under + (newValue.map { [.senderGroup($0)] } ?? []) + mailboxThreadPath.map(MailboxPage.thread)
            case .scheduled, .templates, .calendar: break
            }
        }
    }

    var inboxThread: MailThread.ID? {
        get { inboxPath.last }
        set { inboxPath = newValue.map { [$0] } ?? [] }
    }

    /// The thread picked in the regular split layout, and the corresponding stack's reader.
    var readerThread: MailThread.ID? {
        get {
            switch tab {
            case .inbox: inboxThread
            case .mailboxes: mailboxThreadPath.last
            }
        }
        set {
            switch list {
            case .inbox:
                if tab == .inbox || newValue != nil {
                    tab = .inbox
                    inboxThread = newValue
                }
            case .listing:
                mailboxThreadPath = newValue.map { [$0] } ?? []
            case .scheduled, .templates, .calendar:
                // Their messages open in Compose: a thread shown (a notification's) is the Inbox's.
                if newValue != nil {
                    tab = .inbox
                    inboxThread = newValue
                }
            }
        }
    }

    /// The sidebar's list, and the corresponding tab and mailbox at narrower widths.
    var list: ListChoice {
        get {
            if tab == .mailboxes, let mailbox { return .listing(mailbox) }
            if tab == .mailboxes, let scheduled { return .scheduled(scheduled) }
            if tab == .mailboxes, showsTemplates { return .templates }
            return .inbox
        }
        set {
            let changed = list != newValue
            switch newValue {
            case .inbox:
                tab = .inbox
                mailbox = nil
            case .listing(let key):
                tab = .mailboxes
                mailbox = key
            case .scheduled(let scheduled):
                tab = .mailboxes
                if self.scheduled != scheduled { mailboxPath = [.scheduled(scheduled)] }
            case .templates:
                tab = .mailboxes
                if !showsTemplates { mailboxPath = [.templates] }
            // A page of its own over the list (`AppModel.openCalendar`), which stays.
            case .calendar: return
            }
            if changed {
                readerThread = nil
                showsInboxGatekeeper = false
                inboxGroup = nil
            }
        }
    }
}

extension [MailboxNavigation.MailboxPage] {
    /// The mailbox whose list the stack starts with.
    nonisolated var firstMailbox: ListingKey? {
        guard case .mailbox(let key) = first else { return nil }
        return key
    }
}
