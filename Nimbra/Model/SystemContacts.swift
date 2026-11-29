import Contacts
import Foundation
import NimbraCore
import Observation

/// Apple Contacts, handed to the engine for suggestions, search and pictures, as on the
/// Mac: off until the user turns it on in Settings › Privacy & Security, which is the only
/// time iOS is asked for access. While it is on and allowed, the cards are read at launch,
/// when the app is back in front and once the store has settled after a change. Turned
/// off, or access taken away, the engine forgets them. Nothing is sent anywhere.
@Observable
final class SystemContacts {
    private(set) var access: ContactsAccess
    /// Settings › Privacy & Security's switch, kept on this iPhone, off until turned on:
    /// off, nothing is read and the engine forgets the cards.
    private(set) var isOn: Bool
    /// The last read of the cards failed: Settings offers Try Again.
    private(set) var readFailed = false
    /// iOS is showing its question.
    private(set) var isAsking = false
    /// A read or a write to the engine is under way.
    private(set) var isSyncing = false
    /// How many cards the engine kept after the last sync this run.
    private(set) var kept: Int?

    /// How long the store stays quiet after a change before it is read: changes come in bursts.
    static let settleTime: Duration = .seconds(2)
    /// The switch's key in the app's defaults.
    static let isOnKey = "Contacts.Apple"

    @ObservationIgnored private let source: any ContactSource
    @ObservationIgnored private let clock: AppClock
    /// Where the switch is kept; nil keeps it in memory (the sample mail, previews, tests).
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var host: EngineHost?
    @ObservationIgnored private var myAddresses: Set<String> = []
    @ObservationIgnored private var syncing: Task<Void, Never>?
    /// Asked for while a sync ran: one more follows it, however many asked.
    @ObservationIgnored private(set) var syncAgain = false
    @ObservationIgnored private var settling: Task<Void, Never>?
    /// The engine forgot the cards since access went away, so it is not asked again.
    @ObservationIgnored private var isCleared = false
    /// The last set handed over, to tell whether a sync changed anything.
    @ObservationIgnored private var lastHanded: Int?
    /// After a sync that changed the cards the engine keeps; `forgotten` when it has none now.
    @ObservationIgnored var changed: @MainActor (_ forgotten: Bool) -> Void = { _ in }

    /// `isOn` starts the switch where a demo or a test wants it; otherwise it is what
    /// `defaults` keep, off for someone who never turned it on.
    init(source: any ContactSource, clock: AppClock = .system, defaults: UserDefaults? = nil, isOn: Bool? = nil) {
        self.source = source
        self.clock = clock
        self.defaults = defaults
        access = ContactsAccess(source.status())
        self.isOn = isOn ?? defaults?.object(forKey: Self.isOnKey) as? Bool ?? false
    }

    /// What Settings says under Apple Contacts, with the way to fix it, as on the Mac.
    nonisolated enum Problem: Equatable, Sendable {
        /// Refused in iOS Settings: Open Settings.
        case notAllowed
        /// Not the person's to give (Screen Time, a device profile).
        case unavailable
        /// The cards could not be read: Try Again.
        case readFailed
    }

    var problem: Problem? {
        switch access {
        case .denied: .notAllowed
        case .restricted: .unavailable
        case .notDetermined, .authorized, .limited: isOn && readFailed ? .readFailed : nil
        }
    }

    /// On with the cards the person chose (iOS's limited access): Settings offers to choose
    /// more with the system's picker.
    var choosesContacts: Bool {
        isOn && access == .limited
    }

    /// The switch can be turned on: iOS has not refused. It can always be turned off.
    var canTurnOn: Bool {
        access != .denied && access != .restricted
    }

    /// The cards are read and handed to the engine: allowed, and switched on.
    var isReading: Bool {
        access.canRead && isOn
    }

    /// The engine the cards go to, once it is open.
    func attach(_ host: EngineHost) {
        self.host = host
    }

    /// The accounts' addresses, which mark the user's own card.
    func use(myAddresses: [String]) {
        self.myAddresses = Set(myAddresses.map(SystemContact.normalized))
    }

    /// Reads again what iOS allows: it changes in Settings while the app is away.
    func refreshAccess() {
        access = ContactsAccess(source.status())
    }

