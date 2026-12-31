import Foundation
import NimbraCore

/// Owns the mail engine for the app's lifetime and runs its calls.
///
/// Every engine call goes through `call`, which runs it on an engine thread
/// (`BlockingWork`), never the main actor, and turns what it throws into a `MailError`.
nonisolated final class EngineHost: Sendable {
    let engine: any MailEngine
    /// The OAuth clients this build was made with.
    let oauth: OAuthConfig
    /// Waits between tries of a call the mail service was too busy for; the tests wait on
    /// their own clock.
    let sleep: @Sendable (Duration) async throws -> Void

    init(
        engine: any MailEngine,
        oauth: OAuthConfig,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.engine = engine
        self.oauth = oauth
        self.sleep = sleep
    }

    /// The waits before each try again of a call the mail service was too busy for: about a
    /// minute in all, on top of the engine's own retries.
    static let busyWaits: [Duration] = [.seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(30)]

    /// The real engine over the app's folders and Keychain, with the system's resolver
    /// for discovery's MX lookups. Once per process: the engine keeps its folders for the
    /// process's life. Disk and Keychain, so call it off the main actor (`start`).
    static func live(oauth: OAuthConfig = .bundled) throws(MailError) -> EngineHost {
        do {
            let folders = try EngineFolders.app()
            // Senders' pictures where a push's notification can read them too.
            if let shared = try EngineFolders.prepareShared() {
                try useSharedFolder(folder: shared.path(percentEncoded: false))
            }
            let engine = try Engine(
                config: oauth.engineConfig,
                dataDir: folders.data.path(percentEncoded: false),
                cacheDir: folders.cache.path(percentEncoded: false),
                secrets: KeychainSecretStore()
            )
            try useDnsResolver(resolver: SystemDNSResolver())
            return EngineHost(engine: engine, oauth: oauth)
        } catch {
            throw MailError(error)
        }
    }

    /// `live`, on an engine thread.
    static func start(oauth: OAuthConfig = .bundled) async throws(MailError) -> EngineHost {
        do {
            return try await BlockingWork.run { try live(oauth: oauth) }
        } catch {
            throw MailError(error)
        }
    }

    /// Runs one or more engine calls on an engine thread.
    ///
    /// When the mail service asks to slow down (`busy`: nothing was changed), the call waits
    /// and is tried again (`busyWaits`), as the Mac app does, and throws `busy` only after
    /// the last wait, or at once when its task is cancelled while it waits (a thread left).
    func call<T: Sendable>(_ work: @escaping @Sendable (any MailEngine) throws -> T) async throws(MailError) -> T {
        let engine = engine
        var waits = Self.busyWaits[...]
        while true {
            let failure: MailError
            do {
                return try await BlockingWork.run { try work(engine) }
            } catch {
                failure = MailError(error)
            }
            guard failure == .busy, let wait = waits.popFirst() else { throw failure }
            do { try await sleep(wait) } catch { throw failure }
        }
    }

    /// Runs a calendar's call on an engine thread. It is never tried again by itself: a change
    /// whose answer was lost may have been made, and its guests told.
    func calendar<T: Sendable>(_ work: @escaping @Sendable (any MailEngine) throws -> T) async throws(CalendarError) -> T {
        let engine = engine
        do {
            return try await BlockingWork.run { try work(engine) }
        } catch let error as CalendarError {
            throw error
        } catch {
            throw .Failed(message: MailError(error).message)
        }
    }

    /// Writes what waits to be written: when the app goes to the background.
    @discardableResult
    func flush() async -> Bool {
        (try? await call { $0.flush() }) ?? false
    }
}
