import SwiftUI

/// The templates in the keyboard's place while a message is written: a tap adds one at the
/// cursor. The magnifier opens their search; Save as template… stays at the foot.
struct TemplatesPanel: View {
    let shelf: TemplateShelf
    /// Something is written that can be saved.
    let canSave: Bool
    let failed: (String) -> Void
    let search: () -> Void
    let save: () -> Void
    let choose: (SavedTemplate) -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let isEmpty = app.templates.isEmpty && shelf.deleted == nil
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Templates")
                        .nimbraText(.headline)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    if !app.templates.isEmpty {
                        Text("Tap one to add it to your message.")
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !app.templates.isEmpty {
                    Button(action: search) {
                        Icon(.search, size: 19)
                            .foregroundStyle(Color.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Search templates"))
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 10)
            .padding(.top, 10)
            .padding(.bottom, 6)
            ScrollView {
                if isEmpty {
                    NoTemplates()
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                } else {
                    TemplateRows(shelf: shelf, previewLines: 1, failed: failed, choose: choose)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            SaveTemplateRow(canSave: canSave, save: save)
        }
        .overlay(alignment: .top) { Rectangle().fill(Color.borderStrong).frame(height: 1) }
        .accessibilityElement(children: .contain)
    }
}

/// Save as template…, grey with nothing written: a tap then says why.
struct SaveTemplateRow: View {
    let canSave: Bool
    let save: () -> Void

    var body: some View {
        Button(action: save) {
            HStack(spacing: 12) {
                Icon(.filePlus)
                Text("Save as template…")
                    .nimbraText(.bodyMedium)
            }
            .foregroundStyle(canSave ? Color.accent : Color.textFaint)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(.horizontal, 20)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
    }
}
