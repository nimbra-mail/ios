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
  const MAX_ELEMENTS = 15000;
  const MAX_MS = 250;
  if (!(SCALE > 0) || SCALE === 1) return;

  const getter = (proto, name) => Object.getOwnPropertyDescriptor(proto, name).get;
  const rootOf = getter(Document.prototype, 'documentElement');
  const styleOf = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'style')?.get
    ?? Object.getOwnPropertyDescriptor(Element.prototype, 'style')?.get;
  if (!styleOf) throw new TypeError('Missing inline style getter');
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
    const started = performance.now();
    const walker = createWalker.call(document, root, NodeFilter.SHOW_ELEMENT);
    const changes = [];
    let count = 0;

    for (let el = root; el; el = walker.nextNode()) {
      count += 1;
      if (count > MAX_ELEMENTS) return;
      if (count % 128 === 0 && performance.now() - started > MAX_MS) return;
      if (!(el instanceof HTMLElement)) continue;
      if (SKIP.has(tagOf.call(el))) continue;

      const computed = getComputedStyle(el);
      const fs = parseFloat(computed.fontSize);
      if (!Number.isFinite(fs) || fs <= 2) continue;

      const lh = parseFloat(computed.lineHeight);
      const nextLh = Number.isFinite(lh) && lh > 0 && lh <= fs * 2.5 ? lh * SCALE : null;
      changes.push([el, fs * SCALE, nextLh]);
    }

    for (const [el, fs, lh] of changes) {
      const style = styleOf.call(el);
      setProperty.call(style, 'font-size', `${fs}px`, 'important');
      if (lh !== null) {
        setProperty.call(style, 'line-height', `${lh}px`, 'important');
      }
    }
  };

  if (document.readyState === 'loading') {
    EventTarget.prototype.addEventListener.call(document, 'DOMContentLoaded', apply, { once: true });
  } else {
    apply();
  }
})();
