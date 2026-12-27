import Foundation
import NimbraCore
import Observation

/// A filter's page: a new one, one made from a mail, or one being changed. What it looks for,
/// what it does, how much mail it catches now, and why it could not be saved. `AppModel+Filters`
/// counts and saves it.
@Observable
final class FilterForm: Identifiable {
    let id = UUID()
    let account: Account.ID
    /// Whether the account's mail is in one folder at a time, not under labels.
    let hasFolders: Bool
    /// The filter being changed; nil for a new one.
    let original: MailFilter?
    /// Who sent the mail it is made from, and its subject in words; nil and empty otherwise.
    let sender: String?
    let subject: SubjectWords

    var match: FilterMatch { didSet { if match != oldValue { refusal = nil } } }
    var skipsInbox = false { didSet { refusal = nil } }
    var marksRead = false { didSet { refusal = nil } }
    var stars = false { didSet { refusal = nil } }
    var binsMail = false { didSet { refusal = nil } }
    /// The labels it puts on, or the one folder it moves to.
    var places: [String] = [] { didSet { refusal = nil } }
    /// Do it to the mail already there too.
    var appliesToExisting = false

    /// How much mail it catches now; nil when that is not known.
    var count: Int?
    var isCounting = false
    var refusal: Refusal?
    var isSaving = false

    /// Why a filter is not saved, in the Mac's words.
    enum Refusal: Equatable {
        case needsMatch, cannotUse, needsAction, tooMany, notSaved

        init(_ problem: FilterProblem) {
            self = switch problem {
            case .notASearch, .matchesEverything: .needsMatch
            case .onlyGmailKnows: .cannotUse
            case .noAction: .needsAction
            case .tooMany: .tooMany
            }
        }

        var text: String {
            switch self {
            case .needsMatch: String(localized: "Add something mail must have to match.")
            case .cannotUse: String(localized: "A filter can’t use this search. Take out what only Gmail’s search knows, or make it shorter.")
            case .needsAction: String(localized: "Choose something for the filter to do.")
            case .tooMany: String(localized: "An account keeps at most 200 filters.")
            case .notSaved: String(localized: "The filter could not be saved. Try again.")
            }
        }
    }

    /// The most the engine counts.
    nonisolated static let mostCounted = 500

    /// A new filter, with an empty From line.
    init(account: Account) {
        self.account = account.id
        hasFolders = !account.kind.hasLabels
        original = nil
        sender = nil
        subject = SubjectWords("")
        match = FilterMatch(lines: [.init(kind: .from)])
    }

    /// A new filter for mail like one: its sender, and its subject's words to pick.
    init(account: Account, sender: String, subject: String) {
        self.account = account.id
        hasFolders = !account.kind.hasLabels
        original = nil
        self.sender = sender
        self.subject = SubjectWords(subject)
        var lines = [FilterMatch.Line(kind: .from, values: [sender])]
        if !self.subject.isEmpty { lines.append(.init(kind: .subject)) }
        match = FilterMatch(lines: lines)
    }

    /// A filter to change.
    init(account: Account, changing filter: MailFilter) {
        self.account = account.id
        hasFolders = !account.kind.hasLabels
        original = filter
        sender = nil
        subject = SubjectWords("")
        match = FilterMatch(query: filter.query)
        skipsInbox = filter.archive
        marksRead = filter.markRead
        stars = filter.star
        binsMail = filter.trash
        places = filter.labelIds + [filter.moveTo].compactMap(\.self)
        // Moved to a label (a filter of another app's): labelled, and out of the inbox.
        if !hasFolders, filter.moveTo != nil { skipsInbox = true }
    }

    var isNew: Bool { original == nil }
    var isFromMail: Bool { sender != nil }

    /// The engine's search. One left as it was keeps its own words.
    var query: String {
        if let original, FilterMatch(query: original.query).query == match.query { return original.query }
        return match.query
    }

    /// The filter as it is saved: without the labels or folder that are gone (`known`: the
    /// account's, empty when they could not be read).
    func filter(known: Set<String>) -> MailFilter {
        let places = binsMail ? [] : places.filter { known.isEmpty || known.contains($0) }
        return MailFilter(
            id: original?.id ?? "", query: query, archive: skipsInbox && !binsMail && !(hasFolders && !places.isEmpty), markRead: marksRead, star: stars,
            labelIds: hasFolders ? [] : places, moveTo: hasFolders ? places.first : nil, trash: binsMail, madeMs: original?.madeMs ?? 0
        )
    }

    /// Whether the count offers to do it to the mail already there: not when it looks for nothing.
    var offersExisting: Bool { count != 0 && !query.isEmpty }

    // MARK: Lines

    /// The lines that can be added: each kind but one with an empty line waiting.
    var addable: [FilterMatch.Kind] {
        FilterMatch.Kind.allCases.filter { kind in
            !match.lines.contains { $0.kind == kind && (!kind.repeats || $0.isEmpty) }
        }
    }

    /// Adds a line, and gives it back for the cursor to go in.
    @discardableResult
    func add(_ kind: FilterMatch.Kind) -> FilterMatch.Line.ID {
        let line = FilterMatch.Line(kind: kind)
        match.lines.append(line)
        return line.id
    }

    func remove(_ line: FilterMatch.Line.ID) {
        match.lines.removeAll { $0.id == line }
    }

    // MARK: From a mail

    /// The domain of who sent it.
    var domain: String? { sender?.split(separator: "@").last.map(String.init).flatMap { $0 == sender ? nil : $0 } }

    /// The domain as a value: with its @, as the engine looks for it anywhere in an address
    /// ("mail.com" is in "gmail.com" too).
    private var domainValue: String? { domain.map { "@\($0)" } }

    /// Whether a line has the whole domain.
    func hasDomain(_ line: FilterMatch.Line) -> Bool {
        domainValue.map { domain in line.values.contains { $0.caseInsensitiveCompare(domain) == .orderedSame } } ?? false
    }

    /// Everyone of the sender's domain in the address's place, and back.
    func toggleDomain(in id: FilterMatch.Line.ID) {
        guard let sender, let domain = domainValue, let index = match.lines.firstIndex(where: { $0.id == id }) else { return }
        let (old, new) = hasDomain(match.lines[index]) ? (domain, sender) : (sender, domain)
        var values = match.lines[index].values
        if let at = values.firstIndex(where: { $0.caseInsensitiveCompare(old) == .orderedSame }) { values[at] = new } else { values.append(new) }
        match.lines[index].values = values
    }

    func tapWord(_ word: Int, in id: FilterMatch.Line.ID) {
        guard let index = match.lines.firstIndex(where: { $0.id == id }) else { return }
        match.lines[index].keep()
        match.lines[index].values = subject.tapping(word, values: match.lines[index].values)
    }
}
