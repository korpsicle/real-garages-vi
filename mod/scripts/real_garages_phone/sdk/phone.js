// The page side of Sunshine's phone host, put into every app page before the page's own scripts run. From phone-kit 0.3.0
// by dazacode (MIT OR Apache-2.0, third_party/phone-kit), without text fields and raw mode.
//
//   phone.call(fn, ...args)  -> Promise: runs a game function a Luau script answers
//   phone.on(name, fn)       -> listens to an event the game sends ("open", "pad", or our own)
//   phone.emit(name, value)  -> sends an event to Luau scripts (as `rgvi_phone.app` events)
//   phone.close()            -> leaves the app, back to the phone's home screen
//
// The arrows or the d-pad move between focusable things (links, buttons, [data-focus]), A presses, B goes back (in
// history, then out of the app). real_garages_phone.luau reads the keyboard and the controller and sends one message a
// press, whatever it came from: the page must not listen to the keyboard itself.
(() => {
  if (window.phone) return;
  const wv = window.chrome && window.chrome.webview;
  const post = (m) => { if (wv) wv.postMessage(m); };
  const pending = new Map();
  const listeners = new Map();
  let nextId = 1;

  const fire = (name, value, extra) => {
    for (const fn of listeners.get(name) || []) {
      try { fn(value, extra); } catch (e) { post({ t: 'log', m: `listener ${name}: ${e}` }); }
    }
  };

  const phone = {
    call(fn, ...args) {
      const id = nextId++;
      post({ t: 'call', id, fn: String(fn), args });
      return new Promise((resolve, reject) => {
        pending.set(id, { resolve, reject });
        setTimeout(() => {
          if (pending.delete(id)) reject(new Error(`${fn}: no answer from the game`));
        }, 5000);
      });
    },
    on(name, fn) {
      if (!listeners.has(name)) listeners.set(name, []);
      listeners.get(name).push(fn);
      return () => listeners.set(name, listeners.get(name).filter((f) => f !== fn));
    },
    emit(name, value) { post({ t: 'emit', name: String(name), v: value === undefined ? null : value }); },
    close() { post({ t: 'exit' }); },
    log(m) { post({ t: 'log', m: String(m) }); },
  };
  Object.defineProperty(window, 'phone', { value: Object.freeze(phone) });
  window.addEventListener('error', (e) => post({ t: 'log', m: `error: ${e.message} (${e.filename}:${e.lineno})` }));

  // ---- focus navigation ----------------------------------------------------------------
  const FOCUSABLE = 'a[href],button:not([disabled]),summary,[data-focus],[tabindex]:not([tabindex="-1"])';
  // An open dialog keeps focus inside it, like a modal does with a mouse.
  const scope = () => [...document.querySelectorAll('dialog[open]')].pop() || document;
  let current = null;
  const entry = location.href; // the host opens an app on its first page: B there leaves it

  const visible = (el) => {
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0 && getComputedStyle(el).visibility !== 'hidden';
  };
  const all = () => [...scope().querySelectorAll(FOCUSABLE)].filter(visible);

  function focus(el) {
    if (current) current.classList.remove('pk-focus');
    current = el || null;
    if (!current) return;
    current.classList.add('pk-focus');
    current.focus({ preventScroll: true });
    current.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    fire('focus', current);
  }

  function firstFocus() {
    if (current && scope().contains(current) && visible(current)) return;
    focus(scope().querySelector('[autofocus]') || all()[0]);
  }

  // Nearest focusable in a direction: along the axis, with the sideways offset counted double.
  function move(dir) {
    const items = all();
    if (!current || !scope().contains(current)) return focus(items[0]);
    const a = current.getBoundingClientRect();
    const ax = a.left + a.width / 2, ay = a.top + a.height / 2;
    let best = null, bestScore = Infinity;
    for (const el of items) {
      if (el === current) continue;
      const b = el.getBoundingClientRect();
      const bx = b.left + b.width / 2, by = b.top + b.height / 2;
      const dx = bx - ax, dy = by - ay;
      let along, side;
      if (dir === 'up') { along = -dy; side = dx; }
      else if (dir === 'down') { along = dy; side = dx; }
      else if (dir === 'left') { along = -dx; side = dy; }
      else { along = dx; side = dy; }
      if (along <= 1) continue;
      const score = along + Math.abs(side) * 2;
      if (score < bestScore) { bestScore = score; best = el; }
    }
    if (best) focus(best);
    else if (dir === 'up' || dir === 'down') window.scrollBy({ top: dir === 'up' ? -120 : 120 });
  }

  function press() {
    if (!current) return firstFocus();
    current.click();
  }

  function back() {
    const ev = new CustomEvent('phone-back', { cancelable: true });
    if (!window.dispatchEvent(ev)) return; // the page handled it
    const open = [...document.querySelectorAll('dialog[open]')].pop();
    if (open) {
      open.close();
      if (current && !document.contains(current)) current = null;
      firstFocus();
      return;
    }
    if (location.href !== entry) history.back();
    else phone.close();
  }

  if (wv) {
    wv.addEventListener('message', (e) => {
      const m = e.data || {};
      if (m.t === 'pad') {
        const b = m.b;
        if (b === 'up' || b === 'down' || b === 'left' || b === 'right') move(b);
        else if (b === 'a') press();
        else if (b === 'b') back();
        fire('pad', b, !!m.r);
      } else if (m.t === 'reply') {
        const p = pending.get(m.id);
        if (!p) return;
        pending.delete(m.id);
        if (m.ok) p.resolve(m.v);
        else p.reject(new Error(m.v || 'failed'));
      } else if (m.t === 'event') {
        fire(m.name, m.v);
      }
    });
  }

  // ---- base look -----------------------------------------------------------------------
  function addStyle() {
    if (document.getElementById('pk-style')) return;
    const link = document.createElement('link');
    link.id = 'pk-style';
    link.rel = 'stylesheet';
    link.href = 'https://app.rgvi-phone/sdk/phone.css';
    (document.head || document.documentElement).prepend(link);
  }
  document.addEventListener('DOMContentLoaded', () => { addStyle(); firstFocus(); });
  new MutationObserver(() => { if (!current || !scope().contains(current) || !visible(current)) firstFocus(); })
    .observe(document, { childList: true, subtree: true, attributes: true, attributeFilter: ['open', 'hidden'] });
})();
