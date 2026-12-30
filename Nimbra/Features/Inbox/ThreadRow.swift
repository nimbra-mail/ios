import SwiftUI

/// The kit's Thread Row: avatar, who it names (`RowPeople`), count and label, time, then the subject on its
/// own line and two lines of the latest message (Subject=Own line), or the subject and the
/// start of the message side by side on one line (Subject=Beside), as Settings › Appearance
/// › Subject on its own line says. In a list of several accounts, its account and the time
/// are a line above the sender, and the message takes one line, so the row is as tall.
struct ThreadRow: View {
    let thread: MailThread
    @Environment(AppModel.self) private var app
    // MARK: Mailboxes
    /// The pill after the sender instead of the first label: "Draft" in Drafts. Nil keeps
    /// the label.
    var pill: (name: String, dot: Color)?
    /// The label whose own list this is: every row has it, so the pill shows the row's
    /// next label instead (or none), as Gmail does.
    var ownLabel: String?
    /// The time shown instead of the thread's (when a snooze or reminder comes back).
    var time: String?
    /// The avatar the row shows when it names no one (the account's, for a draft to no
    /// one yet).
    var placeholder: Person?
    /// In Drafts, a row that names no one says "Draft"; elsewhere "Unknown sender".
    var inDrafts = false
    /// Listed in Sent or Drafts: the account's own copies, which show the user's picture.
    var ownCopies = false
    /// A search result shows the mailbox it is in (`MailThread.place`) in the label's
    /// place, when that is not the inbox, as the Mac's search does.
    var showsPlace = false
    /// In a list beside the thread (iPad, Duo): the thread shown there; nil on the iPhone.
    @Environment(\.selectedThread) private var selectedThread
    /// While threads are being selected: whether this one is (`SelectingRow`); nil otherwise.
    @Environment(\.rowCheck) private var check
    /// A list of several accounts: the row says which is its own (Settings › Appearance ›
    /// Account names).
    @Environment(\.listsEveryAccount) private var listsEveryAccount
    @AppStorage(ListLook.accountNamesKey) private var accountNames = ListLook.accountNamesByDefault

