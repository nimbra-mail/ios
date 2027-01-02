import Foundation
import NimbraCore
import UIKit

// Links to an email (`nimbra://message/…`), as the Mac's. A link names an email by its
// Message-ID and nothing else. Whoever made it is not trusted: the engine reads it
// (`parseMessageLink`), and all it ever does is show the person their own mail.

extension AppModel {
    /// Whether an address is one of Nimbra's own links, read by this version or not.
    nonisolated static func isMessageLink(_ url: URL) -> Bool {
        isNimbraLink(text: url.absoluteString)
    }

    /// Opens a link another app or a widget handed over: one of Nimbra's own, or a `mailto:`
    /// one. One that started the app waits for its accounts to be listed.
    func openLink(_ url: URL) {
        guard phase != .launching else {
            waitingLink = url
            return
        }
        waitingLink = nil
        guard !Self.isMessageLink(url) else {
            openNimbraLink(url)
            return
        }
        guard openMailto(url) else { return }
        // Their sheets would keep the new message from showing.
        isSearching = false
        showsSettings = false
    }

    /// Opens one of Nimbra's own links: a widget's (`openWidgetLink`), else an email's.
    func openNimbraLink(_ link: URL) {
        if WidgetLink(link) != nil { openWidgetLink(link) } else { openMessageLink(link) }
    }

    /// Opens the conversation of the email `link` names, from another app or a message:
    /// looked for in every account that is on. Says so when none has it, and when the link
    /// is not one this version reads (a newer Nimbra's). A second link takes over from one
    /// still being looked for; one that started the app waits for it to be open.
    func openMessageLink(_ link: URL) {
        openingLink?.cancel()
        openingLink = nil
        guard phase != .launching else {
            waitingLink = link
            return
        }
        waitingLink = nil
        guard phase == .signedIn else { return }
        openingLink = Task { await findLinked(link) }
    }

    /// The link that started the app, now that its accounts are listed.
    func openWaitingLink() {
        guard let link = waitingLink else { return }
        openLink(link)
    }

    private func findLinked(_ link: URL) async {
        guard let messageID = parseMessageLink(link: link.absoluteString) else {
            sayAboutLink(String(localized: "Nimbra can’t open that link."))
            return
        }
        guard let host else { return }
        let found: LinkedMessage?
        do throws(MailError) {
            found = try await host.call { try $0.findLinkedMessage(messageId: messageID) }
        } catch {
            guard !Task.isCancelled else { return }
            handle(error, account: nil, report: true)
            sayIfOffline()
            return
        }
        guard !Task.isCancelled else { return }
        guard let found, accounts.contains(where: { $0.id == found.accountId }) else {
            // Offline, no account could be asked: that is not the same as not having it.
            if !sayIfOffline() { sayAboutLink(String(localized: "Nimbra couldn’t find that email in your accounts.")) }
            return
        }
        await openLinked(MailThread.ID(account: found.accountId, thread: found.threadId))
    }

    /// Shows a linked thread as a tapped notification's is shown, its row read first when it
    /// is not listed.
    func openLinked(_ id: MailThread.ID) async {
        if thread(id) == nil {
            let row = await engine(for: id.account, report: true) { try $0.threadSummary(accountId: id.account, threadId: id.thread) }
            guard !Task.isCancelled else { return }
            guard let row else {
                sayIfOffline()
                return
            }
            opened[id] = MailThread(row: row, account: id.account, labelNames: labelNames(id.account))
        }
        // An account in another Space: that Space is shown first, so the thread opens among
        // its own.
        await showSpace(of: id.account)
        guard !Task.isCancelled else { return }
        // They cover the inbox, where it opens.
        isSearching = false
        showsSettings = false
        notifiedThread = NotifiedThread(id: id)
    }

    /// The person asked for something here, so being offline is said, not only shown.
    /// Whether it is.
    @discardableResult
    private func sayIfOffline() -> Bool {
        guard isOffline || !hasNetwork else { return false }
        alert = .offline
        return true
    }

    /// Settings cover the toasts and show the alerts, so there it is one.
    private func sayAboutLink(_ words: String) {
        if showsSettings {
            alert = .invalid(words)
        } else {
            show(Toast(icon: .alert, text: words, duration: Toast.telling))
        }
    }

    // MARK: Copying

    /// The link to a thread's latest email: from what is open or kept, else read from the
    /// server. Nil when it cannot be read (the alert says why) or has no Message-ID.
    func messageLink(to id: MailThread.ID) async -> String? {
        var messages = opened[id].map { $0.messages.map(\.id) } ?? []
        if messages.isEmpty {
            let read = await engine(for: id.account, report: true) { engine in
                try engine.thread(of: id).messages.map(\.messageId)
            }
            guard let read else {
                sayIfOffline()
                return nil
            }
            messages = read
        }
        return messages.reversed().lazy.compactMap { NimbraCore.messageLink(messageId: $0) }.first
    }

    /// Copy Nimbra link, in a thread's or a row's menu.
    func copyMessageLink(to id: MailThread.ID) async {
        guard let link = await messageLink(to: id) else { return }
        copyLink(link)
    }

    func copyLink(_ link: String) {
        UIPasteboard.general.string = link
        show(Toast(icon: .copy, text: String(localized: "Link copied")))
    }
}
