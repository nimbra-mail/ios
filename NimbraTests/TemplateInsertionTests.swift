import Foundation
import Testing
import UIKit
import WebKit
@testable import Nimbra

/// A template put into a message, in the editor's own page.
@MainActor
struct TemplateInsertionTests {
    private let template = "<div>Thank you for your time.</div><div>Talk soon.</div>"

    @Test func itFillsAMessageWithNothingWritten() async throws {
        let page = try await Page(written: "")
        try await expectLines(page.insert(template), ["Thank you for your time.", "Talk soon."])
    }

    @Test func aLineWithTextKeepsItWithAnEmptyLineAfter() async throws {
        let page = try await Page(written: "<div>Hi Ana,</div>")
        try await page.select(line: 0, from: 7, to: 7)
        try await expectLines(page.insert(template), ["Hi Ana,", "", "Thank you for your time.", "Talk soon."])
    }

    @Test func anEmptyLineTakesItAsItIs() async throws {
        let page = try await Page(written: "<div>Hi Ana,</div><div><br></div>")
        try await page.select(line: 1, from: 0, to: 0)
        try await expectLines(page.insert(template), ["Hi Ana,", "Thank you for your time.", "Talk soon."])
    }

    @Test func itTakesTheSelectionsPlace() async throws {
        let page = try await Page(written: "<div>Hi Ana,</div><div>xxxx</div><div>Bye</div>")
        try await page.select(line: 1, from: 0, to: 4)
        try await expectLines(page.insert(template), ["Hi Ana,", "Thank you for your time.", "Talk soon.", "Bye"])
    }

    @Test func withNoCursorYetItGoesAtTheEnd() async throws {
        let page = try await Page(written: "<div>Hi Ana,</div>")
        try await expectLines(page.insert(template), ["Hi Ana,", "", "Thank you for your time.", "Talk soon."])
    }

    @Test func oneChosenBeforeThePageIsReadyIsNotLoadedOver() async throws {
        let page = try await Page(written: "<div>Hi Ana,</div>", waiting: template)
        try await expectLines(page.lines, ["Hi Ana,", "", "Thank you for your time.", "Talk soon."])
    }

    @Test func whatTheAppIsToldIsWhatIsShown() async throws {
        let page = try await Page(written: "")
        var told: [String] = []
        page.editor.changed = { html, _ in told.append(html) }
        _ = try await page.insert("<div style=\"color:red\">Hi <span class=\"x\">there</span></div><script>x()</script>")
        try await page.wait { !told.isEmpty }
        #expect(try await page.html == told.last)
        #expect(told.last?.contains("Hi there") == true)
        #expect(told.last?.contains("class=\"x\"") == false)
        #expect(told.last?.contains("script") == false)
    }

    @Test func aPictureStaysAndNothingThatRunsOrLoadsDoes() async throws {
        let page = try await Page(written: "")
        _ = try await page.insert(
            "<div>Here:</div><div><img src=\"data:image/png;base64,iVBORw0KGgo=\" width=\"210\" onload=\"x()\"></div>"
                + "<div><img src=\"https://example.com/a.png\">Ring twice.</div><script>x()</script>"
        )
        let html = try await page.html
        #expect(html.contains("src=\"data:image/png;base64,iVBORw0KGgo=\""))
        #expect(html.contains("width=\"210\""))
        #expect(!html.contains("onload"))
        #expect(!html.contains("example.com"))
        #expect(!html.contains("script"))
        // Loaded again (a draft, Undo send), it is still there.
        page.editor.load(html: html, quoted: nil, focus: false)
        #expect(try await page.html.contains("data:image/png"))
    }

    @Test func theSignatureAndTheQuoteStayAndOneUndoTakesItBack() async throws {
        let page = try await Page(written: "<div>Hi Ana,</div>", signature: "<div>Luan</div>", quoted: "Ana wrote:")
        try await page.select(line: 0, from: 7, to: 7)
        _ = try await page.insert(template)
        #expect(try await page.text("signature") == "Luan")
        #expect(try await page.text("quote") == "Ana wrote:")
        _ = try await page.web.evaluateJavaScript("document.execCommand('undo')")
        try await expectLines(page.lines, ["Hi Ana,"])
    }

    @Test func theAppIsToldWhatIsWrittenNow() async throws {
        let page = try await Page(written: "")
        var told: [String] = []
        page.editor.changed = { _, text in told.append(text) }
        _ = try await page.insert(template)
        try await page.wait { told.last?.contains("Talk soon.") == true }
    }

    /// Says what the page shows when it is something else.
    private func expectLines(_ shown: [String], _ wanted: [String], at location: SourceLocation = #_sourceLocation) {
        #expect(shown == wanted, "The page shows \(shown)", sourceLocation: location)
    }

    // MARK: The page

    @MainActor
    private final class Page {
        let editor = ComposeEditorModel()
        let web: WKWebView
        private let window: UIWindow

        /// `waiting`: a template chosen before the page is ready.
        init(written: String, signature: String? = nil, quoted: String? = nil, waiting: String? = nil) async throws {
            web = editor.makeWebView()
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
            let controller = UIViewController()
            window.rootViewController = controller
            web.frame = window.bounds
            controller.view.addSubview(web)
            window.isHidden = false
            var isReady = false
            // As Compose does.
            editor.ready = { [weak editor = editor] in
                editor?.load(html: written, quoted: quoted, focus: false)
                editor?.showSignature(signature, edited: false)
                isReady = true
            }
            if let waiting { editor.insertTemplate(waiting) }
            try await wait { isReady }
        }

        /// Up to 30 seconds: a busy CI machine takes over 10 to start a web view. The test ends
        /// here when it never comes.
        func wait(_ done: () -> Bool) async throws {
            for _ in 0..<600 where !done() { try await Task.sleep(for: .milliseconds(50)) }
            let isDone = done()
            try #require(isDone)
        }

        var html: String {
            get async throws { try #require(try await web.evaluateJavaScript("document.getElementById('editor').innerHTML") as? String) }
        }

        /// What is written, line by line, as it shows. WebKit can end the text with the last line's
        /// own break, as something shows under it: that one is no line. An empty line at the end is.
        var lines: [String] {
            get async throws {
                let text = try await web.evaluateJavaScript("""
                (() => {
                  const editor = document.getElementById('editor');
                  const text = editor.innerText.replace(/\\n$/, '');
                  const last = editor.lastElementChild;
                  return last && last.textContent.trim() === '' && !text.endsWith('\\n') ? text + '\\n' : text;
                })()
                """)
                return try #require(text as? String).components(separatedBy: "\n")
            }
        }

        func text(_ id: String) async throws -> String {
            try #require(try await web.evaluateJavaScript("document.getElementById('\(id)').textContent") as? String)
        }

        func select(line: Int, from: Int, to: Int) async throws {
            _ = try await web.evaluateJavaScript("""
            (() => {
              const editor = document.getElementById('editor');
              editor.focus();
              const line = editor.childNodes[\(line)];
              const node = line.firstChild.nodeType === 3 ? line.firstChild : line;
              const range = document.createRange();
              range.setStart(node, \(from));
              range.setEnd(node, \(to));
              const selection = window.getSelection();
              selection.removeAllRanges();
              selection.addRange(range);
            })()
            """)
            // The page hears of a new selection a moment after.
            try await Task.sleep(for: .milliseconds(150))
        }

        func insert(_ html: String) async throws -> [String] {
            editor.insertTemplate(html)
            return try await lines
        }
    }
}
