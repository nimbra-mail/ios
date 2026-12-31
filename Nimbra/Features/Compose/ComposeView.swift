import NimbraCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// 04 · Compose: From, To (Cc and Bcc on demand), Subject, the files, and the message
/// with its signature, with the formatting bar floating at the bottom. The 13 frames add
/// the address suggestions, the From menu, the files and Send later.
struct ComposeView: View {
    let composer: Composer
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var editor = ComposeEditorModel()
    @State private var templates = ComposeTemplates()
    @FocusState private var focus: Focus?
    /// The message's page was ready once: when the system reclaims it and it loads again, the
    /// cursor is not moved.
    @State private var hasOpened = false
    /// The field that had the cursor as the templates' panel opened; nil for the message.
    @State private var fieldBeforeTemplates: Focus?
    @State private var suggestions: [Person] = []
    /// What was typed when `suggestions` were looked up: they trail the typing a little.
    @State private var suggestionsQuery = ""
    @State private var isPickingFrom = false
    /// Edit addresses…, from the From menu: Settings' Addresses, in a sheet of its own.
    @State private var isEditingAddresses = false
    @State private var isClosing = false
    @State private var isPickingSignature = false
    /// New signature, from the signature menu: Settings' editor, in a sheet of its own.
    @State private var isCreatingSignature = false
    @State private var signatures: [SignatureInfo] = []
    @State private var isLinking = false
    @State private var linkText = ""
    @State private var isSchedulingLater = false
    @State private var isPickingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var isImportingFiles = false
    @State private var fromFrame = CGRect.zero
    /// The address rows' scroll view's frame, and how tall the rows in it would like to be
    /// (`ComposeWritingLayout`).
    @State private var fieldsFrame = CGRect.zero
    @State private var fieldsHeight: CGFloat = .infinity
    /// The height of the notice under the fields, when there is one.
    @State private var noticeHeight: CGFloat = 0
    /// The message editor's frame, and where in it the signature was tapped: its menu
    /// comes up from there.
    @State private var editorFrame = CGRect.zero
    @State private var signatureSpot = CGRect.zero
    /// Each address field's frame: the suggestions float under the one being typed in.
    @State private var recipientFrames: [Composer.Field: CGRect] = [:]

