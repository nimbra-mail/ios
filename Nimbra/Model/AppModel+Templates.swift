import Foundation
import NimbraCore

/// Mail templates, as on the Mac (its `templates.rs`): a subject and a message saved to start
/// others from, never with recipients, attachments, a signature or a quote. The engine keeps
/// them with the settings, one list for every account and Space, and a settings backup
/// carries them.
extension AppModel {
    /// Reads the list: as Mailboxes, the page or Compose opens, after a change and after a
    /// settings backup is imported. A read overtaken by a later one changes nothing. Memory.
    func loadTemplates() async {
        templatesRevision += 1
        let revision = templatesRevision
        guard let kept = await engine(work: { $0.templates().map(SavedTemplate.init) }), revision == templatesRevision else { return }
        templates = kept
    }

    // MARK: Changing

    /// Whether saving under `name` would replace a template: left empty, it is Untitled, which
    /// may be there already. Memory.
    func replacesTemplate(named name: String) async -> Bool {
        let name = Self.nameToKeep(name)
        return await engine { $0.templateNamed(name: name) != nil } ?? false
    }

    /// Saves what is written in a message, and its subject, as a template: its name as kept.
    /// One of that name is replaced, in its place, when the person was told (`replacing`); else
    /// nothing is saved, and it is refused as `NameTaken`. Disk.
    func saveTemplate(named name: String, of composer: Composer, replacing: Bool = false) async -> Result<String, TemplateError> {
        let untitled = String(localized: "Untitled")
        let wanted = Self.nameToKeep(name)
        let (subject, html) = (composer.subject, composer.written)
        return await changeTemplates { engine in
            if !replacing, engine.templateNamed(name: wanted) != nil { throw TemplateError.NameTaken }
            return try engine.saveTemplate(name: name, untitled: untitled, subject: subject, html: html).name
        }
    }

    /// The name a template is saved under: Untitled when left empty.
    private static func nameToKeep(_ name: String) -> String {
        TemplateText.oneLine(name).isEmpty ? String(localized: "Untitled") : name
    }

    /// Renames a template; an empty name changes nothing. Disk.
    func renameTemplate(_ id: String, to name: String) async -> Result<Void, TemplateError> {
        await changeTemplates { try $0.renameTemplate(templateId: id, name: name) }
    }

    /// Deletes a template, and gives it back for Undo (`restoreTemplate`). Disk.
    func deleteTemplate(_ id: String) async -> Result<DeletedTemplate?, TemplateError> {
        await changeTemplates { try $0.deleteTemplate(templateId: id) }
    }

    /// Puts a deleted template back in its place. Disk.
    func restoreTemplate(_ deleted: DeletedTemplate) async -> Result<Void, TemplateError> {
        await changeTemplates { try $0.restoreTemplate(deleted: deleted) }
    }

    /// Makes a change, then reads the list again. A refusal is said where it was asked, not in
    /// an alert.
    private func changeTemplates<T: Sendable>(_ change: @escaping @Sendable (any MailEngine) throws -> T) async -> Result<T, TemplateError> {
        let done = await engine { engine -> Result<T, TemplateError> in
            do {
                return .success(try change(engine))
            } catch {
                return .failure(error as? TemplateError ?? .Failed(message: MailError(error).message))
            }
        }
        await loadTemplates()
        return done ?? .failure(.Failed(message: ""))
    }

    // MARK: In a settings backup

    /// The templates importing a backup adds, as the Mac's dialog says it; nil for none.
    nonisolated static func addedTemplates(_ review: BackupReview) -> String? {
        guard review.templates > 0 else { return nil }
        return String(localized: "It adds \(Int(review.templates)) templates to yours.", comment: "Settings › Backup › Import.")
    }

    /// The templates an import left out, to follow its sentence; empty for none.
    nonisolated static func leftOutTemplates(_ review: BackupReview) -> String {
        guard review.templatesLeftOut > 0 else { return "" }
        return " " + String(localized: "\(Int(review.templatesLeftOut)) templates could not be added.", comment: "Settings › Backup, after importing.")
    }
}

extension Composer {
    /// Something is written in the message itself, a picture too: not its signature, its quote
    /// or its fields.
    var isWritten: Bool {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        // A reopened draft has its text only once it is edited.
        return TemplateText.isWritten(written)
    }

    /// What Save as template suggests: the subject, else the first line.
    var templateName: String {
        let subject = TemplateText.oneLine(subject)
        if !subject.isEmpty { return String(subject.prefix(100)) }
        let lines = TemplateText.text(of: written).split(separator: "\n").map { TemplateText.oneLine(String($0)) }
        return String((lines.first { !$0.isEmpty } ?? "").prefix(100))
    }

    /// A template's subject, only when this message has none: a reply keeps its "Re:".
    func takeSubject(of template: MailTemplate) {
        if subject.trimmingCharacters(in: .whitespaces).isEmpty, !template.subject.isEmpty { subject = template.subject }
    }

    /// Starts a new message from a template: its message goes in through the editor's page, so
    /// what is sent is what is shown.
    func start(from template: MailTemplate) {
        takeSubject(of: template)
        self.template = template.html
    }
}
