import Foundation
import Testing
@testable import Nimbra

/// Going from an open conversation to the ones around it (`ReadingOrder`), and what its Reply
/// button offers (`ReplyChoices`).
@MainActor
struct ReadingOrderTests {
    private func ids(_ names: String...) -> [MailThread.ID] {
        names.map { MailThread.ID(account: "a", thread: $0) }
    }

    private func id(_ name: String) -> MailThread.ID { ids(name)[0] }

    @Test func theNeighboursAreThoseOfTheList() {
        var order = ReadingOrder()
        order.update(with: ids("1", "2", "3"))
        let middle = order.neighbours(of: id("2")) { _ in true }
        #expect(middle.previous == id("1") && middle.next == id("3"))
        #expect(order.neighbours(of: id("1")) { _ in true }.previous == nil)
        #expect(order.neighbours(of: id("3")) { _ in true }.next == nil)
        // Opened from elsewhere (a link): nowhere to go.
        let stranger = order.neighbours(of: id("9")) { _ in true }
        #expect(stranger.previous == nil && stranger.next == nil)
    }

    /// Reading the unread ones in turn: each leaves the filtered list as it is read.
    @Test func oneThatLeftTheListKeepsItsPlace() {
        var order = ReadingOrder()
        order.update(with: ids("1", "2", "3"))
        order.update(with: ids("2", "3"))
        order.update(with: ids("3"))
        #expect(order.neighbours(of: id("2")) { _ in true }.previous == id("1"))
        #expect(order.neighbours(of: id("2")) { _ in true }.next == id("3"))
        // Done or trashed, it is stepped over.
        #expect(order.neighbours(of: id("3")) { $0 != id("2") }.previous == id("1"))
    }

    @Test func newMailGoesAboveAndTheNextPageBelow() {
        var order = ReadingOrder()
        order.update(with: ids("2", "3"))
        order.update(with: ids("0", "1", "2", "3", "4"))
        #expect(order.ids == ids("0", "1", "2", "3", "4"))
        #expect(order.remaining(after: id("3")) == 1)
        order.update(with: [])
        #expect(order.ids.count == 5)
    }

    /// One leaves and another moves up into the Starred section.
    @Test func oneThatMovesUpGoesWhereTheListHasIt() {
        var order = ReadingOrder()
        order.update(with: ids("1", "2", "3", "9"))
        order.update(with: ids("1", "3", "4", "9"))
        #expect(order.ids == ids("1", "2", "3", "4", "9"))
    }

    // MARK: Reply

    @Test func replyAsksOnlyWhenItWentToSeveralPeople() {
        let mira = Person(name: "Mira Kovač", email: "mira@example.com")
        let me = Person(name: "Luan", email: "luan@example.com")
        let jonah = Person(name: "Jonah Reyes", email: "jonah@example.com")
        let own = ["luan@example.com"]

        let toMe = Nimbra.Message(from: mira, to: [me], date: .now, body: "").answerReach(ownAddresses: own)
        #expect(toMe.reply == ["mira@example.com"] && toMe.all == toMe.reply)

        let toBoth = Nimbra.Message(from: mira, to: [me, jonah], cc: [Person(name: "", email: "Ana@example.com")], date: .now, body: "")
            .answerReach(ownAddresses: own)
        #expect(toBoth.reply == ["mira@example.com"])
        #expect(toBoth.all == ["mira@example.com", "jonah@example.com", "ana@example.com"])

        // The account's own message: Reply writes to everyone it was to.
        let mine = Nimbra.Message(from: me, to: [mira, jonah], cc: [Person(name: "", email: "ana@example.com")], date: .now, body: "")
            .answerReach(ownAddresses: own)
        #expect(mine.reply.count == 2 && mine.all.count == 3)
    }
}
