import NimbraCore
import SwiftUI

/// 08 · Settings · Appearance · Profile pictures: where senders' pictures come from, in the
/// order they are tried, each with its switch, reordered with the system's handles as
/// Edit accounts does. A change shows at once; refused, it goes back (the alert says why).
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
            } header: {
                SectionHeader("SOURCES")
                    .padding(.leading, -20)
            } footer: {
                Text("Drag to change the order. The first source with a picture is used.")
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .padding(.leading, -16)
            }
            .listRowSeparatorTint(Color.borderSubtle)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .environment(\.editMode, .constant(.active))
        .background(Color.surfaceRaised)
        .navigationTitle(Text("Profile pictures"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Profile pictures")
                    .nimbraText(.headline)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .task { await app.loadAvatarSources() }
    }

    private func row(_ source: AvatarSource) -> some View {
        let isOn = Binding {
            source.enabled
        } set: { enabled in
            Task { await app.setAvatarSource(source.id, enabled: enabled) }
        }
        return HStack(spacing: 12) {
            Icon(source.id.icon).foregroundStyle(Color.accentColor)
            Text(source.id.title)
                .nimbraText(.body)
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(isOn: isOn) { Text(source.id.title) }
                .labelsHidden()
                .tint(Color.accentColor)
        }
        .accessibilityRepresentation {
            Toggle(isOn: isOn) { Text(source.id.title) }
        }
    }
}

#Preview {
    NavigationStack { ProfilePicturesView() }
        .environment(AppModel.sample())
}
