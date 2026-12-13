#if DEBUG
import Foundation
import NimbraCore

/// The demo launch's composer and toasts, for screenshots of the 04, 13 and 14 frames:
/// `-Compose new|reply|attachments|suggestions|from|from-alias|send-later|signature-edited|draft-gone`
/// (its draft deleted elsewhere, or sent there with `-DraftState sent`),
/// `-Toast undo|offline`
/// (with `-Offline YES` the sample engine is offline: sends wait for the connection).
extension AppModel {
    /// What `-Compose` asks the composer to show at launch.
    nonisolated enum ComposeDemo: String {
        case new, reply, attachments, suggestions, from
        /// The From menu with the work account's alias picked (13 · Compose · From · Aliases).
        case fromAlias = "from-alias"
        case sendLater = "send-later"
        /// The signature edited for this message alone: its handle says Edited.
        case signatureEdited = "signature-edited"
        /// A draft deleted (or sent) from another device while it is open (`checkDraft`).
        case draftGone = "draft-gone"

        static var launch: ComposeDemo? {
            UserDefaults.standard.string(forKey: "Compose").flatMap(ComposeDemo.init(rawValue:))
        }
    }

    func startComposeDemo() {
        if let demo = ComposeDemo.launch {
            let composer = Composer(kind: demo == .new ? .new : .reply, from: SampleData.work.id)
            if demo != .new {
                composer.to = [SampleData.mira.email]
                composer.subject = "Re: Q4 launch plan"
                let text = "Looks great, signing off now. One note on slide 14: let’s keep the annual discount at 20%."
                composer.written = "<div>\(text)</div>"
                composer.text = text
            }
            let signature = "<div>Luan Gjokaj</div><div>UX Engineer &amp; Designer</div><div>nimbra.me</div>"
            composer.signature = .init(id: "sample-signature", html: signature, saved: signature)
            if demo == .signatureEdited {
                // The Work signature with its title left out, for this message only.
                let work = SampleSettings().signatures[0]
                composer.signature = .init(work)
                composer.signature?.html = work.html.replacingOccurrences(of: "<div>UX Engineer &amp; Designer</div>", with: "")
            }
            if demo == .attachments {
                composer.files = [
                    .init(name: "Q4-Launch-Plan.pdf", mime: "application/pdf", bytes: Data(count: 4_200_000)),
                    .init(name: "Pricing-tiers.png", mime: "image/png", bytes: Data(count: 860_000)),
                ]
            }
            if demo == .suggestions { composer.typingTo = "jo" }
            if demo == .fromAlias { composer.alias = SampleData.gmailAliases.first }
            composer.kind = demo == .new ? .new : .reply
            self.composer = composer
            if demo == .draftGone {
                // Last in Drafts a minute ago, and not there now: asked once the engine is open.
                composer.draftID = "draft-gone"
                composer.inDraftsAt = .now.addingTimeInterval(-60)
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    await checkDraft(composer)
                }
            }
        }
        switch UserDefaults.standard.string(forKey: "Toast") {
        case "undo":
            let now = Date.now
            show(Toast(
                icon: .send, text: String(localized: "Sending…"), action: .undoSend(UUID()), duration: nil,
                countdown: now...now.addingTimeInterval(10)
            ))
        case "offline":
            isOffline = true
            waitingMessages[SampleData.work.id] = 2
            // Two messages wait in the sample engine, so the catch-ups keep them waiting.
            for subject in ["Q4 launch plan", "Coffee next week?"] {
                let message = OutgoingMessage(to: SampleData.mira.email, cc: "", bcc: "", subject: subject, body: "", html: nil, files: [], kept: [], reply: nil)
                let send = SampleSend(account: SampleData.work.id, message: message, deliverAtMs: 0) { .waitingForConnection }
                host?.engine.waitForConnection(send: send)
            }
            show(Toast(icon: .wifiOff, text: String(localized: "You’re offline. It’s sent when you’re back."), duration: nil))
        default:
            break
        }
    }
}
#endif
