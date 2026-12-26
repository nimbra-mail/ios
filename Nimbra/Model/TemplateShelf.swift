import Foundation
import NimbraCore

/// One list of templates on screen (Compose's panel, its search, or the Templates page): what
/// is searched in it, and the template deleted there, whose place says so with Undo until
/// something else is done in the list.
@Observable
final class TemplateShelf {
    nonisolated enum Row: Identifiable, Hashable, Sendable {
        case template(SavedTemplate)
        case deleted(id: String, name: String)

        var id: String {
            switch self {
            case .template(let template): template.id
            case .deleted(let id, _): "deleted-\(id)"
            }
        }
    }

    var query = "" {
        didSet { if query != oldValue { settle() } }
    }
    private(set) var deleted: DeletedTemplate?
    /// Why Undo was refused: said in the row, which stays to try again.
    private(set) var refusal: String?

    /// What the list shows of `templates`, the deleted one's row in its place.
    func rows(of templates: [SavedTemplate]) -> [Row] {
        var rows: [Row] = []
        for (place, template) in templates.enumerated() {
            if let deleted, Int(deleted.place) == place { rows.append(Self.row(deleted)) }
            if template.matches(query) { rows.append(.template(template)) }
        }
        if let deleted, Int(deleted.place) >= templates.count { rows.append(Self.row(deleted)) }
        return rows
    }

    /// Something else is done in the list: what was deleted stays so.
    func settle() {
        deleted = nil
        refusal = nil
    }

    /// Deletes a template at once. Why not, when it could not be.
    func delete(_ template: SavedTemplate, in app: AppModel) async -> String? {
        switch await app.deleteTemplate(template.id) {
        case .success(let gone):
            deleted = gone
            refusal = nil
            return nil
        case .failure(let error):
            return error.words
        }
    }

    /// Undo: the template is back in its place, or the row says why it cannot be.
    func undo(in app: AppModel) async {
        guard let deleted else { return }
        switch await app.restoreTemplate(deleted) {
        case .success: settle()
        case .failure(let error): refusal = error.words
        }
    }

    private static func row(_ deleted: DeletedTemplate) -> Row {
        .deleted(id: deleted.template.id, name: deleted.template.name)
    }
}