    var body: some View {
        let account = namedAccount
        let drop: CGFloat = account == nil ? 0 : Self.avatarDrop
        HStack(alignment: .top, spacing: 12) {
            if let check {
                // Centred on the avatar beside it.
                SelectionCheck(isOn: check)
                    .padding(.top, drop + (Self.avatarSize - SelectionCheck.size) / 2)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            Group {
                if let people {
                    RowFaces(people: people, thread: thread, ownCopies: ownCopies, size: Self.avatarSize)
                } else if let sender = namedSender {
                    SenderAvatar(person: sender, authenticity: thread.authenticity, ownCopy: ownCopies, size: Self.avatarSize)
                } else if let placeholder {
                    AvatarView(person: placeholder, size: Self.avatarSize)
                }
            }
            .padding(.top, drop)
            VStack(alignment: .leading, spacing: 2) {
                if let account { RowAccountLine(account: account, time: shownTime) }
                // The pill is left out where the row is too narrow for it (a list beside
                // the thread on an iPhone Duo, a Split View half), rather than squeezed.
                ViewThatFits(in: .horizontal) {
                    header(showsPill: true, showsTime: account == nil)
                    header(showsPill: false, showsTime: account == nil)
                }
                if app.preferences.subjectOwnLine {
                    HStack(spacing: 6) {
                        subject
                        attachment
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    snippet.lineLimit(account == nil ? 2 : 1)
                } else {
                    HStack(spacing: 6) {
                        subject
                            // At most 200 pt, so the start of the message shows after it.
                            .frame(maxWidth: 200, alignment: .leading)
                            .fixedSize(horizontal: true, vertical: false)
                        attachment
                        snippet.lineLimit(1)
                    }
                }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 20)
        .padding(.vertical, 12)
        .background {
            if check == true || (selectedThread != nil && selectedThread == thread.id) {
                RoundedRectangle(cornerRadius: 16).fill(Color.surfaceSelected)
            }
        }
        .overlay(alignment: .topLeading) {
            if thread.isUnread {
                Circle()
                    .fill(Color.accent)
                    .frame(width: 7, height: 7)
                    .offset(x: 7, y: 29 + drop)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(thread.isUnread ? Text(LocalizedStringResource("thread-unread", defaultValue: "Unread", comment: "A list’s row: this one conversation is unread, for VoiceOver, and the short label of the swipe button that marks it so (singular, unlike the filter “Unread”).")) : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static let avatarSize: CGFloat = 40
    /// How much lower the avatar is under the account's line, to stay in the row's middle.
    private static let avatarDrop: CGFloat = 3

    /// The account the row names: in a list of several, unless names are off.
    private var namedAccount: Account? {
        accountNames && listsEveryAccount ? app.account(thread.id.account) : nil
    }

    private var shownTime: String {
        time ?? MailDate.short(thread.snoozedUntil ?? thread.date)
    }

    /// Picked while selecting, else the thread shown beside the list.
    private var isSelected: Bool {
        if let check { return check }
        return selectedThread.flatMap { $0 } == thread.id
    }

    /// The sender, the count, the pill and, unless the account's line has it, the time.
    private func header(showsPill: Bool, showsTime: Bool) -> some View {
        HStack(spacing: 6) {
            names
            if thread.messageCount > 1 {
                Text(thread.messageCount, format: .number)
                    .nimbraText(.caption)
                    .foregroundStyle(Color.textTertiary)
            }
            if !showsPill {
                if saysDraft { draftMark }
            } else if let pill, !(inDrafts && namedSender == nil && people == nil) {
                // A draft to no one already says "Draft" in place of the sender.
                LabelPill(name: pill.name, dot: pill.dot)
            } else if saysDraft {
                LabelPill(name: String(localized: "Draft"), icon: .draft)
            } else if showsPlace, let place = thread.place, place != .inbox, let title = place.title {
                LabelPill(name: String(localized: title), icon: place.icon)
            } else if let label = thread.labels.first(where: { $0 != ownLabel }) {
                LabelPill(name: label, dot: Color(engineHex: app.labelColor(named: label, in: thread.id.account)) ?? .accent)
            }
            Spacer(minLength: 4)
            if showsTime {
                Text(verbatim: shownTime)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
        }
    }

    /// Who the row names, and how many more there are.
    @ViewBuilder private var names: some View {
        let people = people
        let more = people?.more ?? 0
        let shown = people?.names(me: String(localized: "Me")) ?? senderName
        Text(verbatim: shown)
            .nimbraText(.sender)
            .foregroundStyle(Color.textPrimary)
            .lineLimit(1)
            .accessibilityLabel(more > 0 ? Text("\(shown) and \(more) more") : Text(verbatim: shown))
        if more > 0 {
            Text(verbatim: "+\(more)")
                .nimbraText(.caption)
                .foregroundStyle(Color.textTertiary)
                .fixedSize()
                .accessibilityHidden(true)
        }
    }

    /// The latest message is a draft waiting, said everywhere but in Drafts, where every row is.
    private var saysDraft: Bool {
        thread.isDraft && !inDrafts
    }

    /// The Draft pill's glyph alone, where the row is too narrow for it.
    private var draftMark: some View {
        Icon(.draft, size: 14)
            .foregroundStyle(Color.textTertiary)
            .accessibilityLabel(Text("Draft"))
    }

    private var subject: some View {
        Text(verbatim: thread.shownSubject)
            .nimbraText(.subheadMedium)
            .foregroundStyle(Color.textPrimary)
            .lineLimit(1)
    }

    /// The paperclip right after the subject, when the thread has files attached.
    @ViewBuilder private var attachment: some View {
        if thread.hasAttachments == true {
            AttachmentPill()
        }
    }

    /// In Drafts, a draft (always the user's own: the row names who it is to) shows only
    /// what was written, not the message it quotes.
    private var snippet: some View {
        Text(verbatim: inDrafts ? DraftPreview.ownPart(thread.snippet) : thread.snippet)
            .nimbraText(.subhead)
            .foregroundStyle(Color.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Everyone the row can name; nil for a row that does not know them.
    private var people: RowPeople? {
        RowPeople(thread, recipients: ownCopies, own: app.account(thread.id.account)?.addresses ?? [])
    }

    /// The sender, unless the row names no one (a draft to no one yet).
    private var namedSender: Person? {
        thread.namesSomeone ? thread.sender : nil
    }

    /// The sender's name, their address when the message has no name, else "Draft" or
    /// "Unknown sender".
    private var senderName: String {
        thread.shownSender(drafts: inDrafts)
    }
}
