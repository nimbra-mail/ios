import Foundation
import NimbraCore

/// Templates kept as the engine keeps them (`settings.rs`), for the sample engine and the
/// tests' fake: a name is one line and only one template's, and what does not fit is refused.
nonisolated struct TemplateBook: Sendable {
    static let mostBytes = 1024 * 1024
    static let mostBytesTogether = 2 * mostBytes
    private static let longestName = 100

    var templates: [MailTemplate] = []
    private var made = 0

    init(_ templates: [MailTemplate] = []) {
        self.templates = templates
    }

    func named(_ name: String) -> MailTemplate? {
        let name = Self.name(name).lowercased()
        return templates.first { $0.name.lowercased() == name }
    }

    mutating func save(name: String, untitled: String, subject: String, html: String) throws(TemplateError) -> MailTemplate {
        guard html.utf8.count <= Self.mostBytes else { throw .TooLarge }
        guard TemplateText.isWritten(html) else { throw .Empty }
        let kept = Self.name(name)
        let name = kept.isEmpty ? untitled : kept
        let place = named(name).flatMap { old in templates.firstIndex { $0.id == old.id } }
        let others = templates.indices.filter { $0 != place }.reduce(0) { $0 + templates[$1].html.utf8.count }
        guard others + html.utf8.count <= Self.mostBytesTogether else { throw .NoRoom }
        if let place {
            templates[place] = MailTemplate(id: templates[place].id, name: name, subject: subject, html: html)
            return templates[place]
        }
        guard templates.count < TemplateError.mostTemplates else { throw .Full }
        made += 1
        let template = MailTemplate(id: "template-\(made)", name: name, subject: subject, html: html)
        templates.append(template)
        return template
    }

    mutating func rename(_ id: String, to name: String) throws(TemplateError) {
        let kept = Self.name(name)
        guard !kept.isEmpty else { return }
        if let other = named(kept), other.id != id { throw .NameTaken }
        guard let place = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[place].name = kept
    }

    mutating func delete(_ id: String) -> DeletedTemplate? {
        guard let place = templates.firstIndex(where: { $0.id == id }) else { return nil }
        return DeletedTemplate(place: UInt32(place), template: templates.remove(at: place))
    }

    mutating func restore(_ deleted: DeletedTemplate) throws(TemplateError) {
        let template = deleted.template
        guard named(template.name) == nil else { throw .NameTaken }
        guard templates.count < TemplateError.mostTemplates else { throw .Full }
        let others = templates.reduce(0) { $0 + $1.html.utf8.count }
        guard others + template.html.utf8.count <= Self.mostBytesTogether else { throw .NoRoom }
        templates.insert(template, at: min(Int(deleted.place), templates.count))
    }

    private static func name(_ name: String) -> String {
        String(TemplateText.oneLine(name).prefix(longestName)).trimmingCharacters(in: .whitespaces)
    }
}
