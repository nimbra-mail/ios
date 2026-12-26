import Foundation
import NimbraCore
import Synchronization

/// The sample's templates, answered as the engine does.
nonisolated extension SampleEngine {
    func templates() -> [MailTemplate] {
        templateBook.withLock { $0.templates }
    }

    func templateNamed(name: String) -> MailTemplate? {
        templateBook.withLock { $0.named(name) }
    }

    func saveTemplate(name: String, untitled: String, subject: String, html: String) throws -> MailTemplate {
        try templateBook.withLock { try $0.save(name: name, untitled: untitled, subject: subject, html: html) }
    }

    func renameTemplate(templateId: String, name: String) throws {
        try templateBook.withLock { try $0.rename(templateId, to: name) }
    }

    func deleteTemplate(templateId: String) throws -> DeletedTemplate? {
        templateBook.withLock { $0.delete(templateId) }
    }

    func restoreTemplate(deleted: DeletedTemplate) throws {
        try templateBook.withLock { try $0.restore(deleted) }
    }
}
