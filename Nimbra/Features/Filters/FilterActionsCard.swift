import SwiftUI

/// What a filter does: a switch for each, and the labels it puts on (or the folder it moves
/// to). Move to Trash leaves no use for the inbox or a label, nor a folder for the inbox.
struct FilterActionsCard: View {
    @Bindable var form: FilterForm
    let pickPlaces: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        GroupCard {
            if !movesToFolder {
                SettingsToggleRow(
                    title: Text("Skip the inbox"), icon: .archive, divider: false,
                    isOn: Binding { form.skipsInbox && !form.binsMail } set: { form.skipsInbox = $0 }
                )
                .disabled(form.binsMail)
                .opacity(form.binsMail ? 0.4 : 1)
            }
            SettingsToggleRow(title: Text("Mark as read"), icon: .mailOpen, divider: !movesToFolder, isOn: $form.marksRead)
            SettingsToggleRow(title: Text("Star it"), icon: .star, isOn: $form.stars)
            places
                .disabled(form.binsMail)
                .opacity(form.binsMail ? 0.4 : 1)
            SettingsToggleRow(title: Text("Move to Trash"), icon: .trash, isOn: $form.binsMail)
        }
        .animation(.smooth(duration: 0.25), value: movesToFolder)
        .animation(.smooth(duration: 0.25), value: form.binsMail)
    }

    private var movesToFolder: Bool { form.hasFolders && !names.isEmpty }

    /// The labels picked that are there; all of them while the account's are not known.
    private var names: [String] {
        let all = app.labelNames(form.account)
        return form.places.compactMap { all[$0] }
    }

    private var places: some View {
        Button(action: pickPlaces) {
            HStack(spacing: 12) {
                Icon(form.hasFolders ? .folder : .tag).foregroundStyle(Color.accent)
                VStack(alignment: .leading, spacing: 2) {
                    (form.hasFolders ? Text("Move to folder") : Text("Apply labels"))
                        .nimbraText(.body)
                        .foregroundStyle(Color.textPrimary)
                    if app.hasLostPlace(form.places, in: form.account) {
                        Text("That label or folder is gone. Edit the filter to pick another.")
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.accentRose)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                ListRowValue(names.isEmpty ? Text("None") : Text(verbatim: names.joined(separator: ", ")))
                ListRowChevron()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(minHeight: 50)
            .contentShape(.rect)
            .overlay(alignment: .top) { VStack(spacing: 0) { Divider().overlay(Color.borderSubtle) } }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
