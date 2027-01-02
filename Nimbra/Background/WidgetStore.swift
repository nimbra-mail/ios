import Foundation
import WidgetKit

/// Where the app writes what the widgets show, and has iOS draw them again. Tests and the demo
/// keep it in memory.
struct WidgetStore {
    var secrets: any SharedSecrets
    var reload: () -> Void
    /// Whether there is a widget to write for: without one, nothing of the mail is kept here.
    var isUsed: () async -> Bool

    static let system = WidgetStore(
        secrets: KeychainItems(service: WidgetSnapshot.service),
        reload: { WidgetCenter.shared.reloadAllTimelines() },
        isUsed: { await hasWidgets() }
    )

    static var inMemory: WidgetStore { WidgetStore(secrets: MemorySecrets(), reload: {}, isUsed: { true }) }

    /// Whether any of Nimbra's widgets is on a screen; yes when iOS cannot say. iOS answers on
    /// a queue of its own.
    nonisolated private static func hasWidgets() async -> Bool {
        await withCheckedContinuation { answer in
            WidgetCenter.shared.getCurrentConfigurations { @Sendable result in
                answer.resume(returning: (try? result.get())?.isEmpty != true)
            }
        }
    }

    var snapshot: WidgetSnapshot? { WidgetSnapshot.load(from: secrets) }

    /// Nothing when they show it already: iOS only draws a widget again so many times a day.
    func show(_ snapshot: WidgetSnapshot?) {
        guard snapshot != self.snapshot else { return }
        WidgetSnapshot.save(snapshot, to: secrets)
        reload()
    }
}
