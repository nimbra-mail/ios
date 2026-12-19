// Scales the mail's text to the Mail text size setting (Settings › Appearance),
// leaving images, tables and margins at their own sizes so the text wraps inside
// the mail's layout.
//
// This is Nimbra's script, not the mail's: it runs in a WebKit world of its own while the
// page's scripts stay off. It only reads computed sizes and sets inline font-size and
// line-height on HTML elements, in two passes so inherited and em sizes are never
// scaled twice.
(() => {
  'use strict';

  const SCALE = 1; // MailWebConfiguration sets this from the preference
  const MAX_MS = 250;
  if (!(SCALE > 0) || SCALE === 1) return;

  const getter = (proto, name) => Object.getOwnPropertyDescriptor(proto, name).get;
  const rootOf = getter(Document.prototype, 'documentElement');
  const styleOf = getter(HTMLElement.prototype, 'style');
  const tagOf = getter(Element.prototype, 'localName');
  const createWalker = Document.prototype.createTreeWalker;
  const setProperty = CSSStyleDeclaration.prototype.setProperty;

  const SKIP = new Set([
    'head', 'meta', 'style', 'title', 'link', 'script', 'noscript', 'template',
    'br', 'hr', 'wbr', 'img', 'picture', 'video', 'audio', 'canvas', 'source',
    'track', 'area', 'map', 'embed', 'object', 'param',
  ]);

  const apply = () => {
    const root = rootOf.call(document);
    if (!(root instanceof HTMLElement)) return;
    const walker = createWalker.call(document, root, NodeFilter.SHOW_ELEMENT);
    const changes = [];
    let el = root;

    const read = () => {
      const started = performance.now();
      let count = 0;
      while (el) {
        const current = el;
        el = walker.nextNode();
        count += 1;
        if (current instanceof HTMLElement && !SKIP.has(tagOf.call(current))) {
          const computed = getComputedStyle(current);
          const fs = parseFloat(computed.fontSize);
          if (Number.isFinite(fs) && fs > 2) {
            const lh = parseFloat(computed.lineHeight);
            const nextLh = Number.isFinite(lh) && lh > 0 && lh <= fs * 2.5 ? lh * SCALE : null;
            changes.push([current, fs * SCALE, nextLh]);
          }
        }

        if (count % 128 === 0 && performance.now() - started > MAX_MS) {
          setTimeout(read, 0);
          return;
        }
      }

      for (const [element, fs, lh] of changes) {
        const style = styleOf.call(element);
        setProperty.call(style, 'font-size', `${fs}px`, 'important');
        if (lh !== null) {
          setProperty.call(style, 'line-height', `${lh}px`, 'important');
        }
      }
    };

    read();
  };

  if (document.readyState === 'loading') {
    EventTarget.prototype.addEventListener.call(document, 'DOMContentLoaded', apply, { once: true });
  } else {
    apply();
  }
})();
