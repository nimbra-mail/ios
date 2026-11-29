import Contacts
import Foundation
import NimbraCore
import Synchronization
@testable import Nimbra

/// Contacts the tests set up: what iOS allows, what asking gives, and the cards, never the
/// iPhone's. It counts reads and requests, and can hold a read until `release`.
nonisolated final class FakeContactSource: ContactSource {
    struct State {
        var status: CNAuthorizationStatus = .notDetermined
        /// What the status becomes once access is asked for.
        var answer: CNAuthorizationStatus = .authorized
        var cards: [SystemContact] = []
        var requests = 0
        var reads = 0
        /// The addresses each read was given.
        var myAddresses: [Set<String>] = []
        var isHolding = false
        var held: [CheckedContinuation<Void, Never>] = []
        var readStarted: AsyncStream<Int>.Continuation?
        /// Status becomes this while a read runs (access taken away mid-read).
        var statusDuringRead: CNAuthorizationStatus?
        /// Reads fail, as when the store cannot be opened.
        var failsReading = false
    }

    let state: Mutex<State>

    init(status: CNAuthorizationStatus = .notDetermined, cards: [SystemContact] = []) {
        state = Mutex(State(status: status, cards: cards))
    }

    var reads: Int { state.withLock { $0.reads } }
    var requests: Int { state.withLock { $0.requests } }

    func set(_ status: CNAuthorizationStatus) {
        state.withLock { $0.status = status }
    }

    /// Reads wait from now until `release`.
    func hold() {
        state.withLock { $0.isHolding = true }
    }

    func release() {
        let held = state.withLock { state in
            state.isHolding = false
            defer { state.held = [] }
            return state.held
        }
        for reader in held { reader.resume() }
    }

    func status() -> CNAuthorizationStatus {
        state.withLock { $0.status }
    }

    func requestAccess() async throws -> Bool {
        state.withLock { state in
            state.requests += 1
            if state.status == .notDetermined { state.status = state.answer }
            return ContactsAccess(state.status).canRead
        }
    }

    func cards(myAddresses: Set<String>) async throws -> [SystemContact] {
        if state.withLock({ $0.failsReading }) { throw CNError(.communicationError) }
        let (count, started) = state.withLock { state in
            state.reads += 1
            state.myAddresses.append(myAddresses)
            if let status = state.statusDuringRead { state.status = status }
            return (state.reads, state.readStarted)
        }
        started?.yield(count)
        await withCheckedContinuation { (reader: CheckedContinuation<Void, Never>) in
            let waits = state.withLock { state in
                if state.isHolding { state.held.append(reader) }
                return state.isHolding
            }
            if !waits { reader.resume() }
        }
        return state.withLock { state in
            state.cards.compactMap { card in
                SystemContact.card(
                    identifier: card.identifier, name: card.name, given: card.given, family: card.family, nickname: card.nickname,
                    organization: card.organization, emails: card.emails, thumbnail: card.thumbnail, myAddresses: myAddresses
                )
            }
        }
    }
}
