// What stands over the page: the PIN, the two things a hub's screen rules can ask of a browser, and a
// question with two answers (docs/web-dashboard.md, "Signing in").
//
// Each is a sheet over the page as it stands, so nothing under it moves and nothing typed into a settings
// page is lost when the hour of a PIN runs out in the middle of it.

import { fill, h, icon } from './dom.js';
import { DEVICE, deviceName, get, keepScreenKey, nameDevice, post, Refused, session, Unreachable } from './hub.js';

const veil = () => document.getElementById('veil');
let closeKeys = null;

function open(sheet, { whole = false } = {}) {
  const el = veil();
  el.classList.toggle('whole', whole);
  fill(el, sheet);
  el.hidden = false;
  const first = sheet.querySelector('[autofocus], button, input');
  if (first) first.focus({ preventScroll: true });
}

function close() {
  if (closeKeys) closeKeys();
  closeKeys = null;
  veil().hidden = true;
  fill(veil());
}

function sheet(title, about, ...rest) {
  return h('div', { class: 'sheet', role: 'dialog', 'aria-modal': 'true', 'aria-label': title }, h('h2', {}, title), h('p', { class: 'sheet-about' }, about), rest);
}

/** A question with two answers. Resolves true for `yes`. */
export function ask(title, about, yes, no) {
  return new Promise((resolve) => {
    const answer = (value) => () => {
      close();
      resolve(value);
    };
    open(
      sheet(
        title,
        about,
        h('div', { class: 'sheet-acts' }, h('button', { class: 'btn text', type: 'button', onclick: answer(false) }, no), h('button', { class: 'btn filled', type: 'button', autofocus: true, onclick: answer(true) }, yes)),
      ),
    );
  });
}

/** The hub does not answer at all: say so, and try again when asked. */
export function silentSheet() {
  return new Promise((resolve) => {
    const again = () => {
      close();
      resolve();
    };
    open(
      sheet(
        'The hub is not answering',
        'This page came from the hub, so it was there a moment ago. Check that it is on and that this device is on the restaurant’s network.',
        h('div', { class: 'sheet-acts' }, h('button', { class: 'btn filled', type: 'button', onclick: again }, 'Try again')),
      ),
      { whole: true },
    );
  });
}

function secureAddress(me) {
  const port = me.tls && me.tls.port ? me.tls.port : 8443;
  return `https://${location.hostname}:${port}/dashboard`;
}

/** The hub takes plain http from nobody (the rule "encrypted only"): the one thing to do is to open the
 * encrypted address. Never resolves: the page is left for that address. */
export function httpsSheet(me) {
  open(
    sheet(
      'Use the encrypted address',
      'This hub answers over https only, so a PIN is never sent in the clear. The first time, the browser may ask whether to trust the hub’s own certificate.',
      h('div', { class: 'sheet-acts' }, h('a', { class: 'btn filled', href: secureAddress(me) }, 'Open the encrypted address')),
    ),
    { whole: true },
  );
  return new Promise(() => {});
}

/** The hub takes calls only from screens it knows: a manager, signed in, adds this browser as one. */
export function enrollSheet() {
  return new Promise((resolve) => {
    const name = h('input', { class: 'box', type: 'text', maxLength: 40, value: deviceName(), 'aria-label': 'This browser’s name', autocomplete: 'off' });
    const says = h('p', { class: 'pin-says' });
    const add = h('button', { class: 'btn filled', type: 'button' }, 'Add this browser');
    add.addEventListener('click', async () => {
      const typed = name.value.trim();
      if (!DEVICE.test(typed)) {
        says.textContent = 'A name is letters and digits, with no spaces: officepc';
        return;
      }
      add.disabled = true;
      try {
        const made = await post('/screens/enroll', { device: typed });
        nameDevice(typed);
        keepScreenKey(made.token);
        close();
        resolve();
      } catch (err) {
        add.disabled = false;
        says.textContent = err instanceof Unreachable ? 'The hub is not answering' : err.word === 'read_only' ? 'This is the standby hub: open the dashboard at the main hub’s address' : err.message || 'The hub would not add it';
      }
    });
    open(
      sheet(
        'Add this browser as a screen',
        'This hub answers only screens it knows. Adding this browser lists it under Screens in the app, where its key can be taken back.',
        name,
        says,
        h('div', { class: 'sheet-acts' }, add),
      ),
      { whole: true },
    );
  });
}

