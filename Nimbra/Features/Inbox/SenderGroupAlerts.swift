import AuthenticationServices
import SwiftUI

extension View {
    /// What a group's menu in the list `key` asks: before Done, Delete and Delete forever,
    /// and where to move it. Back in the list, the open group is closed.
    func senderGroupAlerts(_ key: ListingKey?) -> some View {
        modifier(SenderGroupAlerts(key: key))
    }
}

private struct SenderGroupAlerts: ViewModifier {
    let key: ListingKey?
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    func body(content: Content) -> some View {
        content
            .onAppear {
                if let key { app.closeSenderGroup(in: key) }
            }
            .alert(title, isPresented: isPresent(\.groupAsk), presenting: asked(app.groupAsk)) { ask in
                Button(action(ask.kind), role: ask.kind == .done ? nil : .destructive) {
                    Task { await app.confirmGroup(ask) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { ask in
                message(ask)
            }
            .alert("One more permission", isPresented: isPresent(\.groupNeedsAccess), presenting: asked(app.groupNeedsAccess)) { ask in
                Button("Continue") {
                    Task { await app.allowGroupDelete(ask, authenticate: webAuthenticationSession.authenticator) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Deleting for good needs Google’s full mail access, which Nimbra does not ask for until it is needed. Nothing is deleted until you allow it.")
            }
            .sheet(item: labelling) { LabelsSheet(request: $0) }
    }

    /// Only the list the group is in asks: others stay up behind it.
    private func asked(_ ask: GroupAsk?) -> GroupAsk? {
        ask?.ref.key == key ? ask : nil
    }

    private var title: Text {
        let count = app.groupAsk?.ids.count ?? 0
        return switch app.groupAsk?.kind {
        case .done: Text("Mark \(count) conversations as done?")
        case .trash: Text("Move \(count) conversations to Trash?")
        case .deleteForever, nil: Text("Delete \(count) conversations forever? This can’t be undone.")
        }
    }

    private func action(_ kind: GroupAsk.Kind) -> LocalizedStringKey {
        switch kind {
        case .done: "Mark done"
        case .trash: "Move to trash"
        case .deleteForever: "Delete forever"
        }
    }

    private func message(_ ask: GroupAsk) -> Text {
        var lines: [String] = []
        if ask.starred > 0 { lines.append(String(localized: "\(ask.starred) of them are starred.")) }
        if ask.more { lines.append(String(localized: "Older conversations with this sender stay.")) }
        return Text(verbatim: lines.joined(separator: " "))
    }

    private func isPresent(_ value: ReferenceWritableKeyPath<AppModel, GroupAsk?>) -> Binding<Bool> {
        Binding(get: { asked(app[keyPath: value]) != nil }, set: { if !$0, asked(app[keyPath: value]) != nil { app[keyPath: value] = nil } })
    }

    private var labelling: Binding<LabelRequest?> {
        Binding(
            get: { app.groupLabelling.flatMap { app.groupLabellingRef?.key == key ? $0 : nil } },
            set: { if app.groupLabellingRef?.key == key { app.groupLabelling = $0 } }
        )
    }
}
