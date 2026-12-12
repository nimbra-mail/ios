import SwiftUI

/// 08 · Settings · Appearance · Always load images from: the senders and domains whose
/// remote images load although Load remote images is off, when their message passed DMARC.
/// Swiped away, one is no longer trusted. Added from a message's Load images menu.
struct ImagesFromView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let entries = app.preferences.imagesFrom
        List {
            Section {
                if entries.isEmpty {
                    Text("No senders yet.")
                        .nimbraText(.body)
                        .foregroundStyle(Color.textTertiary)
                        .padding(.vertical, 5)
                        .listRowBackground(Color.surfaceHover)
                } else {
                    ForEach(entries, id: \.self) { entry in
                        row(entry)
                    }
                    .onDelete { offsets in
                        let removed = offsets.map { entries[$0] }
                        Task { await app.removeImagesFrom(removed) }
                    }
                    .listRowBackground(Color.surfaceHover)
                    // The kit's rows have their hairline across the whole card.
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                }
            } footer: {
                Text("Only mail that proves it comes from them loads its images. To add a sender, open their message and choose Load images.")
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .padding(.top, 6)
            }
            .listRowSeparatorTint(Color.borderSubtle)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .contentMargins(.top, 4, for: .scrollContent)
        .listSectionSpacing(0)
        .background(Color.surfaceRaised)
        .navigationTitle(Text("Always load images from"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Always load images from")
                    .nimbraText(.headline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .task { await app.loadPreferences() }
    }

    /// A sender's address, or a domain with what it covers.
    private func row(_ entry: String) -> some View {
        let isDomain = !entry.contains("@")
        return HStack(spacing: 12) {
            Icon(isDomain ? .users : .user)
                .foregroundStyle(Color.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entry)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if isDomain {
                    Text("Everyone at this domain")
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { ImagesFromView() }
        .environment(AppModel.sample())
}
