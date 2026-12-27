import AuthenticationServices
import NimbraCore
import SwiftUI

// MARK: The bar's items

/// "3 selected" in the top bar while selecting ("Select conversations" before any is).
struct SelectionTitle: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let count = app.selectedThreads.count
        NavTitle(title: count == 0 ? Text("Select conversations") : Text("\(count) selected"))
    }
}

/// Select all, or Deselect all once every row is: the kit's glass, as a capsule with words.
struct SelectAllButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Button {
            if app.isAllSelected {
                app.deselectAll()
            } else {
                Task { await app.selectAll() }
            }
        } label: {
            Text(app.isAllSelected ? "Deselect all" : "Select all")
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.textPrimary)
                .fixedSize()
                .padding(.horizontal, 16)
                .frame(height: GlassIconButton.size)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// Cancel: the kit's Glass Button with its ×.
struct CancelSelectionButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        GlassIconButton(icon: .x, label: "Cancel") {
            withAnimation(.smooth(duration: 0.25)) { app.endSelecting() }
        }
    }
}

/// The Inbox's header row while selecting, in place of the account, title, Search and
/// More: Cancel, how many are picked, and Select all.
struct SelectionHeaderRow: View {
    var body: some View {
        HStack(spacing: FloatingChrome.titleGap) {
            CancelSelectionButton()
            SelectionTitle()
                .frame(maxWidth: .infinity)
            SelectAllButton()
        }
        .frame(height: FloatingChrome.itemSize)
        .padding(.horizontal, FloatingChrome.margin)
        .accessibilityElement(children: .contain)
    }
}

// MARK: The list

extension View {
    /// Selecting in the list `key`: the actions' bar at its foot while selecting (over the
    /// tab bar's place, which slides away, when `sitsOnTabBar`), the sheets and questions
    /// those actions open, and the selection ended when the list goes or changes.
    func selectsThreads(in key: ListingKey?, sitsOnTabBar: Bool) -> some View {
        modifier(SelectionBar(key: key, sitsOnTabBar: sitsOnTabBar))
    }
}

private struct SelectionBar: ViewModifier {
    let key: ListingKey?
    let sitsOnTabBar: Bool
    @Environment(AppModel.self) private var app
    /// The tabs' toast, shown over the bar rather than on it.
    @Environment(\.threadToastHost) private var toastHost
    /// The phone's bar; nil on a layout with the system's (`TabBarSlide`).
    @Environment(\.phoneTabBar) private var phoneBar
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var labelling: LabelRequest?
    @State private var snoozing = false
    /// The threads to delete forever, asked first; those waiting for Google's full access.
    @State private var deleting: [MailThread.ID]?
    @State private var needsAccess: [MailThread.ID]?
    /// The snooze sheet's line: how many it snoozes.
    @State private var snoozeCount = 0

    func body(content: Content) -> some View {
        let selecting = app.isSelecting(in: key)
        content
            .safeAreaBar(edge: .bottom) {
                if selecting {
                    VStack(spacing: 8) {
                        if sitsOnTabBar, toastHost != nil, let toast = app.windowToast {
                            ToastView(toast: toast, bottomGap: 0) { action in
                                Task { await app.run(action) }
                            }
                            .id(toast.id)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        SelectionActionBar(sitsOnTabBar: sitsOnTabBar, labelling: $labelling, snoozing: snoozeBinding(), deleting: $deleting)
                    }
                    .animation(.smooth(duration: 0.25), value: app.windowToast)
                    .onAppear { if sitsOnTabBar { toastHost?.show(by: Owner()) } }
                    .onDisappear { if sitsOnTabBar { toastHost?.leave(by: Owner()) } }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.smooth(duration: 0.3), value: selecting)
            .clearsTabBar(unless: selecting || !sitsOnTabBar)
            .onChange(of: selecting) { _, now in
                setTabBar(visible: !now)
            }
            // Another account, category or mailbox in the same place: start again.
            .onChange(of: key) { old, _ in
                if let old, app.isSelecting(in: old) { app.endSelecting() }
            }
            .onDisappear {
                guard app.isSelecting(in: key) else { return }
                app.endSelecting()
                setTabBar(visible: true)
            }
            .sheet(item: $labelling) { request in
                LabelsSheet(request: request)
            }
            .sheet(isPresented: $snoozing) {
                SnoozeSheet(subject: String(localized: "\(snoozeCount) conversations")) { date, onlyIfNoReply in
                    Task { await app.actOnSelection(.snooze(until: date, onlyIfNoReply: onlyIfNoReply)) }
                }
            }
            .alert(deleteTitle, isPresented: isPresent($deleting), presenting: deleting) { ids in
                Button("Delete forever", role: .destructive) { delete(ids) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("They are deleted from the server for good. This can’t be undone.")
            }
            .alert("One more permission", isPresented: isPresent($needsAccess), presenting: needsAccess) { ids in
                Button("Continue") {
                    Task {
                        guard let account = ids.first?.account,
                              await app.grantFullAccess(to: account, authenticate: webAuthenticationSession.authenticator) else { return }
                        delete(ids)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Deleting for good needs Google’s full mail access, which Nimbra does not ask for until it is needed. Nothing is deleted until you allow it.")
            }
            #if DEBUG
            // `-Select 3`: the list opens selecting, its first three picked, for screenshots.
            .task(id: key) {
                guard let key, let count = DemoLaunch.string("Select").flatMap(Int.init), app.selection?.key != key else { return }
                for _ in 0..<50 where app.selectableThreads(in: key).isEmpty {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                // Another list took its place meanwhile (the merged Inbox): that one's task picks.
                guard !Task.isCancelled else { return }
                let ids = app.selectableThreads(in: key).prefix(count).map(\.id)
                app.beginSelecting(in: key)
                for id in ids { app.toggleSelected(id) }
            }
            #endif
    }

    private func setTabBar(visible: Bool) {
        guard sitsOnTabBar else { return }
        if let phoneBar { phoneBar.set(visible: visible) } else { TabBarSlide.set(visible: visible) }
    }

    /// Opening Snooze counts what it is for, as the sheet's line.
    private func snoozeBinding() -> Binding<Bool> {
        Binding {
            snoozing
        } set: { open in
            if open { snoozeCount = app.selectedThreads.count }
            snoozing = open
        }
    }

    private var deleteTitle: Text {
        Text("Delete \(deleting?.count ?? 0) forever?")
    }

    private func delete(_ ids: [MailThread.ID]) {
        app.endSelecting()
        Task {
            if await app.deleteForever(ids) == .needsFullAccess { needsAccess = ids }
        }
    }

    private func isPresent<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    /// Who shows the tabs' toast over a selection's bar (`ThreadToastHost`).
    private struct Owner: Hashable {}
}
