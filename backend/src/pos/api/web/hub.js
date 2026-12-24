// The dashboard's calls to the hub (docs/web-dashboard.md, "For developers").
//
// The page asks the hub it came from, by the calls the app makes and no others: a manager's session
// (`POST /admin/session`) is sent with every call, and so is this browser's screen key once it has one
// (docs/screens.md). The session lives in this tab only (sessionStorage: closing the tab ends it); the
// screen key and this browser's name stay with the browser (localStorage), as an app keeps its own.
// Nothing is ever sent to another address: the page's policy (pos/api/dashboard.py) allows only its own.

import { hubClock } from './words.js';

const SESSION = 'pos.dashboard.session';
const KEY = 'pos.dashboard.screen';
const NAME = 'pos.dashboard.name';
const WAIT_MS = 12000;

/** The hub answered, and the answer was no. `word` is the hub's own (`sign_in`, `bad_value`, `locked`). */
export class Refused extends Error {
  constructor(status, word, detail, message) {
    super(message || word || `The hub said ${status}`);
    this.status = status;
    this.word = word;
    this.detail = detail || {};
  }
}

/** The hub did not answer at all. */
export class Unreachable extends Error {
  constructor() {
    super('The hub is not answering');
  }
}

function kept(store, name) {
  try {
    return store.getItem(name);
  } catch {
    return null; // a browser that keeps nothing: every load starts at the PIN
  }
}

function keep(store, name, value) {
  try {
    if (value === null) store.removeItem(name);
    else store.setItem(name, value);
  } catch {
    // (as above)
  }
}

export const session = {
  /** The session in this tab, or null: none, or one whose hour is over. */
  read() {
    try {
      const found = JSON.parse(kept(sessionStorage, SESSION) || 'null');
      return found && found.token && found.expires * 1000 > Date.now() ? found : null;
    } catch {
      return null;
    }
  },
  keep(answer) {
    const { token, name, role, expires } = answer;
    keep(sessionStorage, SESSION, JSON.stringify({ token, name, role, expires }));
  },
  drop() {
    keep(sessionStorage, SESSION, null);
  },
};

/** A screen's name as the hub takes it (`pos.devices.DEVICE`): letters and digits, forty at most. */
export const DEVICE = /^[A-Za-z0-9]{1,40}$/;

/** What this browser calls itself at the hub: "dashboard4K7Q", made once and kept, so that two browsers
 * are two screens (a screen enrolled again under a name takes the key of the one before). */
export function deviceName() {
  let name = kept(localStorage, NAME);
  if (!name || !DEVICE.test(name)) {
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    const drawn = crypto.getRandomValues(new Uint8Array(4));
    name = `dashboard${Array.from(drawn, (n) => letters[n % letters.length]).join('')}`;
    keep(localStorage, NAME, name);
  }
  return name;
}

export function nameDevice(name) {
  keep(localStorage, NAME, name);
}

export function keepScreenKey(token) {
  keep(localStorage, KEY, token);
}

const heard = { signedOut: () => {}, answered: () => {}, silent: () => {}, gate: () => {} };
const GATE = new Set(['not_enrolled', 'screen_revoked', 'screen_expired', 'use_https']);

/** What the page does when the hub says the session is over, when it answers, when it does not, and when
 * the screen gate turns this browser away (docs/screens.md). */
export function listen(handlers) {
  Object.assign(heard, handlers);
}

/** One call. Answers what the hub answered (JSON), or throws `Refused` or `Unreachable`. */
export async function call(method, path, body) {
  const headers = { accept: 'application/json' };
  const signed = session.read();
  if (signed) headers.authorization = `Bearer ${signed.token}`;
  const key = kept(localStorage, KEY);
  if (key) headers['x-pos-screen'] = key;
  if (body !== undefined) headers['content-type'] = 'application/json';
  const stop = new AbortController();
  const timer = setTimeout(() => stop.abort(), WAIT_MS);
  let answer;
  try {
    answer = await fetch(path, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
      cache: 'no-store',
      credentials: 'omit',
      redirect: 'error',
      referrerPolicy: 'no-referrer',
      signal: stop.signal,
    });
  } catch {
    heard.silent();
    throw new Unreachable();
  } finally {
    clearTimeout(timer);
  }
  heard.answered();
  hubClock.set(Date.parse(answer.headers.get('date') || '')); // the hub's own clock, for every age the page says
  const renewed = answer.headers.get('x-pos-screen-renewed');
  if (renewed) keepScreenKey(renewed);
  let said = null;
  try {
    said = await answer.json();
  } catch {
    said = null;
  }
  if (answer.ok) return said;
  const detail = said && typeof said.detail === 'object' && said.detail !== null ? said.detail : {};
  const word = detail.error || (answer.headers.get('x-pos-enroll') ? 'not_enrolled' : '');
  const message = typeof detail.message === 'string' ? detail.message : typeof said?.detail === 'string' ? said.detail : '';
  if (answer.status === 401 && (word === 'sign_in' || word === 'signed_out')) {
    session.drop();
    heard.signedOut();
  }
  if (GATE.has(word)) {
    if (word === 'screen_revoked' || word === 'screen_expired') keepScreenKey(null); // that key opens nothing more
    heard.gate(word);
  }
  throw new Refused(answer.status, word, detail, message);
}

export const get = (path) => call('GET', path);
export const put = (path, body) => call('PUT', path, body);
export const post = (path, body) => call('POST', path, body ?? {});

/** Several readings at once, each on its own: one that fails is null and the rest still come.
 * `paths` is `{name: path}`; the answer `{name: what the hub said | null}`, and `failed`, the names that
 * did not come. A session that ran out, or a hub that does not answer, is thrown: nothing would come. */
export async function readAll(paths) {
  const names = Object.keys(paths);
  const settled = await Promise.allSettled(names.map((name) => get(paths[name])));
  const out = { failed: [] };
  let silent = 0;
  settled.forEach((result, i) => {
    if (result.status === 'fulfilled') {
      out[names[i]] = result.value;
      return;
    }
    out[names[i]] = null;
    out.failed.push(names[i]);
    const why = result.reason;
    if (why instanceof Unreachable) silent += 1;
    if (why instanceof Refused && why.status === 401) throw why;
  });
  if (names.length > 0 && silent === names.length) throw new Unreachable();
  return out;
}
