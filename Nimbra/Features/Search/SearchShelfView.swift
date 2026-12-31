import NimbraCore
import SwiftUI

/// One shelf in full, the newest nearest the field, narrowed by what is typed there.
struct SearchShelfView: View {
    @Environment(AppModel.self) private var app
    let shelf: SearchShelf
    let words: String
    let opening: FoundFile.ID?
    let pick: (FoundPerson) -> Void
    /// From what was typed, as it is (From only).
    let pickTyped: () -> Void
    let openFile: (FoundFile) -> Void
    let openDraft: (MailThread) -> Void
    let openThread: (MailThread.ID) -> Void
    @ScaledMetric(relativeTo: .footnote) private var fileWidth: CGFloat = 96

    private var typed: String { words.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        switch shelf {
        case .people, .senders: people
        case .files: files
        case .drafts:
            let drafts = app.shownHub.drafts.filter { $0.matches(typed) }
            if drafts.isEmpty { nothing }
            ForEach(drafts.reversed()) { draft in
                Button { openDraft(draft) } label: {
                    ThreadRow(thread: draft, placeholder: app.account(draft.id.account)?.person, inDrafts: true, ownCopies: true)
                        .environment(\.listsEveryAccount, app.searchedAccounts.count > 1)
                }
                .buttonStyle(.plain)
            }
        case .read:
            let read = app.shownHub.read.filter { $0.thread.matches(typed) }
            if read.isEmpty { nothing }
            ForEach(read.reversed()) { SearchReadRow(read: $0, open: openThread) }
        }
    }

    @ViewBuilder private var files: some View {
        let files = app.shownHub.files.filter { $0.matches(typed) }
        if files.isEmpty {
            nothing
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: fileWidth), spacing: 12)], spacing: 16) {
                ForEach(files.reversed()) { file in
                    SearchFileButton(file: file, open: openFile, showMail: { openThread($0.thread) }) {
                        SearchFileCard(file: file, isOpening: opening == file.id)
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder private var people: some View {
        if shelf == .senders, !typed.isEmpty {
            Button(action: pickTyped) {
                HStack(spacing: 12) {
                    Icon(.search)
                        .foregroundStyle(Color.textTertiary)
                        .frame(width: 28)
                    Text("From \(typed)")
                        .nimbraText(.body)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        let shown = found
        if shown.isEmpty, shelf == .people { nothing }
        SearchPeople(
            people: shown.reversed(), typed: typed,
            hint: shelf == .senders ? Text("Mail from them") : Text("All mail exchanged with them"), pick: pick
        )
    }

    /// The people the mail is from most, and with something typed those the accounts know too.
    private var found: [FoundPerson] {
        let familiar = app.shownHub.people
        guard !typed.isEmpty else { return familiar }
        let near = familiar.filter { SearchHub.has(typed, in: [$0.name, $0.address]) }
        let known = Set(near.map(\.address))
        return near + app.people.filter { !known.contains($0.address) }
    }

    private var nothing: some View {
        SearchNothing(searched: typed)
    }
}
