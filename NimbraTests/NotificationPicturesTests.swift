import Foundation
import NimbraCore
import Testing
import UIKit
@testable import Nimbra

/// The sender's picture on a new-mail notification: who a notification is from, which
/// picture it gets (own, kept, then the sources), and none for mail that failed its checks.
@MainActor
struct NotificationPicturesTests {
    private static let png = SamplePicture(color: 0x336699, mark: .dot).png(pixels: 64)!

    private func news(_ rows: [NimbraCore.ThreadRow]) -> SyncResult {
        SyncResult(
            cursor: "c2", changedThreads: rows.map(\.id), newUnreadInbox: rows.map(\.id),
            named: rows, moreNew: 1, notify: true, expired: false
        )
    }

    private func checked(_ engine: FakeEngine, _ rows: [NimbraCore.ThreadRow]) async -> FakeNotifier {
        let app = Fixture.app(engine)
        let notifier = app.notifier as! FakeNotifier
        notifier.status = .allowed
        await app.start()
        await app.loadNotificationSettings()
        await app.checkForNewMail(canAsk: true)
        engine.state.withLock { $0.changes["g1"] = news(rows) }
        await app.checkForNewMail(canAsk: true)
        return notifier
    }

    @Test func aThreadsNotificationNamesItsSenderTheSummaryNoOne() {
        let rows = [
            Fixture.row("a", unread: true, from: "Ben@Shop.com ", authenticity: .pass),
            Fixture.row("b", unread: true),
        ]
        let notes = MailNotification.newMail(news(rows), account: "g1", muted: false, sound: true)
        #expect(notes[0].sender == MailNotification.From(name: "Ben", address: "Ben@Shop.com", authenticity: .pass))
        // No address (a row kept before rows had one), and the summary of the rest.
        #expect(notes[1].sender == nil)
        #expect(notes[2].sender == nil)
        #expect(notes.allSatisfy { $0.picture == nil })
    }

    @Test func newMailWearsItsSendersPicture() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.pictures["ben@shop.com"] = SenderPicture(bytes: Self.png, kind: .png, source: .business) }
        let notifier = await checked(engine, [Fixture.row("a", unread: true, from: "ben@shop.com", authenticity: .pass)])
        let note = try #require(notifier.shown.first { $0.thread == "a" })
        let picture = try #require(note.picture.flatMap(UIImage.init(data:)))
        #expect(picture.size == CGSize(width: SenderIntent.pixels, height: SenderIntent.pixels))
        #expect(engine.state.withLock { $0.pictureRequests.map(\.pixels) } == [UInt32(SenderIntent.pixels)])
        // The summary has no one to show.
        #expect(notifier.shown.first { $0.thread == nil }?.picture == nil)
    }

    @Test func aKeptPictureAsksNothingOfTheNetwork() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.keptPictures["ben@shop.com"] = SenderPicture(bytes: Self.png, kind: .png, source: .gravatar) }
        let notifier = await checked(engine, [Fixture.row("a", unread: true, from: "ben@shop.com")])
        #expect(notifier.shown.first?.picture != nil)
        #expect(engine.state.withLock { $0.pictureRequests }.isEmpty)
    }

    @Test func aSlowPictureNeverHoldsTheNotificationBack() async {
        // A source that does not answer (a slow site): in the background, iOS would stop the
        // app before the notification was posted.
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let gate = DispatchSemaphore(value: 0)
        engine.state.withLock {
            $0.pictures["ben@shop.com"] = SenderPicture(bytes: Self.png, kind: .png, source: .gravatar)
            $0.pictureGate = gate
        }
        let app = Fixture.app(engine)
        // `pictureWait` passes at once.
        app.clock = AppClock(now: { .now }, sleep: { _ in })
        let notifier = app.notifier as! FakeNotifier
        notifier.status = .allowed
        await app.start()
        await app.loadNotificationSettings()
        await app.checkForNewMail(canAsk: true)
        engine.state.withLock { $0.changes["g1"] = news([Fixture.row("a", unread: true, from: "ben@shop.com", authenticity: .pass)]) }
        await app.checkForNewMail(canAsk: true)
        #expect(notifier.shown.first?.id == "acct:g1:a")
        #expect(notifier.shown.first?.picture == nil)
        gate.signal()
    }

    @Test func mailThatFailedItsChecksGetsNoPicture() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.pictures["ben@shop.com"] = SenderPicture(bytes: Self.png, kind: .png, source: .gravatar) }
        let notifier = await checked(engine, [Fixture.row("a", unread: true, from: "ben@shop.com", authenticity: .fail)])
        #expect(notifier.shown.map(\.id) == ["acct:g1:a", "acct:g1:more"])
        #expect(notifier.shown.allSatisfy { $0.picture == nil })
        #expect(engine.state.withLock { $0.pictureRequests }.isEmpty)
    }

    @Test func noPictureFoundShowsTheNotificationAsBefore() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let notifier = await checked(engine, [Fixture.row("a", unread: true, from: "ben@shop.com", authenticity: .pass)])
        #expect(notifier.shown.first?.id == "acct:g1:a")
        #expect(notifier.shown.first?.picture == nil)
    }

    @Test func thePictureIsSquareAndALogoSitsOnWhite() throws {
        // A logo drawn for a light page: a red dot on nothing, wider than tall.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let logo = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 100), format: format).pngData { _ in
            UIColor.red.setFill()
            UIBezierPath(ovalIn: CGRect(x: 140, y: 40, width: 20, height: 20)).fill()
        }
        let image = try #require(SenderIntent.picture(logo).flatMap(UIImage.init(data:)))
        #expect(image.size == CGSize(width: SenderIntent.pixels, height: SenderIntent.pixels))
        #expect(Self.pixel(image, x: 0, y: 0) == [255, 255, 255, 255])
        #expect(SenderIntent.picture(Data("not an image".utf8)) == nil)
    }

    /// One pixel's RGBA.
    private static func pixel(_ image: UIImage, x: Int, y: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image.cgImage!, in: CGRect(x: -x, y: -(image.cgImage!.height - 1 - y), width: image.cgImage!.width, height: image.cgImage!.height))
        return bytes
    }
}
