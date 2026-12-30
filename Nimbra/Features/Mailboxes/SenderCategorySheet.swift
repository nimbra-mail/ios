import NimbraCore
import SwiftUI

extension View {
    /// "Always show in…" for the sender of a thread, once `thread` is set: read from the
    /// engine, then its sheet.
    func sortsSender(_ thread: Binding<MailThread.ID?>) -> some View {
        modifier(SortsSender(thread: thread))
    }
}

private struct SortsSender: ViewModifier {
    @Binding var thread: MailThread.ID?
    @Environment(AppModel.self) private var app
    @State private var shown: Shown?

    struct Shown: Identifiable {
        let id = UUID()
        let sender: SenderSorting
    }

    func body(content: Content) -> some View {
        content
            .task(id: thread) {
                guard let id = thread else { return }
                let sender = await app.senderSorting(id)
                guard !Task.isCancelled else { return }
                thread = nil
                shown = sender.map { Shown(sender: $0) }
            }
            .sheet(item: $shown) { SenderCategorySheet(sender: $0.sender) }
    }
}

/// Where a sender's mail is shown from now on: Automatic first, the one chosen now ticked.
struct SenderCategorySheet: View {
    let sender: SenderSorting
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 0) {
                    Text("Always show in…")
                        .nimbraText(.headline)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: sender.address)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.vertical, 4)

                GroupCard {
                    row(nil, divider: false)
                    ForEach(sender.choices, id: \.self) { row($0, divider: true) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheetFits(height)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
    }

    private func row(_ category: InboxCategory?, divider: Bool) -> some View {
        let isChosen = category == sender.chosen
        let title = category?.title(in: sender.style) ?? "Automatic"
        return Button {
            dismiss()
            if !isChosen { Task { await app.alwaysShow(sender, in: category) } }
        } label: {
            ListRow(Text(title), divider: divider) {
                if isChosen { Icon(.check, size: 18).foregroundStyle(Color.accent) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
