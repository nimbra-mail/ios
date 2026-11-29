import NimbraCore
import SwiftUI

/// 08 · Settings · Appearance · Profile Pictures: where senders' pictures come from, in the
/// order they are tried, each with its switch, reordered with the system's handles as
/// Edit accounts does. A change shows at once; refused, it goes back (the alert says why).
/// Settings loads the sources when it opens.
struct ProfilePicturesView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            Section {
                ForEach(app.avatarSources, id: \.id) { source in
                    row(source)
                }
                .onMove { source, destination in
                    Task { await app.moveAvatarSources(from: source, to: destination) }
                }
                .listRowBackground(Color.surfaceHover)
                // The kit's rows have their hairline across the whole card.
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            }
            .listRowSeparatorTint(Color.borderSubtle)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .contentMargins(.top, 4, for: .scrollContent)
        .listSectionSpacing(0)
        .environment(\.editMode, .constant(.active))
        .background(Color.surfaceRaised)
        .navigationTitle(Text("Profile Pictures"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Profile Pictures")
                    .nimbraText(.headline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    /// The kit's Source Row: icon, title, what the source shows and reveals, the switch;
    /// the list adds the reorder handle.
    private func row(_ source: AvatarSource) -> some View {
        let isOn = Binding {
            source.enabled
        } set: { enabled in
            Task { await app.setAvatarSource(source.id, enabled: enabled) }
        }
        return HStack(spacing: 12) {
            Icon(source.id.icon).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.id.title)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                detail(source.id)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(isOn: isOn) { Text(source.id.title) }
                .labelsHidden()
                .tint(Color.accentColor)
        }
        .padding(.vertical, 5)
        .accessibilityRepresentation {
            Toggle(isOn: isOn) { Text(source.id.title) }
                .accessibilityHint(detail(source.id))
        }
    }

    /// What the source shows and reveals; Apple Contacts says how to make it show anything.
    private func detail(_ id: AvatarSourceId) -> Text {
        guard id == .apple, !app.appleContactsAreOn else { return Text(id.detail) }
        return Text(id.detail) + Text(verbatim: " ") + Text("Turn on Apple Contacts in Settings › Privacy & Security to use it.")
    }
}

#Preview {
    let app = AppModel.sample()
    NavigationStack { ProfilePicturesView() }
        .environment(app)
        .task { await app.loadAvatarSources() }
}
