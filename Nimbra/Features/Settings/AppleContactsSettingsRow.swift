import ContactsUI
import SwiftUI
import UIKit

/// The Apple Contacts row at the top of Settings › Contacts, for what iOS allows (`row`):
/// "Connect Apple Contacts" until access is asked for (the only place it is asked), then
/// the switch and how many cards are kept, with "Choose contacts" for limited access; off
/// in iOS Settings, the way there; restricted, only the line saying so.
struct AppleContactsSettingsRow: View {
    let row: AppleContactsRow
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var picksContacts = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Icon(.circleUser)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Apple Contacts")
                        .nimbraText(.body)
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                    if let status = row.status {
                        status.text
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                switch row.control {
                case .toggle(let isOn):
                    Toggle(isOn: binding(isOn)) { Text("Apple Contacts") }
                        .labelsHidden()
                        .tint(Color.accentColor)
                case .connect, .openSettings, .unavailable:
                    EmptyView()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 50)

            switch row.control {
            case .connect:
                Button {
                    Task { await app.connectSystemContacts() }
                } label: {
                    ListRow(Text("Connect Apple Contacts"), icon: .link, titleColor: .accentColor)
                }
                .buttonStyle(.plain)
            case .openSettings:
                Button(action: openSettings) {
                    ListRow(Text("Open Settings"), icon: .link, titleColor: .accentColor)
                }
                .buttonStyle(.plain)
            case .toggle, .unavailable:
                EmptyView()
            }
            if row.choosesContacts {
                Button {
                    picksContacts = true
                } label: {
                    ListRow(Text("Choose contacts"), icon: .users, titleColor: .accentColor)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
        .animation(.smooth, value: row)
        .contactAccessPicker(isPresented: $picksContacts) { [app] _ in
            Task { @MainActor in await app.systemContactsPickerClosed() }
        }
    }

    private func binding(_ isOn: Bool) -> Binding<Bool> {
        Binding {
            isOn
        } set: { on in
            Task { await app.setSystemContactsOn(on) }
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}