    enum Focus: Hashable {
        case recipients(Composer.Field), subject
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    header
                    writingArea
                }
                // Over the fields under it, so nothing below moves while they come and go.
                suggestionList(in: proxy.size)
                signatureAnchor
                if isPickingFrom {
                    Color.clear
                        .contentShape(.rect)
                        .onTapGesture { withAnimation(.smooth(duration: 0.2)) { isPickingFrom = false } }
                        .accessibilityHidden(true)
                    FromMenu(accounts: app.fromAccounts(including: composer.from), selected: composer.from, selectedAlias: composer.alias) { account, alias in
                        withAnimation(.smooth(duration: 0.2)) { isPickingFrom = false }
                        Task { await app.setFrom(account, alias: alias, for: composer) }
                    } editAddresses: {
                        withAnimation(.smooth(duration: 0.2)) { isPickingFrom = false }
                        isEditingAddresses = true
                    }
                    .task { await app.refreshListedAliases() }
                    .frame(maxWidth: 320)
                    .padding(.leading, max(fromFrame.minX + 89, 16))
                    .padding(.trailing, 12)
                    .offset(y: fromFrame.maxY + 2)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
                }
            }
            .coordinateSpace(.named(Self.space))
        }
        .background(Color.surfaceRaised)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                FormattingBar(
                    editor: editor,
                    hasAttachments: !composer.files.isEmpty || !composer.kept.isEmpty,
                    isSchedulingLater: isSchedulingLater,
                    showsTemplates: templates.isShown,
                    attachPhotos: { isPickingPhotos = true },
                    attachFiles: { isImportingFiles = true },
                    templates: toggleTemplates,
                    link: startLink,
                    sendLater: { focus = nil; editor.blur(); isSchedulingLater = true }
                )
                .overlay(alignment: .top) { templatesToast }
                templatesPanel
            }
        }
        .background { keyboardMeasure }
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        // Sent or deleted from another device while it is open: said under the fields.
        .task(id: composer.id) { await app.watchDraft(composer) }
        // What its account's new messages ask for: read as it opens, and again if that failed.
        .task(id: composer.from) {
            if !composer.from.isEmpty, composer.defaultsOf != composer.from { await app.startProtected(composer) }
        }
        .sheet(isPresented: $isEditingAddresses) {
            NavigationStack {
                AddressesView(accountID: composer.from)
                    .navigationDestination(for: SettingsRoute.self) { route in
                        switch route {
                        case .newAddress(let account): NewAddressView(accountID: account)
                        case .address(let account, let address): AddressView(accountID: account, address: address)
                        case .alwaysBcc(let account): AlwaysBccView(accountID: account)
                        default: EmptyView()
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(role: .close) { isEditingAddresses = false }
                        }
                    }
            }
            .presentationBackground(Color.surfaceRaised)
        }
        .sheet(isPresented: $templates.isSearching, onDismiss: afterTemplateSearch) {
            TemplatesSearch(canSave: composer.isWritten, save: saveAsTemplate) { template in
                templates.afterSearch = .insert(template)
                templates.isSearching = false
            }
        }
        .sheet(isPresented: $templates.isNaming, onDismiss: { editor.focus() }) {
            TemplateNameSheet(job: .save(composer)) { name in
                templates.say(Toast(icon: .check, text: String(localized: "Saved as template “\(name)”")))
            }
        }
        // A field has the cursor: the keyboard is back.
        .onChange(of: focus) { _, field in
            if field != nil { templates.leave() }
        }
        .task { await app.loadTemplates() }
        .task(id: query) { await suggest() }
        .onAppear(perform: setUp)
        .onChange(of: composer.signature) { showSignature() }
        .confirmationDialog("Save this draft?", isPresented: $isClosing, titleVisibility: .visible) {
            Button("Save draft") {
                composer.isKeptDraft = true
                app.close(composer)
            }
            Button("Delete draft", role: .destructive) { app.discard(composer) }
            Button("Keep writing", role: .cancel) {}
        }
        .alert("Link", isPresented: $isLinking) {
            TextField("https://", text: $linkText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Cancel", role: .cancel) { editor.focus() }
            if editor.link != nil {
                Button("Remove link", role: .destructive) { editor.setLink("") }
            }
            Button("Add") { editor.setLink(linkText) }
        } message: {
            Text("Paste or type a link. An address becomes a mail link.")
        }
        .sheet(isPresented: $isSchedulingLater) {
            SendLaterSheet(subject: composer.subject, times: app.sendLaterTimes) { date in
                Task { await app.scheduleSend(composer, at: date) }
            }
        }
        .photosPicker(isPresented: $isPickingPhotos, selection: $photos, maxSelectionCount: 10, matching: .images)
        .onChange(of: photos) {
            let picked = photos
            photos = []
            guard !picked.isEmpty else { return }
            Task { app.attach(await Attachments.photos(picked), to: composer) }
        }
        .fileImporter(isPresented: $isImportingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { app.attach(await Attachments.files(urls), to: composer) }
        }
    }

    private nonisolated static let space = "compose"

    /// The address rows over the message. They scroll on their own once they would leave
    /// the message too little room (`ComposeWritingLayout`), as with the keyboard up on a
    /// short screen, so what is being written stays in sight.
    private var writingArea: some View {
        GeometryReader { proxy in
            let noticeRoom = composer.notice == nil ? 0 : noticeHeight
            let layout = ComposeWritingLayout(availableHeight: proxy.size.height - noticeRoom, naturalFieldsHeight: fieldsHeight)
            VStack(spacing: 0) {
                ScrollViewReader { scroll in
                    ScrollView {
                        fields
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fieldsHeight = $0 }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.never)
                    .frame(height: layout.fieldsHeight)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { fieldsFrame = $0 }
                    // The field being typed in stays in sight as the room changes.
                    .onChange(of: focus) { _, field in
                        if let field {
                            withAnimation(.smooth(duration: 0.2)) { scroll.scrollTo(field, anchor: .center) }
                        }
                    }
                    // So does what stopped the message, as it comes up.
                    .onChange(of: composer.block?.id) { _, block in
                        guard block != nil else { return }
                        withAnimation(.smooth(duration: 0.2)) { scroll.scrollTo(Self.protectionCard, anchor: .center) }
                    }
                    .onChange(of: layout.fieldsHeight) {
                        if let field = focus { scroll.scrollTo(field, anchor: .center) }
                    }
                }
                if let notice = composer.notice {
                    NoticeRow(icon: .alert, iconColor: .accentRose, text: Text(verbatim: notice), textColor: .textSecondary)
                        .padding(.horizontal, 4)
                        .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { noticeHeight = $0 }
                }
                ComposeEditor(editor: editor)
                    .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
                    .accessibilityLabel(Text("Message"))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { editorFrame = $0 }
                    .frame(maxHeight: .infinity)
            }
        }
    }

    /// From, To (Cc and Bcc on demand), Subject and the files.
    private var fields: some View {
        @Bindable var composer = composer
        return VStack(spacing: 0) {
            FromField(account: fromAccount, alias: composer.alias, isPicking: isPickingFrom, composer: composer) {
                focus = nil
                withAnimation(.smooth(duration: 0.2)) { isPickingFrom.toggle() }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { fromFrame = $0 }
            recipients(.to)
                .id(Focus.recipients(.to))
            if composer.showsCcBcc {
                recipients(.cc)
                    .id(Focus.recipients(.cc))
                recipients(.bcc)
                    .overlay(alignment: .topTrailing) {
                        if composer.ccAndBccAreEmpty { hideCcBcc }
                    }
                    .id(Focus.recipients(.bcc))
            }
            protection
            if let date = composer.scheduledFor {
                scheduled(for: date.formatted(date: .abbreviated, time: .shortened))
                    .padding(.horizontal, 4)
            }
            ComposeField(label: "Subject", tap: { focus = .subject }) {
                TextField(text: $composer.subject, prompt: Text(verbatim: "")) { Text("Subject") }
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .focused($focus, equals: .subject)
                    .submitLabel(.next)
                    .onSubmit { focus = nil; editor.focus() }
                    .onChange(of: composer.subject) { app.composerChanged(composer) }
                    .accessibilityLabel(Text("Subject"))
            }
            .id(Focus.subject)
            if !composer.files.isEmpty || !composer.kept.isEmpty {
                AttachmentStrip(
                    composer: composer,
                    removeFile: { app.removeFile($0, from: composer) },
                    removeKept: { app.removeKept($0, from: composer) }
                )
            }
        }
    }

    /// When it goes by itself, or why it does not as it is.
    private func scheduled(for when: String) -> NoticeRow {
        switch composer.schedule {
        case .listed:
            NoticeRow(
                icon: .clockArrowUp, iconColor: .accent,
                text: Text("This message is scheduled for \(when). Your edits keep that time; Send sends it now.")
            )
        case .off:
            NoticeRow(icon: .alert, iconColor: .accentAmber, text: Text("It is not scheduled as it is now."))
        case .stuck:
            NoticeRow(icon: .alert, iconColor: .accentAmber, text: Text("The schedule could not be cancelled."))
        }
    }

    /// Why it was not sent as it asks, until the person decides, or that the keys were found.
    @ViewBuilder
    private var protection: some View {
        if let block = composer.block {
            ProtectionCard(composer: composer, block: block)
                .id(Self.protectionCard)
        } else if composer.foundKeys {
            NoticeRow(icon: .shieldCheck, iconColor: .accentMint, text: Text("Found the keys. You can send it encrypted now."))
                .padding(.horizontal, 4)
                .id(Self.protectionCard)
        }
    }

    private nonisolated static let protectionCard = "protection"

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 8) {
            GlassIconButton(icon: .x, label: "Close", action: close)
            // Esc closes, as Close does (iPadOS keeps Esc for itself: `PriorityKeys`).
            .background {
                PriorityKeys(actions: isClosing ? [:] : [.init(input: UIKeyCommand.inputEscape): close])
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            Text(title)
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Button {
                focus = nil
                Task { await app.send(composer) }
            } label: {
                Group {
                    if composer.isSending {
                        ProgressView().tint(Color.onAccent)
                    } else {
                        Icon(.send, size: 20).foregroundStyle(Color.onAccent)
                            // The plane's weight sits up and right of its box: centred by eye.
                            .offset(x: -1.5, y: 1.5)
                    }
                }
                .frame(width: 44, height: 44)
                .background(.brandButton, in: .circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.clear.interactive(), in: .circle)
            .disabled(composer.isSending)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel(Text("Send"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    /// An arrow on the line between Cc and Bcc hides the two again, as on the Mac; only
    /// while both are empty, so no recipient is ever hidden.
    private var hideCcBcc: some View {
        Button {
            withAnimation(.smooth(duration: 0.2)) { composer.showsCcBcc = false }
            focus = .recipients(.to)
        } label: {
            Icon(.up, size: 12)
                .foregroundStyle(Color.textTertiary)
                .frame(width: 24, height: 24)
                // Solid, so the line under it does not show through.
                .background(Color.surfaceRaised, in: .circle)
                .overlay(Circle().strokeBorder(Color.borderSubtle))
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        // Centered on the line, in line with the fields' trailing edge.
        .offset(x: -8, y: -22)
        .accessibilityLabel(Text("Hide Cc and Bcc"))
        .transition(.opacity)
    }

    @ViewBuilder
    private func recipients(_ field: Composer.Field) -> some View {
        RecipientField(
            composer: composer,
            field: field,
            focus: $focus,
            showCcBcc: field == .to && !composer.showsCcBcc
                ? { withAnimation(.smooth(duration: 0.2)) { composer.showsCcBcc = true }; focus = .recipients(.cc) }
                : nil,
            changed: { app.composerChanged(composer) },
            submit: { finish(field) }
        )
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { recipientFrames[field] = $0 }
    }

    /// Who to send to, for what is typed in the field with the focus: floating right under
    /// it, over the fields below. With the fields scrolled, it hangs from the bottom of
    /// what shows of them, and scrolls itself if it is taller than the room left.
    @ViewBuilder
    private func suggestionList(in size: CGSize) -> some View {
        if case .recipients(let field) = focus, !suggestions.isEmpty,
           let frame = recipientFrames[field], frame.intersects(fieldsFrame) {
            let y = min(frame.maxY, fieldsFrame.maxY)
            let list = SuggestionList(people: suggestions, typed: composer[keyPath: Composer.typing(field)]) { pick($0, for: field) }
            ViewThatFits(in: .vertical) {
                list
                ScrollView { list }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.never)
            }
            .frame(maxHeight: max(0, size.height - y), alignment: .top)
            .background(Color.surfaceRaised)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
            .offset(y: y)
            .transition(.opacity)
        }
    }

    /// An empty spot over the tapped signature, for its menu to come up from.
    private var signatureAnchor: some View {
        Color.clear
            .frame(width: max(signatureSpot.width, 1), height: max(signatureSpot.height, 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            // Before the padding that places it: the menu comes up from this view's own
            // frame, under the signature (its arrow on the top edge).
            .popover(isPresented: $isPickingSignature, arrowEdge: .top) {
                SignatureMenu(
                    signatures: signatures, selected: composer.signature?.id,
                    isEdited: composer.signature?.isEdited == true,
                    reset: {
                        isPickingSignature = false
                        app.resetSignature(for: composer)
                    }
                ) { signature in
                    isPickingSignature = false
                    app.setSignature(signature, for: composer)
                } create: {
                    isPickingSignature = false
                    isCreatingSignature = true
                }
                .presentationCompactAdaptation(.popover)
            }
            .padding(.leading, editorFrame.minX + signatureSpot.minX)
            .padding(.top, editorFrame.minY + signatureSpot.minY)
            .sheet(isPresented: $isCreatingSignature, onDismiss: useNewSignature) {
                NavigationStack {
                    SignatureEditorView(accountID: composer.from, signatureID: nil)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button(role: .close) { isCreatingSignature = false }
                            }
                        }
                }
            }
    }

    /// Back from New signature: one that was made there signs this message.
    private func useNewSignature() {
        let known = Set(signatures.map(\.id))
        Task {
            let now = await app.signatures(for: composer.from)
            signatures = now
            if let made = now.first(where: { !known.contains($0.id) }) {
                app.setSignature(made, for: composer)
            }
        }
    }

    private var title: LocalizedStringKey {
        switch composer.kind {
        case .reply, .replyAll: "Reply"
        case .forward: "Forward"
        case .draft: "Draft"
        case .new: "New message"
        }
    }

    private var fromAccount: Account? {
        app.accounts.first { $0.id == composer.from }
    }

    // MARK: Behaviour

    /// Close: a draft the user chose to keep is saved as it closes; a new message asks.
    private func close() {
        if composer.hasContent, !composer.isKeptDraft { isClosing = true } else { app.close(composer) }
    }

    /// What is typed in the field with the focus, for the suggestions.
    private var query: String {
        guard case .recipients(let field) = focus else { return "" }
        return composer[keyPath: Composer.typing(field)]
    }

    /// The keyboard's Next: a finished address becomes a chip, and a name being typed the
    /// highlighted suggestion, with the cursor still there for the next person. With neither,
    /// on to the next field.
    private func finish(_ field: Composer.Field) {
        composer.chipify(field, all: true)
        let typed = composer[keyPath: Composer.typing(field)]
        guard !typed.isEmpty else { return leave(field) }
        focus = .recipients(field)
        if suggestionsQuery == typed {
            if let person = suggestions.first { pick(person, for: field) } else { leave(field) }
            return
        }
        // The list is still that of what was typed before: never pick someone from it, nor
        // someone not shown yet. The one for what is typed now comes up, for Next to pick from.
        Task {
            let found = await app.suggestions(for: typed, in: composer)
            guard focus == .recipients(field), composer[keyPath: Composer.typing(field)] == typed else { return }
            suggestions = found
            suggestionsQuery = typed
            if found.isEmpty { leave(field) }
        }
    }

    private func pick(_ person: Person, for field: Composer.Field) {
        composer.add(person.email, to: field)
        suggestions = []
        suggestionsQuery = ""
        app.composerChanged(composer)
    }

    private func leave(_ field: Composer.Field) {
        focus = switch field {
        case .to: composer.showsCcBcc ? .recipients(.cc) : .subject
        case .cc: .recipients(.bcc)
        case .bcc: .subject
        }
    }

    private func suggest() async {
        let query = query
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            suggestions = []
            suggestionsQuery = ""
            return
        }
        // While typing goes on, wait for a pause.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let found = await app.suggestions(for: query, in: composer)
        // Typing went on while they were looked up: the newer search answers.
        guard !Task.isCancelled else { return }
        suggestions = found
        suggestionsQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func setUp() {
        if composer.from.isEmpty, let from = app.defaultFrom {
            // From a sheet of its own (`init(draft:)`): the app's composer takes it over.
            composer.from = from
            dismiss()
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                app.presentedComposer = composer
            }
            return
        }
        editor.changed = { html, text in
            composer.written = html
            composer.text = text
            app.composerChanged(composer)
        }
        editor.signatureText = { composer.signatureText = $0 }
        editor.signatureEdited = { app.editSignature(html: $0, for: composer) }
        editor.signatureMenu = { spot in
            signatureSpot = spot
            Task {
                signatures = await app.signatures(for: composer.from)
                isPickingSignature = true
            }
        }
        editor.focused = {
            focus = nil
            templates.leave()
            if isPickingFrom { isPickingFrom = false }
        }
        editor.ready = {
            editor.load(html: composer.written, quoted: composer.quoted, focus: false)
            showSignature()
            // Opened from Mailboxes › Templates: its message goes in, ready to go on after it.
            if let template = composer.template {
                composer.template = nil
                editor.insertTemplate(template)
            } else if !hasOpened, focus == nil, composer.startsInMessage {
                editor.focus()
            }
            hasOpened = true
        }
        if composer.template == nil && composer.to.isEmpty && composer.kind != .draft {
            focus = .recipients(.to)
        }
        #if DEBUG
        switch AppModel.ComposeDemo.launch {
        case .from, .fromAlias: isPickingFrom = true
        case .suggestions: focus = .recipients(.to)
        case .sendLater: isSchedulingLater = true
        default: break
        }
        #endif
    }

    /// Shows the signature in the page, its own pictures read from the device first: the
    /// composer keeps their addresses, which the engine sends as pictures.
    private func showSignature() {
        let signature = composer.signature
        guard let html = signature?.html, html.contains(SignaturePictures.scheme) else {
            editor.showSignature(signature?.html, edited: signature?.isEdited == true)
            return
        }
        Task {
            let shown = await app.signatureShown(html)
            // Another one was chosen while they were read.
            guard composer.signature == signature else { return }
            editor.showSignature(shown, edited: signature?.isEdited == true)
        }
    }

    // MARK: Templates

    /// Between the bar and the bottom, in the keyboard's place.
    @ViewBuilder
    private var templatesPanel: some View {
        if templates.panelHeight > 0 {
            TemplatesPanel(
                shelf: templates.shelf, canSave: composer.isWritten,
                failed: { templates.say(Toast(icon: .alert, text: $0, duration: Toast.telling)) },
                search: {
                    templates.shelf.settle()
                    templates.isSearching = true
                },
                save: saveAsTemplate, choose: insert
            )
            .frame(height: templates.panelHeight)
            .frame(height: templates.shownHeight, alignment: .top)
            .clipped()
        }
    }

    @ViewBuilder
    private var templatesToast: some View {
        if let toast = templates.toast {
            ToastView(toast: toast, bottomGap: 6) { _ in }
                // Over the bar, not on it.
                .frame(height: 0, alignment: .bottom)
                .id(toast.id)
                .transition(.opacity)
        }
    }

    /// How much of the composer the keyboard covers, for the panel to be as tall.
    private var keyboardMeasure: some View {
        ZStack {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { templates.bottomChanged($0) }
            Color.clear
                .onGeometryChange(for: ComposeTemplates.Resting.self) { proxy in
                    ComposeTemplates.Resting(height: proxy.size.height, bottom: proxy.safeAreaInsets.bottom)
                } action: { templates.restingChanged($0) }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
    }

    /// The bar's Templates: the panel in the keyboard's place, then the keyboard again, for the
    /// field that had it. The message keeps its cursor, out of sight.
    private func toggleTemplates() {
        if templates.isShown {
            templates.leave()
            if let fieldBeforeTemplates { focus = fieldBeforeTemplates } else { editor.focus() }
        } else {
            fieldBeforeTemplates = focus
            focus = nil
            editor.blur()
            isPickingFrom = false
            templates.show()
            Task { await app.loadTemplates() }
        }
    }

    /// Puts a template in at the cursor, and its subject where there is none; the keyboard
    /// comes back for what follows.
    private func insert(_ template: SavedTemplate) {
        composer.takeSubject(of: template.kept)
        templates.leave()
        editor.insertTemplate(template.kept.html)
    }

    private func saveAsTemplate() {
        guard composer.isWritten else {
            let nothing = Toast(icon: .info, text: TemplateError.Empty.words)
            if templates.isSearching { templates.isSearching = false }
            templates.say(nothing)
            return
        }
        if templates.isSearching {
            templates.afterSearch = .save
            templates.isSearching = false
        } else {
            templates.leave()
            templates.isNaming = true
        }
    }

    private func afterTemplateSearch() {
        let next = templates.afterSearch
        templates.afterSearch = nil
        switch next {
        case .insert(let template): insert(template)
        case .save: saveAsTemplate()
        case nil: break
        }
    }

    private func startLink() {
        linkText = editor.link.map { $0.replacingOccurrences(of: "mailto:", with: "") } ?? ""
        isLinking = true
    }
}

#Preview {
    let app = AppModel.sample()
    let composer = Composer(kind: .reply, from: SampleData.work.id)
    composer.to = ["mira@northwind.studio"]
    composer.subject = "Re: Q4 launch plan"
    return Color.clear.sheet(isPresented: .constant(true)) {
        ComposeView(composer: composer)
    }
    .environment(app)
}
