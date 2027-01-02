import AppIntents

/// The Space a widget shows, chosen on each one (Edit Widget in its menu), or every account.
nonisolated struct WidgetSpace: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Space"
    static let defaultQuery = WidgetSpaces()
    /// Every account, in any Space.
    static let all = WidgetSpace(id: "", name: String(localized: "All accounts"))

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

/// The Spaces to choose from, as the app wrote them last.
nonisolated struct WidgetSpaces: EntityQuery {
    private var spaces: [WidgetSpace] {
        let kept = WidgetSnapshot.load(from: KeychainItems(service: WidgetSnapshot.service))
        return [.all] + (kept?.spaces ?? []).map { WidgetSpace(id: $0.id, name: $0.name) }
    }

    /// One that cannot be read now stays chosen, for when it can.
    func entities(for ids: [String]) async throws -> [WidgetSpace] {
        let spaces = spaces
        return ids.map { id in spaces.first { $0.id == id } ?? WidgetSpace(id: id, name: String(localized: "Space")) }
    }

    func suggestedEntities() async throws -> [WidgetSpace] { spaces }

    func defaultResult() async -> WidgetSpace? { .all }
}
