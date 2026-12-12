import Foundation

/// A choice of "Always from": a sender's address, or their whole domain, as the engine keeps
/// it in `Preferences.imagesFrom` (`imagesEntry`).
nonisolated struct ImagesSource: Hashable, Sendable {
    /// The address in lower case, or the domain.
    let entry: String
    let wholeDomain: Bool
}
