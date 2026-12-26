import SwiftUI

/// The mail templates, opened from Mailboxes: a tap starts a new message with one, and closing
/// that message comes back here. One list for every account and Space.
struct TemplatesView: View {
    @Environment(AppModel.self) private var app
    @State private var shelf = TemplateShelf()
    /// Read for this visit: only then is an empty list known to be empty.
    @State private var isListed = false
    @FocusState private var isSearching: Bool

    var body: some View {
        let isEmpty = app.templates.isEmpty && shelf.deleted == nil
        ScrollView {
            if !isEmpty {
                list
            } else if isListed {
                empty
            }
        }
        .safeAreaBar(edge: .top) {
            if !isEmpty {
                TemplateSearchField(query: $shelf.query, isFocused: $isSearching)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .clearsTabBar()
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .scrolledBarBlur()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.bgList.ignoresSafeArea())
        .navigationTitle(Text("Templates"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                NavTitle(title: Text("Templates"))
            }
        }
        .task {
            await app.loadTemplates()
            isListed = true
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isSearching {
                Text("Tap one to start a message with it.")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textSecondary)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
            TemplateRows(shelf: shelf, previewLines: 2) { refusal in
                app.show(Toast(icon: .alert, text: refusal, duration: Toast.telling))
            } choose: { template in
                isSearching = false
                Task { await app.compose(from: template.kept) }
            }
            if shelf.query.isEmpty {
                Text("Every account uses them. Each device has its own, and a settings backup carries them.")
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
            }
        }
        .padding(.bottom, 24)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            NoTemplates()
            PrimaryButton("New message") { Task { await app.compose() } }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }
}

/// Before the first template: how to make one.
struct NoTemplates: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No saved templates")
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
            Text("To create a template, write a message and choose Save as template. To update one, save your new version under the same name.")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { TemplatesView() }
        .environment(AppModel.sample())
}
