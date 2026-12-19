import Foundation
import SwiftUI
import Testing
@testable import Nimbra

/// What Inbox zero shows (Settings › Appearance › Inbox Zero, `InboxZeroLook`), as on the
/// Mac: the sun and the moon unless Classic was picked, kept through `@AppStorage` as the
/// screen and Settings read it.
@MainActor
struct InboxZeroLookTests {
    private func defaults() -> UserDefaults {
        let name = "inbox-zero-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// The look as the views keep it.
    private func stored(in defaults: UserDefaults) -> AppStorage<InboxZeroLook> {
        AppStorage(wrappedValue: InboxZeroLook.byDefault, InboxZeroLook.key, store: defaults)
    }

    @Test func theSunAndTheMoonAreTheDefault() {
        #expect(InboxZeroLook.byDefault == .sunAndMoon)
        #expect(stored(in: defaults()).wrappedValue == .sunAndMoon)
    }

    @Test func classicIsKept() {
        let defaults = defaults()
        let look = stored(in: defaults)
        look.wrappedValue = .classic
        #expect(defaults.string(forKey: InboxZeroLook.key) == "classic")
        #expect(stored(in: defaults).wrappedValue == .classic)
        look.wrappedValue = .sunAndMoon
        #expect(stored(in: defaults).wrappedValue == .sunAndMoon)
    }

    @Test func aLookThisVersionDoesntKnowReadsAsTheSunAndTheMoon() {
        let defaults = defaults()
        defaults.set("eclipse", forKey: InboxZeroLook.key)
        #expect(stored(in: defaults).wrappedValue == .sunAndMoon)
        #expect(InboxZeroLook(rawValue: "eclipse") == nil)
    }

    @Test func classicKeepsTheWholeStarrySky() {
        // At noon the sun and the moon leave no stars; Classic keeps them all.
        #expect(InboxZeroLook.sunAndMoon.starlight(.sun, height: 1) == 0)
        #expect(InboxZeroLook.sunAndMoon.starlight(.moon, height: 1) == 1)
        #expect(InboxZeroLook.classic.starlight(.sun, height: 1) == 1)
        #expect(InboxZeroLook.classic.starlight(.sun, height: 0.4) == 1)
    }
}
