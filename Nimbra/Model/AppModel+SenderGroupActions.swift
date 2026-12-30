import Foundation
import NimbraCore

/// What a group's menu does: the actions of a selection, on the conversations known when
/// one is chosen.
extension AppModel {
    func askGroup(_ kind: GroupAsk.Kind, _ ref: SenderGroupRef, _ threads: [MailThread]) {
        groupAsk = GroupAsk(
            kind: kind, ref: ref, ids: threads.map(\.id),
            starred: threads.count(where: \.isStarred), more: hasOlderMail(ref)
        )
    }

    /// Those of `ids` the group's list still has.
    private func stillIn(_ ref: SenderGroupRef, _ ids: [MailThread.ID]) -> [MailThread.ID] {
        var listed = Set((listings[ref.key]?.threads ?? []).map(\.id))
        for (other, search) in groupSearches where other.key == ref.key { listed.formUnion(search.found.map(\.id)) }
        return ids.filter(listed.contains)
    }

    /// Does what was asked about. Delete forever may need Google's full access first:
    /// `groupNeedsAccess` then asks, and runs it again.
    func confirmGroup(_ ask: GroupAsk) async {
        let ids = stillIn(ask.ref, ask.ids)
        guard !ids.isEmpty else { return }
        switch ask.kind {
        case .done: await runBulk(.apply(.done), on: ids)
        case .trash: await runBulk(.apply(.trash), on: ids)
        case .deleteForever:
            let generation = spaceGeneration
            // Another Space by now, or other accounts in it: not asked there.
            if await deleteForever(ids) == .needsFullAccess, generation == spaceGeneration { groupNeedsAccess = ask }
        }
    }

    /// Labels and folders are an account's own, and Trash and Spam are left by other ways.
    func canMoveGroup(_ ref: SenderGroupRef, _ threads: [MailThread]) -> Bool {
        let mailbox = ref.key.mailbox
        return mailbox != .trash && mailbox != .spam && Set(threads.map(\.id.account)).count == 1
    }

    /// Whom to ask for full access: the Gmail account of what is still to delete (another
    /// kind of account needs none).
    func groupAccessAccount(_ ask: GroupAsk) -> Account.ID? {
        stillIn(ask.ref, ask.ids).lazy.map(\.account).first { self.account($0)?.kind == .gmail }
    }

    /// Asks Google for the full access Delete forever needs, then deletes what was asked about.
    func allowGroupDelete(_ ask: GroupAsk, authenticate: WebAuthenticator) async {
        groupSigningIn = ask.ref
        defer { groupSigningIn = nil }
        guard let account = groupAccessAccount(ask), await grantFullAccess(to: account, authenticate: authenticate) else { return }
        await confirmGroup(ask)
    }

    func moveGroup(_ ref: SenderGroupRef, _ threads: [MailThread]) {
        groupLabellingRef = ref
        groupLabelling = LabelRequest(threads: threads.map(\.id), mode: .move)
    }

    /// Only the unread ones, so that Undo leaves the read ones read.
    func markGroupRead(_ threads: [MailThread]) async {
        await runBulk(.apply(.markRead), on: threads.filter(\.isUnread).map(\.id))
    }
}
