import SwiftUI

/// A List Row with the kit's Switch: the system toggle in the accent, named by the row's
/// title for VoiceOver.
struct SettingsToggleRow: View {
    let title: Text
    var icon: NimbraIcon?
    var divider = true
    /// The icon's slot among account rows (`ListRow.iconSlot`).
    var iconSlot: CGFloat?
    @Binding var isOn: Bool

    var body: some View {
        ListRow(title, icon: icon, divider: divider, iconSlot: iconSlot) {
            Toggle(isOn: $isOn) { title }
                .labelsHidden()
                .tint(Color.accentColor)
        }
        .accessibilityRepresentation {
            Toggle(isOn: $isOn) { title }
        }
    }
}
