import GameController
import NimbraCore
import SwiftUI

/// Search: the field at the bottom, where the thumb is, and everything rising from it. Before
/// anything is typed, a shelf for each sort of thing at hand (`SearchHubView`): people, files,
/// drafts, the mail read last. Once something is, the people and files that match stay nearest,
/// then the mail, the newest first: what the device has listed at once, and the server's
/// merged in. It looks in the account shown (every one of the Space from All inboxes) unless
/// another is picked, and leaves Trash and Spam out unless their chip is on. Find related
/// opens it with its search (`AppModel.searchRequest`).
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Debug builds can open with something typed: `-SearchQuery mi`.
    @State private var query = DemoLaunch.string("SearchQuery") ?? ""
    /// Debug builds can open with Trash and Spam on: `-SearchAnywhere YES`.
    @State private var filters = SearchFilters(anywhere: DemoLaunch.bool("SearchAnywhere"))
    /// The one shelf shown in full, and what is typed to look in it: `query` waits meanwhile.
    @State private var shelf: SearchShelf?
    @State private var shelfWords = ""
    /// The search every account has answered (or failed): only then can nothing be found.
    @State private var answered: Asked?
    /// Try again asks the same search once more.
    @State private var attempt = 0
    /// The search came from a subject its mail's encryption hid: it is not kept, whatever is
    /// added to it, until the field is emptied.
    @State private var isHidden = false
    /// Search was shown: coming back from a result does not bring the keyboard up again.
    @State private var hasOpened = false
    /// An opened thread's subject over the bar (`BarSubjectRow`).
    @State private var barSubject = BarSubject()
    /// The results' threads opened, so a Find related search from one comes back to its list.
    @State private var path: [MailThread.ID] = []
    @State private var scroll = ScrollPosition(edge: .bottom)
    /// The file being downloaded, then shown in Quick Look.
    @State private var opening: FoundFile.ID?
    @State private var download: Task<Void, Never>?
    @State private var previewURL: URL?
    /// The result whose swipe buttons show, and the one a swipe is snoozing or deleting.
    @State private var openRow: String?
    @State private var snoozing: MailThread.ID?
    @State private var deleting: MailThread.ID?
    /// The height the list shows, the most it had: not what the keyboard leaves.
    @State private var room: CGFloat = 0
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                Group {
                    // Only the results are long enough to be made as they are scrolled to: a
                    // lazy stack that changes what it holds keeps the wrong height.
                    if shelf == nil, !search.isEmpty {
                        LazyVStack(alignment: .leading, spacing: 0) { content }
                    } else {
                        VStack(alignment: .leading, spacing: 0) { content }
                            .id(shelf)
                    }
                }
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            // From the bottom up: it starts there, and what comes in over it moves nothing.
            .defaultScrollAnchor(.bottom)
            .scrollPosition($scroll)
            // Already without the field's own height.
            .onScrollGeometryChange(for: CGFloat.self, of: \.containerSize.height) { _, height in
                room = max(room, height)
            }
            .scrollDismissesKeyboard(.immediately)
            .safeAreaInset(edge: .bottom, spacing: 0) { foot }
            .background(Color.bgList)
            .navigationTitle("Search")
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: MailThread.ID.self) { ThreadReader(id: $0, source: .search) }
        }
        .environment(\.barSubject, barSubject)
        .overlay(alignment: .top) { BarSubjectRow(bar: barSubject) }
        .quickLookPreview($previewURL)
        // Closed, or another file shown: the one before it goes.
        .onChange(of: previewURL) { before, _ in
            if let before { AttachmentFiles.remove(before) }
        }
        .snoozesThread($snoozing, app: app)
        .deletesForever($deleting)
        .task(id: asked) { await ask() }
        .task(id: typedForPeople) { await app.findPeople(typedForPeople) }
        .task(id: HubAsked(accounts: app.searchedAccounts, isShown: path.isEmpty)) {
            if path.isEmpty { await app.loadSearchHub(in: app.searchedAccounts) }
        }
        .onChange(of: app.searchRequest, initial: true) { _, request in
            guard let request else { return }
            // Find related: its search alone, on the list of results.
            query = request.query
            isHidden = !request.isKept
            filters = SearchFilters()
            shelf = nil
            path = []
            app.searchRequest = nil
        }
        .onChange(of: path) { old, new in
            // A result was opened: this search was worth making.
            if old.isEmpty, !new.isEmpty, shelf == nil { keepSearch() }
        }
        .onChange(of: shelf) { shelfWords = "" }
        // Another search, or another shelf: from its start again.
        .onChange(of: Place(shelf: shelf, query: query, filters: filters, words: shelfWords)) {
            openRow = nil
            if query.isEmpty { isHidden = false }
            scroll.scrollTo(edge: .bottom)
        }
        .onChange(of: app.isOffline) { wasOffline, isOffline in
            if wasOffline, !isOffline, !app.searchFailed.isEmpty, !app.isFinding { attempt += 1 }
        }
        .onAppear {
            guard !hasOpened else { return }
            hasOpened = true
            app.loadRecentSearches()
            // The keyboard stays down, so the shelves show; with a hardware one there is
            // nothing to cover them.
            isTyping = search.isEmpty && UIDevice.current.userInterfaceIdiom == .pad && GCKeyboard.coalesced != nil
        }
        // On the whole of Search: a result opened over the list keeps the accounts picked.
        .onDisappear {
            app.forgetSearchAccount()
            // Closed, not covered by the file: neither it nor one still on its way stays.
            guard !app.isSearching else { return }
            download?.cancel()
            if let previewURL { AttachmentFiles.remove(previewURL) }
        }
    }

    @ViewBuilder private var content: some View {
        if let shelf {
            SearchShelfView(
                shelf: shelf, words: shelfWords, opening: opening, pick: pick, pickTyped: pickTyped,
                openFile: open, openDraft: open, openThread: open
            )
        } else if search.isEmpty {
            SearchHubView(
                room: room - 24,
                opening: opening, see: { shelf = $0 }, pick: pick,
                openFile: open, openDraft: open, openThread: open
            )
        } else {
            SearchResults(
                query: query, filters: $filters, isAnswered: answered == asked, opening: opening, pick: pick,
                openFile: open, openThread: open, retry: { attempt += 1 },
                openRow: $openRow, snoozing: $snoozing, deleting: $deleting
            )
        }
    }

    // MARK: What is asked

    /// What a search asks: run again when any of it changes.
    private struct Asked: Equatable {
        let query: String
        let filters: SearchFilters
        let accounts: [Account.ID]
        let attempt: Int
    }

    private struct HubAsked: Equatable {
        let accounts: [Account.ID]
        let isShown: Bool
    }

    /// What the list shows: changing it goes back to its start.
    private struct Place: Equatable {
        let shelf: SearchShelf?
        let query: String
        let filters: SearchFilters
        let words: String
    }

    private var asked: Asked {
        Asked(query: query, filters: filters, accounts: app.searchedAccounts, attempt: attempt)
    }

    private var search: RecentSearch { RecentSearch(words: query, filters: filters) }

    private func keepSearch() {
        if !isHidden { app.keepSearch(search) }
    }

    /// The device's matches at once; the server once typing pauses. An empty Space has no
    /// account to search: it finds nothing.
    private func ask() async {
        let asked = asked
        app.searchResults = app.localMatches(query, in: asked.accounts, filters: filters)
        if !asked.accounts.isEmpty {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
        }
        await app.find(query, filters: filters)
        if !Task.isCancelled { answered = asked }
    }

    /// What People looks for: the person being chosen, or the search, unless it is already
    /// about someone.
    private var typedForPeople: String {
        switch shelf {
        case .people, .senders: shelfWords
        case .files, .drafts, .read: ""
        case nil: filters.who == nil && !app.searchedAccounts.isEmpty ? query : ""
        }
    }

    // MARK: The field and what is over it

    private var foot: some View {
        VStack(spacing: 6) {
            if let toast = app.windowToast {
                ToastView(toast: toast, bottomGap: 0) { action in
                    Task {
                        await app.run(action)
                        // What Undo brought back is found again.
                        attempt += 1
                    }
                }
                .id(toast.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if shelf == nil {
                if isTyping, search.isEmpty, !app.shownRecentSearches.isEmpty {
                    SearchRecents(run: run)
                }
                // Ready from the first tap on the field: a filter alone is a search too.
                if isTyping || !search.isEmpty || filters != SearchFilters() {
                    SearchChips(filters: $filters) {
                        shelf = .senders
                        isTyping = true
                    }
                }
            }
            HStack(spacing: 8) {
                GlassIconButton(icon: .back, label: isAtStart ? "Close" : "Back", action: back)
                SearchField(
                    text: shelf == nil ? $query : $shelfWords, prompt: prompt, place: shelf?.title,
                    isBusy: shelf == nil && app.isFinding, isFocused: $isTyping
                ) {
                    if shelf == .senders { pickTyped() } else if shelf == nil { keepSearch() }
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(Color.bgList)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: app.windowToast)
    }

    /// The shelves, all in sight: the arrow leaves Search.
    private var isAtStart: Bool {
        shelf == nil && search.isEmpty && (!isTyping || UIDevice.current.userInterfaceIdiom == .pad)
    }

    /// One step back: from a shelf, from the results or the keyboard to the shelves, then out
    /// of Search.
    private func back() {
        if isAtStart {
            dismiss()
            return
        }
        isTyping = false
        if shelf != nil {
            shelf = nil
        } else {
            query = ""
            filters = SearchFilters()
        }
    }

    private var prompt: Text {
        switch shelf {
        case .people, .senders: return Text("Name or address")
        case .files, .drafts, .read: return Text("Search")
        case nil: break
        }
        let accounts = app.searchedAccounts
        if accounts.count > 1 { return Text("Search all accounts") }
        guard let account = accounts.first.flatMap(app.account) else { return Text("Search mail") }
        return Text("Search \(account.email)")
    }

    // MARK: Picking

    private func pickTyped() {
        let typed = shelfWords.replacing("\"", with: "").trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return }
        filters.who = .from(typed)
        shelf = nil
        isTyping = false
    }

    /// Someone: only the mail from them for the From filter, else all the mail exchanged with
    /// them, in place of what was typed to find them. Nothing changes for one that cannot be
    /// searched for.
    private func pick(_ person: FoundPerson) {
        let isSender = shelf == .senders
        Task {
            guard let words = await app.searchQuery(for: person) else { return }
            if isSender {
                filters.who = .from(person.address, name: person.name)
            } else {
                filters.who = SearchFilters.Who(name: person.name, address: person.address, isAnyDirection: true, query: words)
                query = ""
            }
            shelf = nil
            isTyping = false
        }
    }

    private func run(_ search: RecentSearch) {
        query = search.words
        isHidden = false
        filters = search.filters
        isTyping = false
        app.keepSearch(search)
    }

    // MARK: Opening

    private func open(_ id: MailThread.ID) {
        app.prepareToOpen(id)
        path = [id]
    }

    /// Downloads a file and shows it in Quick Look. Network.
    private func open(_ file: FoundFile) {
        guard opening == nil else { return }
        opening = file.id
        download = Task {
            defer { opening = nil }
            guard let url = await app.attachmentFile(file.attachment, in: file.thread) else { return }
            // Search was closed meanwhile: nobody would remove it later.
            if Task.isCancelled || !app.isSearching { AttachmentFiles.remove(url) } else { previewURL = url }
        }
    }

    /// Compose is the window's own sheet: Search makes room for it.
    private func open(_ draft: MailThread) {
        dismiss()
        Task { await app.openDraft(thread: draft.id) }
    }
}
