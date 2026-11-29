import Foundation
import NimbraCore
import UIKit

/// Account pictures, as on the Mac: the one the user chose, else the provider's photo
/// (Gmail's profile, Microsoft Graph's), else the photo on the user's own card in Apple
/// Contacts, else their Gravatar while that source is on. The engine decides which;
/// `accountPhotos` shows what `keptAccountPhoto` gives, decoded once off the main actor.
extension AppModel {
    /// Account pictures are decoded once at this size: the largest account avatar (64 pt) at 3x.
    nonisolated static let accountPhotoPixels: UInt32 = 192

    /// Each account's picture as kept, at once, then the provider asked once a run. Disk,
    /// then network.
    func loadAccountPhotos() async {
        for account in accounts where accountPhotos[account.id] == nil {
            await showKeptPhoto(account.id)
        }
        for account in accounts where !photosAsked.contains(account.id) {
            await askAccountPhoto(account.id)
        }
    }

    /// Asks the provider for the account's photo now, then shows the picture as the engine
    /// keeps it (a chosen one stays first). Network.
    func askAccountPhoto(_ id: Account.ID) async {
        photosAsked.insert(id)
        guard let photo = await engine(for: id, work: { try $0.accountPhoto(accountId: id) }) else {
            // Offline: asked again on the next run.
            photosAsked.remove(id)
            return
        }
        guard accounts.contains(where: { $0.id == id }) else { return }
        // Signed in before Nimbra asked for the photo: signing in again adds it.
        if case .notAllowed = photo { photosNotAllowed.insert(id) } else { photosNotAllowed.remove(id) }
        await showKeptPhoto(id)
    }

    /// Keeps `data` as the account's picture: scaled down first to what the engine takes
    /// (at most 1 MB, 1024 px a side, `AccountPicture`). The picture is never sent anywhere.
    /// A refusal says why in the alert. Disk.
    func chooseAccountPicture(_ id: Account.ID, data: Data) async {
        guard !isChangingPicture else { return }
        isChangingPicture = true
        defer { isChangingPicture = false }
        let kept = await engine(for: id, report: true) { engine -> Bool in
            guard let bytes = AccountPicture.prepared(data) else { throw AccountPicture.unreadable }
            _ = try engine.setAccountPicture(accountId: id, bytes: bytes)
            return true
        }
        guard kept == true else { return }
        await showKeptPhoto(id)
    }

    /// Forgets the picture the user chose: the provider's (or the initials) shows again. Disk.
    func removeAccountPicture(_ id: Account.ID) async {
        guard !isChangingPicture else { return }
        isChangingPicture = true
        defer { isChangingPicture = false }
        guard await engine(for: id, report: true, work: { try $0.clearAccountPicture(accountId: id) }) != nil else { return }
        await showKeptPhoto(id)
    }

    /// Every account's picture read again: Gravatar or Apple Contacts went on or off.
    func reloadAccountPhotos() async {
        for account in accounts {
            await showKeptPhoto(account.id)
        }
    }

    /// Shows the account's picture as the engine keeps it now, and whether one was chosen.
    /// The user's own mail on screen follows it. Disk.
    private func showKeptPhoto(_ id: Account.ID) async {
        let pixels = Self.accountPhotoPixels
        guard let kept = await engine(for: id, work: { engine -> (image: UIImage?, chosen: Bool) in
            let image = try engine.keptAccountPhoto(accountId: id).flatMap { AvatarImage.decoded($0, pixels: pixels) }
            return (image, try engine.chosenAccountPicture(accountId: id) != nil)
        }) else { return }
        guard accounts.contains(where: { $0.id == id }) else { return }
        if kept.chosen { chosenPictures.insert(id) } else { chosenPictures.remove(id) }
        guard accountPhotos[id] !== kept.image else { return }
        accountPhotos[id] = kept.image
        pictures.accountPicturesChanged()
    }
}
