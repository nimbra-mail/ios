import NimbraCore
import SwiftUI

/// Search before anything is typed: a shelf for each sort of thing at hand, the nearest to
/// the thumb last. Always in the same order, so each keeps its place; one with nothing in it
/// is left out. The mail read last takes the height the others leave, so nothing is empty
/// over them.
struct SearchHubView: View {
    @Environment(AppModel.self) private var app
    /// The height to fill, without the keyboard.
    let room: CGFloat
    let opening: FoundFile.ID?
    let see: (SearchShelf) -> Void
    let pick: (FoundPerson) -> Void
    let openFile: (FoundFile) -> Void
    let openDraft: (MailThread) -> Void
    let openThread: (MailThread.ID) -> Void
    @ScaledMetric(relativeTo: .footnote) private var fileWidth: CGFloat = 96

    /// What the shelves under the mail read last take, and one of its rows.
    @State private var othersHeight: CGFloat = 0
    @State private var rowHeight: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var headingHeight: CGFloat = 30
    private let gap: CGFloat = 18

    /// How many rows of the mail read last fit over the others.
    private var readRows: Int {
        guard room > 0, rowHeight > 0 else { return 2 }
        return max(2, Int((room - othersHeight - gap - headingHeight) / rowHeight))
    }

    var body: some View {
        let hub = app.shownHub
        VStack(alignment: .leading, spacing: gap) {
            if !hub.read.isEmpty {
                shelf(.read, hasMore: hub.read.count > readRows) {
                    VStack(spacing: 0) {
                        ForEach(hub.read.prefix(readRows)) { read in
                            SearchReadRow(read: read, open: openThread)
                                .onGeometryChange(for: CGFloat.self, of: \.size.height) { rowHeight = $0 }
                        }
                    }
                }
            }
            others
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { othersHeight = $0 }
        }
    }

    private var others: some View {
        let hub = app.shownHub
        return VStack(alignment: .leading, spacing: gap) {
            if !hub.drafts.isEmpty {
                shelf(.drafts, hasMore: hub.drafts.count > 1) {
                    row(spacing: 10) {
                        ForEach(hub.drafts.prefix(8)) { draft in
                            Button { openDraft(draft) } label: { SearchDraftCard(draft: draft) }
                                .buttonStyle(.plain)
                                .accessibilityHint(Text("Opens the draft"))
                        }
                    }
                }
            }
            if !hub.files.isEmpty {
                shelf(.files, hasMore: hub.files.count > 3) {
                    row(spacing: 10) {
                        ForEach(hub.files.prefix(12)) { file in
                            SearchFileButton(file: file, open: openFile, showMail: { openThread($0.thread) }) {
                                SearchFileCard(file: file, isOpening: opening == file.id)
                                    .frame(width: fileWidth)
                            }
                        }
                    }
                }
            }
            if !hub.people.isEmpty {
                shelf(.people, hasMore: hub.people.count > 4) {
                    SearchFaces(people: Array(hub.people.prefix(10)), pick: pick)
                }
            }
        }
    }

    private func shelf(_ shelf: SearchShelf, hasMore: Bool, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(shelf.title)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if hasMore {
                    Button { see(shelf) } label: {
                        Text("See all")
                            .nimbraText(.subheadMedium)
                            .foregroundStyle(Color.accent)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -12)
                    .accessibilityLabel(Text("See all"))
                    .accessibilityValue(Text(shelf.title))
                }
            }
            .padding(.horizontal, 20)
            content()
        }
    }

    private func row(spacing: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: spacing) { content() }
                .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

/// A draft to finish: its subject and how it starts.
struct SearchDraftCard: View {
    let draft: MailThread
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 220

    var body: some View {
        HStack(spacing: 10) {
            Icon(.draft, size: 20)
                .foregroundStyle(Color.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: draft.shownSubject)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                Text(verbatim: draft.snippet.isEmpty ? draft.shownSender(drafts: true) : draft.snippet)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textSecondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(width: width)
        .background(Color.surfaceHover, in: .rect(cornerRadius: 17))
        .contentShape(.rect(cornerRadius: 17))
        .accessibilityElement(children: .combine)
    }
}

/// A mail read before: who it is from, its subject and when it was opened.
struct SearchReadRow: View {
    let read: ReadThread
    let open: (MailThread.ID) -> Void

    var body: some View {
        Button { open(read.id) } label: {
            HStack(spacing: 12) {
                if let sender = read.thread.sender, read.thread.namesSomeone {
                    SenderAvatar(person: sender, authenticity: read.thread.authenticity, size: 40)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 8) {
                        Text(verbatim: read.thread.shownSender(drafts: false))
                            .nimbraText(.sender)
                            .foregroundStyle(Color.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(verbatim: MailDate.short(read.at))
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                    }
                    Text(verbatim: read.thread.shownSubject)
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
