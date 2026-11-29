import Foundation
import NimbraCore

/// Settings › Appearance › Profile pictures: where senders' pictures come from, in the
/// order they are tried, each on or off. A change shows at once, is kept by the engine,
/// and the pictures on screen are looked up again; refused, the engine's own order comes
/// back and the alert says why.
extension AppModel {
    /// Apple Contacts is on, so its source can show anything. Not yet on iOS: Apple
    /// Contacts comes with its switch in Settings › Privacy & Security.
    var appleContactsAreOn: Bool { false }

    /// Reads the sources the engine keeps. Memory.
    func loadAvatarSources() async {
        if let read = await engine(work: { $0.avatarSources() }) { avatarSources = read }
    }

    /// Turns a source on or off.
    func setAvatarSource(_ id: AvatarSourceId, enabled: Bool) async {
        guard let index = avatarSources.firstIndex(where: { $0.id == id }), avatarSources[index].enabled != enabled else { return }
        avatarSources[index].enabled = enabled
        await saveAvatarSources()
    }

    /// Moves the sources at `source` before `destination`, as a list's reorder hands them over.
    func moveAvatarSources(from source: IndexSet, to destination: Int) async {
        let before = avatarSources
        avatarSources.move(fromOffsets: source, toOffset: destination)
        guard avatarSources != before else { return }
        await saveAvatarSources()
    }

    /// Writes the sources as they are now, after any write still on its way, so the engine
    /// ends with the last change made.
    private func saveAvatarSources() async {
        avatarSourcesEdits += 1
        let edit = avatarSourcesEdits
        let previous = avatarSourcesWrite
        let write = Task { () async -> Bool in
            _ = await previous?.value
            let sources = self.avatarSources
            return await self.engine(report: true, work: { try $0.setAvatarSources(sources: sources) }) != nil
        }
        avatarSourcesWrite = write
        if await write.value {
            pictures.sourcesChanged(avatarSources)
        } else if edit == avatarSourcesEdits {
            await loadAvatarSources()
        }
    }
}
