import Foundation
import NimbraCore
import Synchronization
@testable import Nimbra

/// The template calls, kept as the engine keeps them, each change recorded.
nonisolated extension FakeEngine {
    func templates() -> [MailTemplate] {
        let (templates, gate, started) = state.withLock { ($0.templateBook.templates, $0.templatesGate, $0.templatesStarted) }
        started?.yield()
        gate?.wait()
        return templates
    }

    func templateNamed(name: String) -> MailTemplate? {
        state.withLock { $0.templateBook.named(name) }
    }

    func saveTemplate(name: String, untitled: String, subject: String, html: String) throws -> MailTemplate {
        try record("saveTemplate \(name)", "saveTemplate")
        return try state.withLock { try $0.templateBook.save(name: name, untitled: untitled, subject: subject, html: html) }
    }

    func renameTemplate(templateId: String, name: String) throws {
        try record("renameTemplate \(templateId) \(name)", "renameTemplate")
        try state.withLock { try $0.templateBook.rename(templateId, to: name) }
    }

    func deleteTemplate(templateId: String) throws -> DeletedTemplate? {
        try record("deleteTemplate \(templateId)", "deleteTemplate")
        return state.withLock { $0.templateBook.delete(templateId) }
    }

    func restoreTemplate(deleted: DeletedTemplate) throws {
        try record("restoreTemplate \(deleted.template.id)", "restoreTemplate")
        try state.withLock { try $0.templateBook.restore(deleted) }
    }
}