    /// The switch. On asks iOS for access the first time (its question, nothing before),
    /// and stays off when access is refused; off forgets the cards in the engine.
    func setOn(_ on: Bool) async {
        guard on != isOn else { return }
        refreshAccess()
        if on {
            guard canTurnOn else { return }
            if access == .notDetermined {
                isAsking = true
                _ = try? await source.requestAccess()
                isAsking = false
                refreshAccess()
                guard access.canRead else { return }
            }
        }
        isOn = on
        readFailed = false
        defaults?.set(on, forKey: Self.isOnKey)
        await sync()
    }

    /// Try Again, after a read that failed.
    func retry() async {
        readFailed = false
        await sync()
    }

    /// Clear in Privacy & Security, or signing out of the last account: the engine forgets
    /// the cards and the switch goes off, as on the Mac.
    func reset() async {
        isOn = false
        readFailed = false
        defaults?.set(false, forKey: Self.isOnKey)
        isCleared = false
        await sync()
    }

    /// How many cards the engine keeps, when no sync this run has said yet. Disk.
    func loadKept() async {
        guard kept == nil, let host else { return }
        guard let count = try? await host.call({ try $0.systemContactsCount() }), kept == nil else { return }
        kept = Int(count)
    }

    /// The person picked more cards (`contactAccessPicker`), which only reports the ones
    /// added: read them all again.
    func pickerClosed() async {
        await sync()
    }

    /// Hands the engine the cards as they are now, or has it forget them when access is
    /// gone. A sync asked for while one runs follows it once.
    func sync() async {
        syncAgain = true
        let task = syncing ?? startSyncing()
        await task.value
    }

    /// The store changed: it is read once it has been quiet for `settleTime`.
    func storeChanged() {
        settling?.cancel()
        settling = Task {
            do {
                try await clock.sleep(Self.settleTime)
            } catch {
                return
            }
            await sync()
        }
    }

    /// Syncs, then follows the store's changes until the task is cancelled.
    func keepCurrent() async {
        // Off, nothing is read and nothing is written, as on the Mac. On, the cards are read
        // (or forgotten, when access was taken away in iOS Settings).
        guard isOn else { return }
        await withDiscardingTaskGroup { group in
            group.addTask { await self.watchChanges() }
            await sync()
        }
    }

    /// Returns once nothing waits or runs.
    func settled() async {
        while true {
            if let settling, !settling.isCancelled {
                await settling.value
                if self.settling == settling { self.settling = nil }
            } else if let syncing {
                await syncing.value
            } else {
                return
            }
        }
    }

    // MARK: Syncing

    private func startSyncing() -> Task<Void, Never> {
        let task = Task {
            isSyncing = true
            while syncAgain {
                syncAgain = false
                await syncOnce()
            }
            isSyncing = false
            syncing = nil
        }
        syncing = task
        return task
    }

    private func syncOnce() async {
        refreshAccess()
        guard let host else { return }
        guard isReading else {
            await forget(on: host)
            return
        }
        let cards: [SystemContact]
        do {
            cards = try await source.cards(myAddresses: myAddresses)
            readFailed = false
        } catch {
            readFailed = true
            return
        }
        // Taken away or switched off during the read: these cards are no longer the app's to keep.
        refreshAccess()
        guard isReading else {
            await forget(on: host)
            return
        }
        guard let count = try? await host.call({ try $0.setSystemContacts(contacts: cards) }) else { return }
        isCleared = false
        kept = Int(count)
        let handed = cards.hashValue
        if handed != lastHanded {
            lastHanded = handed
            changed(false)
        }
    }

    private func forget(on host: EngineHost) async {
        guard !isCleared else { return }
        guard (try? await host.call({ try $0.clearSystemContacts() })) != nil else { return }
        isCleared = true
        kept = 0
        lastHanded = nil
        changed(true)
    }

    private func watchChanges() async {
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let observer = NotificationCenter.default.addObserver(forName: .CNContactStoreDidChange, object: nil, queue: nil) { _ in
            continuation.yield()
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
            settling?.cancel()
        }
        for await _ in changes {
            storeChanged()
        }
    }
}