function refusalWords(err) {
  if (err instanceof Unreachable) return 'The hub is not answering';
  if (!(err instanceof Refused)) return 'Something went wrong on this page';
  if (err.word === 'unknown_credential') return 'That PIN is not known';
  if (err.word === 'not_allowed') return 'Only a manager or an owner opens the dashboard';
  if (err.word === 'locked') return `Too many wrong PINs. Try again in ${Math.max(1, Math.round(err.detail.seconds || 60))} seconds`;
  if (err.word === 'use_https') return 'This hub answers over https only';
  return err.message || 'The hub would not take that';
}

const MOST = 8;

/** The PIN of a manager or an owner. Resolves with the session once the hub gave one. `whole` hides the
 * page behind it (nobody has signed in yet); otherwise the page stays, dimmed. */
export function pinSheet(me, { whole = true } = {}) {
  return new Promise((resolve) => {
    let typed = '';
    let busy = false;
    let auto = false;
    const dots = h('div', { class: 'pin-dots', 'aria-hidden': 'true' });
    const says = h('p', { class: 'pin-says', role: 'alert' });
    const ok = h('button', { class: 'pin-key word ok', type: 'button', disabled: true }, 'OK');
    const draw = () => {
      const shown = Math.max(4, typed.length);
      fill(dots, Array.from({ length: shown }, (_, i) => h('span', { class: i < typed.length ? 'pin-dot typed' : 'pin-dot' })));
      ok.disabled = busy || typed.length < 4;
    };
    const send = async () => {
      if (busy || typed.length < 4) return;
      busy = true;
      draw();
      try {
        const answer = await post('/admin/session', { device: deviceName(), pin: typed, power: 'settings' });
        session.keep(answer);
        close();
        resolve(answer);
      } catch (err) {
        typed = '';
        busy = false;
        says.textContent = refusalWords(err);
        draw();
      }
    };
    const press = (digit) => {
      if (busy || typed.length >= MOST) return;
      if (typed.length === 0) says.textContent = '';
      typed += digit;
      draw();
      if (auto && typed.length === 4) send();
    };
    const back = () => {
      if (busy) return;
      typed = typed.slice(0, -1);
      draw();
    };
    const key = (label, act, cls = 'pin-key') => h('button', { class: cls, type: 'button', onclick: act }, label);
    const keys = h('div', { class: 'pin-keys' }, ['1', '2', '3', '4', '5', '6', '7', '8', '9'].map((d) => key(d, () => press(d))), key('Clear', back, 'pin-key word'), key('0', () => press('0')), ok);
    ok.addEventListener('click', send);
    const onKey = (event) => {
      if (event.ctrlKey || event.metaKey || event.altKey) return;
      if (/^[0-9]$/.test(event.key)) press(event.key);
      else if (event.key === 'Backspace') back();
      else if (event.key === 'Enter') send();
      else return;
      event.preventDefault();
    };
    document.addEventListener('keydown', onKey);
    closeKeys = () => document.removeEventListener('keydown', onKey);
    const foot = h('p', { class: 'pin-foot' });
    if (me && me.tls && !me.encrypted && location.protocol === 'http:') {
      fill(foot, 'On this address a PIN crosses the restaurant’s network in the clear. ', h('a', { href: secureAddress(me) }, 'Use the encrypted address'));
    }
    open(
      h(
        'div',
        { class: 'sheet', role: 'dialog', 'aria-modal': 'true', 'aria-label': 'Type a PIN' },
        h('div', { class: 'sheet-mark' }, h('img', { src: '/dashboard/icon.svg', alt: '', width: 44, height: 44 })),
        h('h2', {}, 'Type a PIN'),
        h('p', { class: 'sheet-about' }, 'A manager’s or an owner’s. It is good for an hour.'),
        dots,
        says,
        keys,
        foot,
      ),
      { whole },
    );
    draw();
    // Whether a PIN is taken at its fourth digit is the location's own rule (Settings › Auto-confirm PINs).
    get('/settings/pin_entry')
      .then((kept) => {
        auto = Boolean(kept && kept.auto_confirm);
      })
      .catch(() => {});
  });
}
