import NimbraCore
import SwiftUI

/// Settings › an account › Mailbox behaviors: the folders it uses for Archive, Trash, Spam,
/// Sent and Drafts, each the server's own or one picked here; on Gmail, a label archiving
/// adds. Picking a folder for Trash or Spam asks first: emptying it deletes what is in it.
struct RoleFoldersView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app
    @State private var folders: RoleFolders?
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var asking: Ask?

    /// A folder picked for Trash or Spam, waiting for a yes.
    private struct Ask: Equatable {
        let role: FolderRole
        let folder: RoleFolders.Choice
    }

    /// A menu's choice: a folder, or (nil) the server's own.
    private struct Option: Identifiable, Hashable {
        let folder: RoleFolders.Choice?
        var id: String { folder?.id ?? "" }
    }

    var body: some View {
        SettingsScreen(title: Text("Mailbox behaviors")) {
            if let folders {
                GroupCard {
                    ForEach(Array(folders.roles.enumerated()), id: \.element.role) { index, folder in
                        row(folder.role, in: folders, divider: index > 0)
                    }
                }
                .disabled(isSaving)
                if folders.isGmail {
                    GroupFootnote("Archiving can also add a label. Gmail keeps its own Trash, Spam, Sent and Drafts.")
                }
                notes(folders)
            } else if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                GroupFootnote("Something went wrong. Try again.")
            }
        }
        .task { await load() }
        .alert(
            asking.map(Self.question) ?? Text(verbatim: ""),
            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking
        ) { ask in
            Button("Cancel", role: .cancel) {}
            Button(ask.role == .spam ? "Use as Spam" : "Use as Trash", role: .destructive) { use(ask.folder, for: ask.role) }
        } message: { _ in
            Text("Emptying it deletes everything in this folder for good.")
        }
    }

    private func row(_ role: FolderRole, in folders: RoleFolders, divider: Bool) -> some View {
        SettingsMenuRow(
            title: Text(Self.title(role)), icon: Self.icon(role), divider: divider,
            options: [Option(folder: nil)] + folders.offered(role).map { Option(folder: $0) },
            selection: Binding {
                Option(folder: folders.picked(role))
            } set: { option in
                guard option.folder != folders.picked(role) || folders.isMissing(role) else { return }
                if let folder = option.folder, RoleFolders.isEmptied(role) {
                    asking = Ask(role: role, folder: folder)
                } else {
                    use(option.folder, for: role)
                }
            }
        ) { option in
            if let folder = option.folder { Text(verbatim: folder.name) } else { Self.serverOwn(role, in: folders) }
        }
    }

    /// Under the card: the jobs whose picked folder is gone, and those whose picked folder
    /// is emptied for good.
    @ViewBuilder
    private func notes(_ folders: RoleFolders) -> some View {
        let roles = folders.roles.map(\.role)
        ForEach(roles.filter(folders.isMissing), id: \.self) { role in
            GroupFootnote(Self.note(role, "The folder picked is gone from the server, so its default is used."))
        }
        ForEach(roles.filter { RoleFolders.isEmptied($0) && folders.picked($0) != nil }, id: \.self) { role in
            GroupFootnote(Self.note(role, "Emptying it deletes everything in this folder for good."))
        }
    }

    private func load() async {
        folders = await app.roleFolders(accountID)
        isLoading = false
    }

    private func use(_ folder: RoleFolders.Choice?, for role: FolderRole) {
        isSaving = true
        Task {
            await app.setRoleFolder(folder?.id, for: role, in: accountID)
            await load()
            isSaving = false
        }
    }

    /// The server's own folder as a choice: its name when it is known.
    private static func serverOwn(_ role: FolderRole, in folders: RoleFolders) -> Text {
        if folders.isGmail { return Text("All Mail") }
        return folders.serverName(role).map { Text("\($0) (default)") } ?? Text("Server default")
    }

    private static func question(_ ask: Ask) -> Text {
        ask.role == .spam ? Text("Use “\(ask.folder.name)” as Spam?") : Text("Use “\(ask.folder.name)” as Trash?")
    }

    /// "Trash · Emptying it…": which job a note is about.
    private static func note(_ role: FolderRole, _ words: LocalizedStringResource) -> Text {
        Text(verbatim: "\(String(localized: title(role))) · \(String(localized: words))")
    }

    private static func title(_ role: FolderRole) -> LocalizedStringResource {
        switch role {
        case .archive: "Archive"
        case .trash: "Trash"
        case .spam: "Spam"
        case .sent: "Sent"
        case .drafts: "Drafts"
        }
    }

    private static func icon(_ role: FolderRole) -> NimbraIcon {
        switch role {
        case .archive: .archive
        case .trash: .trash
        case .spam: .ban
        case .sent: .send
        case .drafts: .draft
        }
    }
}

#Preview {
    NavigationStack { RoleFoldersView(accountID: SampleData.personal.id) }
        .environment(AppModel.sample())
}
