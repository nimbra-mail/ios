import Foundation
import NimbraCore

/// A mail template as its rows show it: the engine's, with the start of its text.
nonisolated struct SavedTemplate: Identifiable, Hashable, Sendable {
    let kept: MailTemplate
    /// The start of its text, on one line.
    let preview: String

    init(_ kept: MailTemplate) {
        self.kept = kept
        preview = String(TemplateText.preview(of: kept.html).prefix(300))
    }

    var id: String { kept.id }
    var name: String { kept.name }

    /// Whether a search finds it, by its name and its subject as on the Mac.
    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || "\(kept.name) \(kept.subject)".localizedStandardContains(query)
    }
}

nonisolated extension TemplateError {
    /// How many templates the engine keeps at most (its `MAX_TEMPLATES`, which the FFI does
    /// not export).
    static let mostTemplates = 100

    /// Why a template was not saved, renamed or put back, said where it was asked.
    var words: String {
        switch self {
        case .Empty: String(localized: "Write something in the message to save it as a template.")
        case .TooLarge: String(localized: "Too large for a template. Take out a picture and try again.")
        case .NoRoom: String(localized: "Your templates have no room left. Delete one in Mailboxes › Templates.")
        case .Full: String(localized: "You can have \(String(Self.mostTemplates)) templates. Delete one in Mailboxes › Templates.")
        case .NameTaken: String(localized: "Another template has this name.")
        case .Failed(let message): message.isEmpty ? String(localized: "That didn’t work") : message
        }
    }
}
