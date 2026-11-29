import Foundation
import NimbraCore
import UIKit

/// The accounts' order and profile photos (06 · Mailboxes · Edit accounts): the order is
/// every list of accounts' (Mailboxes, All inboxes, From), as on the Mac.
extension AppModel {
    // MARK: Order

    /// Moves the accounts at `source` before `destination`, as a list's reorder hands
    /// them over (a place in the list before the move). Shown at once, kept by the engine,
    /// and put back as the engine has it when it refuses (the alert says why).
    func moveAccounts(from source: IndexSet, to destination: Int) async {
        guard let first = source.first, source.count == 1, accounts.indices.contains(first) else { return }
        // The engine takes the place after the move.
        let place = destination > first ? destination - 1 : destination
        guard place != first else { return }
        let id = accounts[first].id
        accounts.move(fromOffsets: source, toOffset: destination)
        await engine(for: id, report: true) { try $0.moveAccount(accountId: id, to: UInt32(place)) }
        await reloadAccounts()
    }

    // MARK: Photos

    /// Account photos are decoded once at this size: the largest account avatar (64 pt) at 3x.
    nonisolated static let accountPhotoPixels: UInt32 = 192

    /// Each account's photo: as kept at once, then as the provider has it now, once per run.
    /// No photo (or none Nimbra may see) leaves the initials. Each is decoded once, on an
    /// engine thread. Disk, then network.
    func loadAccountPhotos() async {
        for account in accounts where accountPhotos[account.id] == nil {
            let id = account.id
            let kept = await engine(for: id) { engine -> UIImage? in
                try engine.keptAccountPhoto(accountId: id).flatMap { AvatarImage.decoded($0, pixels: Self.accountPhotoPixels) }
            }
            if let kept = kept ?? nil { accountPhotos[id] = kept }
        }
        for account in accounts where !photosAsked.contains(account.id) {
            await askAccountPhoto(account.id)
        }
    }

    /// Asks the provider for the account's photo now: once a run, and again when what it
    /// is made from changes. Network.
    func askAccountPhoto(_ id: Account.ID) async {
        photosAsked.insert(id)
        let answer = await engine(for: id) { engine -> (photo: AccountPhoto, image: UIImage?) in
            let photo = try engine.accountPhoto(accountId: id)
            let image: UIImage? = switch photo {
            case .image(let bytes), .unchecked(let bytes): AvatarImage.decoded(bytes, pixels: Self.accountPhotoPixels)
            case .noPhoto, .notAllowed: nil
            }
            return (photo, image)
        }
        guard let answer else {
            // Offline: asked again on the next run.
            photosAsked.remove(id)
            return
        }
        guard accounts.contains(where: { $0.id == id }) else { return }
        switch answer.photo {
        case .image, .unchecked: accountPhotos[id] = answer.image
        case .noPhoto: accountPhotos[id] = nil
        // Signed in before Nimbra asked for the profile: what was kept stays.
        case .notAllowed: break
        }
    }
}
