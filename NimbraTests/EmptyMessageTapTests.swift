import Testing
import UIKit
import WebKit
@testable import Nimbra

/// A tap on the empty part of the message writes at the end of it, in the editor's own page.
@MainActor
struct EmptyMessageTapTests {
    @Test func aTapFarUnderTheMessageWritesAtItsEnd() async throws {
        let page = try await Page(written: "<div>Hello</div><div>Bye</div>", signature: "<div>Ana</div>")
        #expect(try await page.tap(y: 500) == "wrap")
        try await page.waitForFocus()
        #expect(try await page.type("!") == "Hello\nBye!")
    }

    @Test func anEmptyMessageTakesItToo() async throws {
        let page = try await Page(written: "")
        _ = try await page.tap(y: 500)
        try await page.waitForFocus()
        #expect(try await page.type("Hi") == "Hi")
    }

    /// From the signature, what is typed goes to the message again.
    @Test func itLeavesTheSignature() async throws {
        let page = try await Page(written: "<div>Hello</div>", signature: "<div>Ana</div>")
        _ = try await page.run("document.getElementById('signature').focus(); true")
        #expect(try await page.focused == "signature")
        _ = try await page.tap(y: 500)
        try await page.waitForFocus()
        #expect(try await page.type("!") == "Hello!")
        #expect(try await page.run("document.getElementById('signature').textContent") as? String == "Ana")
    }

    @Test(arguments: ["sighandle", "signature", "more", "quote"])
    func whatIsUnderTheMessageKeepsItsOwnTap(_ id: String) async throws {
        let page = try await Page(written: "<div>Hello</div>", signature: "<div>Ana</div>", quoted: "Before")
        _ = try await page.run("document.getElementById('\(id)').click(); true")
        // Time for the app to answer, had it been told.
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await page.focused != "editor")
    }

    @Test func selectedTextIsLeftAlone() async throws {
        let page = try await Page(written: "<div>Hello</div>")
        _ = try await page.run("document.getElementById('editor').focus(); window.getSelection().selectAllChildren(document.getElementById('editor')); true")
        _ = try await page.tap(y: 500)
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await page.run("window.getSelection().toString().trim()") as? String == "Hello")
    }

    /// Taking the whole page does not make a short message scroll.
    @Test func aShortMessageStillFits() async throws {
        let page = try await Page(written: "<div>Hello</div>")
        #expect(try await page.run("document.documentElement.scrollHeight <= window.innerHeight") as? Bool == true)
    }

    @MainActor
    private final class Page {
        private let editor = ComposeEditorModel()
        private let web: WKWebView
        private let window: UIWindow

        init(written: String, signature: String? = nil, quoted: String? = nil) async throws {
            web = editor.makeWebView()
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
            window.rootViewController = UIViewController()
            web.frame = window.bounds
            window.rootViewController?.view.addSubview(web)
            window.isHidden = false
            var isReady = false
            editor.ready = { [weak editor = editor] in
                editor?.load(html: written, quoted: quoted, focus: false)
                editor?.showSignature(signature, edited: false)
                isReady = true
            }
            // Up to 30 seconds: a busy CI machine takes over 10 to start a web view.
            for _ in 0..<600 where !isReady { try await Task.sleep(for: .milliseconds(50)) }
            try #require(isReady)
        }

        func run(_ script: String) async throws -> Any? {
            try await web.evaluateJavaScript(script)
        }

        /// Taps what the page has at that height, as a finger does, and says what it was.
        func tap(y: Int) async throws -> String? {
            try await web.evaluateJavaScript("""
            (() => {
              const at = document.elementFromPoint(200, \(y)) || document.documentElement;
              at.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true }));
              at.click();
              return at.id || at.tagName;
            })()
            """) as? String
        }

        var focused: String? {
            get async throws { try await web.evaluateJavaScript("document.activeElement.id") as? String }
        }

        /// The page tells the app of the tap, which puts the cursor in the message.
        func waitForFocus() async throws {
            for _ in 0..<200 {
                if try await focused == "editor" { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            Issue.record("The message never got the cursor")
        }

        /// Types at the cursor and gives the message's text.
        func type(_ text: String) async throws -> String? {
            try await web.evaluateJavaScript("""
            document.execCommand('insertText', false, \(quote(text)));
            document.getElementById('editor').innerText.trim()
            """) as? String
        }

        private func quote(_ text: String) -> String {
            "'" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
        }
    }
}
