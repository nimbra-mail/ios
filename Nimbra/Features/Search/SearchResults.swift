import NimbraCore
import SwiftUI

/// What a search found, from the field up: the people it is from, the files, then the mail,
/// newest first, more as the list is scrolled up.
struct SearchResults: View {
    @Environment(AppModel.self) private var app
    let query: String
    @Binding var filters: SearchFilters
    /// Every account has answered this search.
    let isAnswered: Bool
    let opening: FoundFile.ID?
    let pick: (FoundPerson) -> Void
    let openFile: (FoundFile) -> Void
    let openThread: (MailThread.ID) -> Void
    let retry: () -> Void
    @Binding var openRow: String?
    @Binding var snoozing: MailThread.ID?
    @Binding var deleting: MailThread.ID?

    var body: some View {
        status
        ForEach(app.searchResults.reversed()) { thread in
            SearchResultRow(thread: thread, openRow: $openRow, snoozing: $snoozing, deleting: $deleting)
        }
        if !app.searchFailed.isEmpty {
            SearchMissed(retry: retry)
                .padding(.bottom, 8)
        }
        if !files.isEmpty { fileRow }
        if !faces.isEmpty {
            SearchFaces(people: faces, counts: counts, hint: Text("Mail from them"), size: 46, pick: choose)
                .padding(.top, 8)
        }
    }

    // MARK: People

    /// Everyone the results are from, by address, with how many: not the user.
    private var senders: [(person: FoundPerson, count: Int)] {
        var counts: [String: (person: FoundPerson, count: Int)] = [:]
        for thread in app.searchResults {
            guard let sender = thread.sender, !sender.email.isEmpty, !app.isOwnAddress(sender.email) else { continue }
            let key = sender.email.lowercased()
            let known = counts[key]
            counts[key] = (
                known?.person ?? FoundPerson(name: sender.name, address: sender.email, organization: "", saved: false),
                (known?.count ?? 0) + 1
            )
        }
        return counts.values.sorted { ($0.count, $1.person.address) > ($1.count, $0.person.address) }
    }

    /// The people called what is typed, then those the results are from. None once someone is
    /// chosen, or when a single sender would change nothing.
    private var faces: [FoundPerson] {
        guard filters.who == nil else { return [] }
        let named = Set(app.people.map { $0.address.lowercased() })
        let others = senders.map(\.person).filter { !named.contains($0.address.lowercased()) }
        let all = app.people + others
        return app.people.isEmpty && all.count < 2 ? [] : Array(all.prefix(10))
    }

    /// How many are from each, once all the results are known.
    private var counts: [String: Int] {
        guard isAnswered, SearchWords.asksServer(query, filters: filters), !app.isFinding,
              app.searchNextPages.isEmpty else { return [:] }
        return Dictionary(senders.map { ($0.person.address.lowercased(), $0.count) }, uniquingKeysWith: { first, _ in first })
    }

    /// Someone called what is typed: all the mail with them, in place of it. Else the results
    /// from them alone.
    private func choose(_ person: FoundPerson) {
        if app.people.contains(where: { $0.address == person.address }) {
            pick(person)
        } else {
            filters.who = .from(person.address, name: person.name)
        }
    }

    // MARK: Files

    private var files: [FoundFile] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard words.count >= 2 || filters.who != nil, !words.contains(":") else { return [] }
        let start = filters.age.map { Date.now.addingTimeInterval(-Double($0.days) * 86_400) } ?? .distantPast
        return Array(app.shownHub.files.lazy.filter { file in
            guard file.matches(words), file.date >= start else { return false }
            if filters.isUnread, app.thread(file.thread)?.isUnread != true { return false }
            guard let who = filters.who else { return true }
            return file.from.email.localizedStandardContains(who.address) || file.from.name.localizedStandardContains(who.address)
        }.prefix(8))
    }

    private var fileRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(files) { file in
                    SearchFileButton(file: file, open: openFile, showMail: { openThread($0.thread) }) {
                        HStack(spacing: 8) {
                            ZStack {
                                Icon(file.isImage ? .image : .file, size: 18)
                                    .foregroundStyle(file.isImage ? Color.accentSky : Color.accentRose)
                                    .opacity(opening == file.id ? 0 : 1)
                                if opening == file.id { ProgressView().controlSize(.small) }
                            }
                            Text(verbatim: file.attachment.name)
                                .nimbraText(.subheadMedium)
                                .foregroundStyle(Color.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 200)
                                .fixedSize()
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.borderSubtle))
                        .contentShape(.rect(cornerRadius: 14))
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .padding(.top, 8)
    }

    // MARK: Where the search is

    /// Over the oldest result: more to come, what is missing to search, or nothing found.
    @ViewBuilder private var status: some View {
        let asksServer = SearchWords.asksServer(query, filters: filters)
        if app.isFinding || (!isAnswered && asksServer) {
            HStack(spacing: 8) {
                ProgressView()
                Text(isGmailOnly ? "Searching Gmail" : "Searching")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else if !app.searchNextPages.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .task { await app.findMore(query, filters: filters) }
        } else if SearchWords.awaitsValue(query) {
            hint("Type a name, an address or a word after the colon.")
        } else if !asksServer {
            hint("Type one more letter to search all your mail.")
        } else if app.searchResults.isEmpty, app.searchFailed.isEmpty {
            SearchNothing(
                searched: RecentSearch(words: query, filters: filters).title,
                searchAnywhere: filters.anywhere || SearchAnywhere.isIn(query) ? nil : { filters.anywhere = true },
                searchEveryAccount: app.searchedAccounts.count == 1 && app.spaceAccounts.count > 1 ? { app.pickSearchAccount(nil) } : nil
            )
        }
    }

    private var isGmailOnly: Bool {
        app.searchedAccounts.allSatisfy { app.account($0)?.kind == .gmail }
    }

    private func hint(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .nimbraText(.subhead)
            .foregroundStyle(Color.textTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 40)
            .padding(.vertical, 16)
    }
}
