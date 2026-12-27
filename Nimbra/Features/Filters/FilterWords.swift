import Foundation
import NimbraCore

/// A filter in words, for its row: what it looks for, and what it does.
nonisolated enum FilterWords {
    /// "From ana or ben, Subject invoice, Has an attachment".
    static func title(_ query: String) -> String {
        let either = " \(String(localized: "or", comment: "Between two values of a filter's field: either is enough.")) "
        return FilterMatch(query: query).lines.map { line in
            let values = line.values.joined(separator: either)
            return switch line.kind {
            case .words: values
            case .attachment: line.kind.name
            default: "\(line.kind.name) \(values)"
            }
        }
        .joined(separator: ", ")
    }

    /// "Skip the inbox, label Finance"; `names` are the account's labels by id, those it does
    /// not have left out.
    static func does(_ filter: MailFilter, names: [String: String]) -> String {
        var parts: [String] = []
        if filter.trash { parts.append(String(localized: "move to Trash")) }
        if filter.archive { parts.append(String(localized: "skip the inbox")) }
        if filter.markRead { parts.append(String(localized: "mark as read")) }
        if filter.star { parts.append(String(localized: "star it")) }
        parts += filter.labelIds.compactMap { names[$0] }.map { String(localized: "label \($0)") }
        if let folder = filter.moveTo.flatMap({ names[$0] }) { parts.append(String(localized: "move to \(folder)")) }
        let line = parts.joined(separator: ", ")
        return line.prefix(1).localizedUppercase + line.dropFirst()
    }

    /// The words picked in a subject, as its sentence has them: “a” or “b”.
    static func either(_ values: [String]) -> String {
        values.map { "“\($0)”" }.joined(separator: " \(String(localized: "or", comment: "Between two values of a filter's field: either is enough.")) ")
    }
}

nonisolated extension FilterMatch.Kind {
    /// The line's label.
    var name: String {
        switch self {
        case .from: String(localized: "From")
        case .to: String(localized: "To")
        case .subject: String(localized: "Subject")
        case .words: String(localized: "Has the words")
        case .without: String(localized: "Doesn’t have")
        case .attachment: String(localized: "Has an attachment")
        }
    }
}
