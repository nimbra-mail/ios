import Foundation

/// After handling an email (Settings › Reading): where an open conversation goes once Done,
/// Snooze, Move to trash or Report spam took it away. The iPhone's: beside a list, the next
/// one always takes its place. Kept on this device.
nonisolated enum AfterHandling: String, CaseIterable, Identifiable, Sendable {
    case list
    /// The one below in the list it was opened from; back to the list after the last.
    case next

    var id: Self { self }

    /// The `@AppStorage` key.
    static let key = "AfterHandling"
    static let byDefault = list

    var label: LocalizedStringResource {
        switch self {
        case .list: "Back to the list"
        case .next: "Open the next one"
        }
    }
}
