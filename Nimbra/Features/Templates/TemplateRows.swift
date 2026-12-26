import SwiftUI

/// The templates a shelf shows, in Compose's panel and on the Templates page: a tap chooses
/// one, its More has Rename and Delete template, and a deleted one's place has Undo.
struct TemplateRows: View {
    let shelf: TemplateShelf
    /// How much of each message shows under its name: a line in the panel, two on the page.
    let previewLines: Int
    /// What a deletion that failed says.
    let failed: (String) -> Void
    let choose: (SavedTemplate) -> Void
    @Environment(AppModel.self) private var app
    @State private var renaming: SavedTemplate?

    var body: some View {
        let rows = shelf.rows(of: app.templates)
        VStack(spacing: 0) {
            ForEach(rows) { row in
                Group {
                    switch row {
                    case .template(let template):
                        TemplateRow(
                            template: template, previewLines: previewLines,
                            choose: {
                                shelf.settle()
                                choose(template)
                            },
                            rename: {
                                shelf.settle()
                                renaming = template
                            },
                            delete: {
                                Task {
                                    if let refusal = await shelf.delete(template, in: app) { failed(refusal) }
                                }
                            }
                        )
                    case .deleted(_, let name):
                        DeletedTemplateRow(name: name, refusal: shelf.refusal) { Task { await shelf.undo(in: app) } }
                    }
                }
                .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
                .transition(.opacity)
            }
            if rows.isEmpty {
                Text("No template has this in its name or subject.")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
        }
        .animation(.smooth(duration: 0.25), value: rows.map(\.id))
        .sheet(item: $renaming) { template in
            TemplateNameSheet(job: .rename(template))
        }
    }
}

/// A template: its name, the start of its message, and More.
private struct TemplateRow: View {
    let template: SavedTemplate
    let previewLines: Int
    let choose: () -> Void
    let rename: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(alignment: isTall ? .top : .center, spacing: 0) {
            Button(action: choose) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: template.name)
                        .nimbraText(.bodyMedium)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    if !template.preview.isEmpty {
                        Text(verbatim: template.preview)
                            .nimbraText(isTall ? .subhead : .footnote)
                            .foregroundStyle(Color.textTertiary)
                            .lineLimit(previewLines)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 20)
                .padding(.trailing, 6)
                .padding(.vertical, isTall ? 12 : 8)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Menu {
                Button(action: rename) {
                    Label { Text("Rename") } icon: { Icon(.pencil) }
                }
                Button(role: .destructive, action: delete) {
                    Label { Text("Delete template") } icon: { Icon(.trash) }
                }
            } label: {
                Icon(.more, size: 19)
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // Every row has one: read with whose it is.
            .accessibilityLabel(Text(verbatim: "\(String(localized: "More")), \(template.name)"))
            .padding(.top, isTall ? 5 : 0)
            .padding(.trailing, 10)
        }
        .frame(minHeight: 57)
    }

    private var isTall: Bool { previewLines > 1 }
}

/// In a deleted template's place: that it is gone, and Undo; refused, why.
private struct DeletedTemplateRow: View {
    let name: String
    let refusal: String?
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("“\(name)” deleted")
                    .nimbraText(.body)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                if let refusal {
                    Text(verbatim: refusal)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.accentRose)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: undo) {
                Text("Undo")
                    .nimbraText(.subheadMedium)
                    .fixedSize()
                    .foregroundStyle(Color.accent)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Color.surfaceSelected, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .frame(minHeight: 57)
    }
}
