import Accessibility
import NimbraCore
import SwiftUI

/// A filter's page: what new mail must match, line by line, how much mail that catches now,
/// what is done to it, and the button that saves it. The same for a new filter, one made from
/// a mail and one being changed (`FilterForm`).
struct FilterFormView: View {
    @Bindable var form: FilterForm
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The line being typed in.
    @State private var focused: FilterMatch.Line.ID?
    /// From a mail, the other kinds of lines wait behind More.
    @State private var showsMore = false
    @State private var isPicking = false
    /// How many times saving was refused: each one is said and scrolled to, the same or not.
    @State private var refusals = 0

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 8) {
                    SectionHeader("When new mail matches")
                        .textCase(.uppercase)
                        .id(Part.match)
                    if !form.match.lines.isEmpty { lines }
                    pills
                    refusal(in: .match)
                    count
                    SectionHeader("Do this")
                        .textCase(.uppercase)
                        .id(Part.action)
                    FilterActionsCard(form: form) { isPicking = true }
                    refusal(in: .action)
                    if let filter = form.original { delete(filter) }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: refusals) {
                guard let refusal = form.refusal else { return }
                AccessibilityNotification.Announcement(refusal.text).post()
                withAnimation(.smooth(duration: 0.3)) { scroll.scrollTo(Part(refusal), anchor: .top) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .background(Color.surfaceRaised)
        .animation(.smooth(duration: 0.25), value: form.match.lines.map(\.id))
        .animation(.smooth(duration: 0.25), value: form.refusal)
        .animation(.smooth(duration: 0.25), value: form.count)
        .animation(.smooth(duration: 0.25), value: showsMore)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                NavTitle(title: title, subtitle: app.accounts.count > 1 ? app.account(form.account).map { Text(verbatim: $0.name) } : nil)
            }
        }
        .task(id: form.query) { await app.countMatches(form) }
        .onAppear {
            if form.isNew, !form.isFromMail, form.query.isEmpty { focused = form.match.lines.first?.id }
        }
        .sheet(isPresented: $isPicking) { FilterPlacesSheet(form: form) }
        // Its account was removed or turned off meanwhile.
        .onChange(of: app.accounts.contains { $0.id == form.account }) { _, isThere in
            if !isThere { dismiss() }
        }
    }

    private var title: Text { form.isNew ? Text("New filter") : Text("Edit filter") }

    // MARK: What it looks for

    private var lines: some View {
        GroupCard {
            ForEach($form.match.lines) { $line in
                FilterLineView(
                    form: form, line: $line, isFirst: line.id == form.match.lines.first?.id,
                    isFocused: Binding { focused == line.id } set: { isOn in
                        if isOn { focused = line.id } else if focused == line.id { focused = nil }
                    }
                )
            }
        }
    }

    @ViewBuilder
    private var pills: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            if form.isFromMail, !showsMore {
                FilterAddPill(title: Text("More")) { showsMore = true }
            } else {
                ForEach(form.addable, id: \.self) { kind in
                    FilterAddPill(title: Text(verbatim: kind.name)) {
                        let line = form.add(kind)
                        if kind != .attachment { focused = line }
                    }
                }
            }
            // The last of a flow takes the rest of its line.
            Color.clear.frame(width: 0, height: 0)
        }
        .padding(.top, 2)
    }

    /// How much mail it catches now, which a tap lists.
    private var count: some View {
        Group {
            if form.isCounting {
                ProgressView().controlSize(.small)
            } else if let count = form.count {
                if count == 0 {
                    Text("No existing messages match")
                        .foregroundStyle(Color.textTertiary)
                } else {
                    NavigationLink(value: SettingsRoute.caughtMail(form.account, query: form.query, count: count)) {
                        HStack(spacing: 6) {
                            count >= FilterForm.mostCounted
                                ? Text("500 or more existing messages match")
                                : Text("\(count) existing messages match", comment: "A filter's page: how much mail it catches now.")
                            Icon(.next, size: 14)
                        }
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(Color.accent)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .nimbraText(.subheadMedium)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 4)
    }

    // MARK: Refusals

    /// Where a refusal is said.
    private enum Part: Hashable {
        case match, action, foot

        init(_ refusal: FilterForm.Refusal) {
            self = switch refusal {
            case .needsMatch, .cannotUse: .match
            case .needsAction: .action
            case .tooMany, .notSaved: .foot
            }
        }
    }

    @ViewBuilder
    private func refusal(in part: Part) -> some View {
        if let refusal = form.refusal, Part(refusal) == part {
            Text(verbatim: refusal.text)
                .nimbraText(.footnote)
                .foregroundStyle(Color.accentRose)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .transition(.opacity)
        }
    }

    // MARK: Saving

    private var foot: some View {
        VStack(spacing: 10) {
            refusal(in: .foot)
            if form.offersExisting {
                Toggle(isOn: $form.appliesToExisting) {
                    existing
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textPrimary)
                }
                .tint(Color.accent)
                .padding(.horizontal, 4)
            }
            PrimaryButton(form.isNew ? "Create filter" : "Save", action: save)
                .disabled(form.isSaving)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background { Color.surfaceRaised.ignoresSafeArea() }
        .overlay(alignment: .top) { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
    }

    private var existing: Text {
        if let count = form.count, count < FilterForm.mostCounted {
            return Text("Apply to \(count) existing messages", comment: "A filter's page: a switch.")
        }
        return Text("Apply to existing messages")
    }

    private func save() {
        Task {
            let kept = await app.save(form)
            // The keyboard goes: it would hold the page on its field.
            focused = nil
            guard let kept else {
                if form.refusal != nil { refusals += 1 }
                return
            }
            dismiss()
            await app.finishSaving(kept, from: form)
        }
    }

    private func delete(_ filter: MailFilter) -> some View {
        GroupCard {
            Button {
                dismiss()
                Task { await app.deleteFilter(filter.id, in: form.account) }
            } label: {
                ListRow(Text("Delete"), icon: .trash, titleColor: .accentRose, iconColor: .accentRose, divider: false)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 12)
    }
}

/// Adds a line of a kind to a filter: a plus and its name.
private struct FilterAddPill: View {
    let title: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Icon(.plus, size: 14)
                title.nimbraText(.subhead)
            }
            .foregroundStyle(Color.accent)
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .overlay { Capsule().strokeBorder(Color.borderSubtle) }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}
