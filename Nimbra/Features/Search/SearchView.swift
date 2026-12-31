import NimbraCore
import SwiftUI

/// Search, as the Mac's finder: the account shown (every one of the Space from All inboxes),
/// the people the accounts know and the threads the device has listed at once, then the
/// server's (Gmail's search words) merged in, more as the list scrolls. Picking a person searches their mail. The field's clear
/// button empties it; with nothing typed, the search tips (Gmail's search words, which the
/// engine also understands for an account with its own servers). Trash and Spam are left
/// out unless their switch is on (`in:anywhere`). Find related opens it with its search
/// (`AppModel.searchRequest`).
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// Debug builds can open with something typed: `-SearchQuery mi`.
    @State private var query = DemoLaunch.string("SearchQuery") ?? ""
    /// An opened thread's subject over the bar (`BarSubjectRow`).
    @State private var barSubject = BarSubject()
    /// Trash and Spam are searched too (the Mac's switch of that name). Debug builds can
    /// open with it on: `-SearchAnywhere YES`.
    @State private var anywhere = DemoLaunch.bool("SearchAnywhere")
    /// The results' threads opened, so a Find related search from one comes back to its list.
    @State private var path: [MailThread.ID] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if app.spaceAccounts.count > 1 {
                        SearchScopes()
                            .padding(.top, 4)
                            .padding(.bottom, 8)
                    }
                    anywhereSwitch
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        tips
                    } else {
                        results
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color.bgList)
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search mail"))
            .navigationDestination(for: MailThread.ID.self) { ThreadReader(id: $0, source: .search) }
            .task(id: Asked(query: query, anywhere: anywhere, accounts: app.searchedAccounts)) {
                // The device's matches and people at once; the server once typing pauses.
                // An empty Space has no account to search: it finds nothing.
                let accounts = app.searchedAccounts
                guard !accounts.isEmpty else {
                    app.people = []
                    await app.find(query, anywhere: anywhere)
                    return
                }
                app.searchResults = app.localMatches(query, in: accounts)
                await app.findPeople(query)
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                await app.find(query, anywhere: anywhere)
            }
            .onChange(of: app.searchRequest, initial: true) { _, request in
                guard let request else { return }
                // Find related: its search, on the list of results.
                query = request.query
                path = []
                app.searchRequest = nil
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .environment(\.barSubject, barSubject)
        .overlay(alignment: .top) { BarSubjectRow(bar: barSubject) }
        // On the whole of Search: a result opened over the list keeps the accounts picked.
        .onDisappear { app.forgetSearchAccount() }
    }

    @ViewBuilder
    private var results: some View {
        if !app.people.isEmpty {
            overline("PEOPLE")
            SearchPeople(people: app.people, typed: query, pick: pick)
        }
        if !app.searchResults.isEmpty {
            overline("CONVERSATIONS")
            ForEach(app.searchResults) { thread in
                NavigationLink(value: thread.id) {
                    ThreadRow(thread: thread, showsPlace: true)
                        .environment(\.listsEveryAccount, app.searchedAccounts.count > 1)
                }
                .buttonStyle(.plain)
            }
        }
        if app.isFinding {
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
                .task { await app.findMore(query, anywhere: anywhere) }
        } else if app.searchResults.isEmpty, app.people.isEmpty {
            VStack(spacing: 6) {
                Text("No results")
                    .nimbraText(.headline)
                    .foregroundStyle(Color.textPrimary)
                Text("Nothing matches “\(query)”.")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 40)
            .padding(.top, 60)
            .accessibilityElement(children: .combine)
        }
    }

    private var isGmailOnly: Bool {
        app.searchedAccounts.allSatisfy { app.account($0)?.kind == .gmail }
    }

    /// The Trash and Spam switch, as a chip over the results (the Mac's search panel has it
    /// beside its accounts).
    private var anywhereSwitch: some View {
        Button {
            anywhere.toggle()
        } label: {
            ChipLabel(title: Text("Trash and Spam"), icon: .trash, isSelected: anywhere)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .accessibilityAddTraits(.isToggle)
        .accessibilityAddTraits(anywhere ? .isSelected : [])
        .accessibilityHint(Text("Search Trash and Spam too"))
    }

    /// What a search asks: rerun when any of it changes.
    private struct Asked: Equatable {
        let query: String
        let anywhere: Bool
        let accounts: [Account.ID]
    }

    /// The search words, as the Mac's finder lists them.
    private var tips: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("SEARCH TIPS")
            GroupCard {
                ForEach(Array(SearchTip.all.enumerated()), id: \.element.words) { index, tip in
                    self.tip(tip, divider: index > 0)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func tip(_ tip: SearchTip, divider: Bool) -> some View {
        Button {
            query = tip.query
        } label: {
            HStack(spacing: 12) {
                Text(verbatim: tip.words)
                    .nimbraText(.mono)
                    .foregroundStyle(Color.textPrimary)
                Spacer(minLength: 8)
                Text(tip.meaning)
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(minHeight: 50)
            .contentShape(.rect)
            .overlay(alignment: .top) {
                if divider { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// A person from People: their mail. Nothing changes for one that cannot be searched for.
    private func pick(_ person: FoundPerson) {
        Task {
            guard let words = await app.searchQuery(for: person) else { return }
            query = words
        }
    }

    private func overline(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .nimbraText(.overline)
            .foregroundStyle(Color.textFaint)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }
}
