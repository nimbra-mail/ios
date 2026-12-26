import SwiftUI

/// The panel made tall to search in: every template, by name and subject, over the message.
struct TemplatesSearch: View {
    let canSave: Bool
    let save: () -> Void
    let choose: (SavedTemplate) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var shelf = TemplateShelf()
    @State private var failure: String?
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetNavBar("Templates", leading: .close) { dismiss() }
                .padding(.top, 10)
            TemplateSearchField(query: $shelf.query, isFocused: $isSearching)
                .padding(.bottom, 12)
            if let failure {
                NoticeRow(icon: .alert, iconColor: .accentRose, text: Text(verbatim: failure), textColor: .textSecondary)
            }
            ScrollView {
                TemplateRows(shelf: shelf, previewLines: 1) { failure = $0 } choose: { choose($0) }
            }
            .scrollDismissesKeyboard(.immediately)
            if !isSearching { SaveTemplateRow(canSave: canSave, save: save) }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        .onAppear { isSearching = true }
    }
}
