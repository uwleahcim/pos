// The web dashboard's frame (docs/web-dashboard.md): who is signed in, which part is open, the top bar's one
// line, and reading again every twenty seconds while somebody is looking.
//
// A part (Now, Sales, System, Settings) is a module with `open(main, frame)`, which answers
// `{refresh(), move(rest), leave(), close()}`: `refresh` reads the hub again, `move` goes to a page within the
// part, `leave` says whether the part may be left (Settings asks when a change waits), `close` stops what it
// started.

import { fill, h, icon, say } from './dom.js';
import { Refused, Unreachable, get, listen, session } from './hub.js';
import * as now from './now.js';
import * as sales from './sales.js';
import * as settings from './settings.js';
import { ask, enrollSheet, httpsSheet, pinSheet, silentSheet } from './signin.js';
import * as system from './system.js';
import { clockTime } from './words.js';

const PARTS = [
  { id: 'now', name: 'Now', icon: 'now', module: now },
  { id: 'sales', name: 'Sales', icon: 'sales', module: sales },
  { id: 'system', name: 'System', icon: 'system', module: system },
  { id: 'settings', name: 'Settings', icon: 'settings', module: settings },
];
const EVERY_MS = 20000;

const el = (id) => document.getElementById(id);
const NOTE_MS = 6000;
const state = { me: null, over: false, silent: false, readMs: 0, figures: false, trouble: null, note: null, restaurant: '', open: null, hash: '', reading: false, gating: null };

// --- the top bar's one line ----------------------------------------------------------------------------------

function line() {
  const says = el('bar-says');
  let words = state.readMs ? `Live. Read at ${clockTime(state.readMs)}, and again by itself.` : '';
  let level = '';
  if (state.trouble) [words, level] = [state.trouble.words, state.trouble.level];
  if (state.note) [words, level] = [state.note.words, state.note.level];
  // (`figures`: the part on the page was read since it was opened. One opened while the hub is quiet has
  // none, only dashes, and the time of the part before is not theirs.)
  if (state.silent) [words, level] = [`The hub is not answering${state.figures ? `: figures of ${clockTime(state.readMs)}` : ''}`, 'bad'];
  if (state.over) [words, level] = ['The hour of this PIN is over. Type a PIN to read on.', 'bad'];
  says.className = `bar-says ${level}`;
  say(says, words);
  say(el('bar-sign'), state.over ? 'Type a PIN' : 'Sign out');
}

const frame = {
  /** What a part found wrong, for the top bar: `{words, level}` or null. */
  trouble(found) {
    state.trouble = found;
    line();
  },
  /** What a tap just did, or why it could not: said in the top bar's line for a few seconds. */
  note(words, level = '') {
    const mine = { words, level };
    state.note = mine;
    line();
    setTimeout(() => {
      if (state.note !== mine) return;
      state.note = null;
      line();
    }, NOTE_MS);
  },
  /** How many things need somebody: the mark on the Now button. */
  needs(count) {
    const mark = document.querySelector('#nav-now .mark');
    if (!mark) return;
    say(mark, count > 0 ? String(count) : '');
    mark.classList.toggle('on', count > 0);
  },
  read() {
    state.readMs = Date.now();
    state.figures = true;
    line();
  },
  go(hash) {
    location.hash = hash;
  },
  restaurant: () => state.restaurant,
  /** The restaurant's name was just changed in Settings. */
  renamed(name) {
    state.restaurant = name;
    if (state.open) titles(state.open.part);
  },
};

// --- the parts -----------------------------------------------------------------------------------------------

function wanted() {
  const [id, ...rest] = location.hash.replace(/^#\/?/, '').split('/');
  return { part: PARTS.find((part) => part.id === id) || PARTS[0], rest: rest.join('/') };
}

function drawNav(current) {
  fill(
    el('nav'),
    PARTS.map((part) => h('a', { id: `nav-${part.id}`, href: `#${part.id}`, 'aria-current': part === current ? 'page' : null }, h('span', { class: 'pill' }, icon(part.icon, 22)), h('span', {}, part.name), part.id === 'now' ? h('span', { class: 'mark', 'aria-label': 'things that need somebody' }) : null)),
  );
}

function titles(part) {
  fill(el('bar-title'), h('span', { class: 'only-wide' }, part.name), h('span', { class: 'only-narrow' }, state.restaurant || 'Web dashboard'));
  document.title = `${part.name} · ${state.restaurant || 'POS dashboard'}`;
  say(el('brand-name'), state.restaurant || 'Web dashboard');
}

/** The hour of the PIN is over: the page keeps the figures it has and says so, until a PIN is typed. */
function over() {
  state.over = true;
  line();
}

async function refresh() {
  if (!state.open || state.reading || state.over) return;
  if (!session.read()) {
    // The session ran out by this device's clock, in the second the hub's does. The page asks nothing more
    // from here, so the hub never gets to say so: it is said here, or the old figures would stand as live.
    over();
    return;
  }
  state.reading = true;
  el('bar-again').classList.add('turning');
  try {
    await state.open.page.refresh();
  } catch (err) {
    if (!(err instanceof Unreachable) && !(err instanceof Refused)) console.error(err);
  } finally {
    state.reading = false;
    setTimeout(() => el('bar-again').classList.remove('turning'), 700);
  }
}

async function go() {
  const { part, rest } = wanted();
  const here = state.open;
  if (here && here.part === part) {
    if (await here.page.move(rest)) state.hash = location.hash;
    else history.replaceState(null, '', state.hash || `#${part.id}`);
    return;
  }
  if (here) {
    if (!(await here.page.leave())) {
      history.replaceState(null, '', state.hash);
      return;
    }
    here.page.close();
  }
  const mark = document.querySelector('#nav-now .mark');
  const needs = mark ? mark.textContent : '';
  drawNav(part);
  frame.needs(Number(needs) || 0);
  titles(part);
  state.trouble = null;
  state.figures = false;
  line();
  window.scrollTo(0, 0);
  state.hash = location.hash;
  state.open = { part, page: part.module.open(el('main'), frame, rest) };
  await refresh();
}

// --- signing in, and being turned away -----------------------------------------------------------------------

async function standing() {
  for (;;) {
    try {
      return await get('/screens/me');
    } catch (err) {
      if (err instanceof Refused && err.word === 'use_https') return { encrypted_only: true, encrypted: false, tls: null };
      await silentSheet();
    }
  }
}

async function enter({ whole }) {
  state.me = await standing();
  if (state.me.encrypted_only && !state.me.encrypted) await httpsSheet(state.me);
  if (!session.read()) await pinSheet(state.me, { whole });
  if (state.me.enrolled_only && !state.me.enrolled) await enrollSheet();
  state.over = false;
  const signed = session.read();
  say(el('bar-who'), signed ? signed.name : '');
  line();
}

function gate(word) {
  if (state.gating) return;
  const sheet = word === 'use_https' ? httpsSheet(state.me || {}) : session.read() ? enrollSheet() : null;
  if (!sheet) return;
  state.gating = sheet.then(() => {
    state.gating = null;
    refresh();
  });
}

async function sign() {
  if (state.over || !session.read()) {
    await enter({ whole: false });
    await refresh();
    return;
  }
  if (state.open && !(await state.open.page.leave())) return;
  if (!(await ask('Sign out?', 'The dashboard closes on this browser until a PIN is typed again.', 'Sign out', 'Stay'))) return;
  session.drop();
  location.reload();
}

async function start() {
  el('bar-again').append(icon('again', 20));
  el('bar-again').addEventListener('click', refresh);
  el('bar-sign').addEventListener('click', sign);
  listen({
    signedOut: over,
    silent() {
      state.silent = true;
      line();
    },
    answered() {
      if (!state.silent) return;
      state.silent = false;
      line();
    },
    gate,
  });
  drawNav(wanted().part);
  await enter({ whole: true });
  try {
    state.restaurant = ((await get('/settings/restaurant')) || {}).name || '';
  } catch {
    state.restaurant = '';
  }
  window.addEventListener('hashchange', go);
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') refresh();
  });
  setInterval(() => {
    if (document.visibilityState === 'visible' && !document.querySelector('#veil:not([hidden])')) refresh();
  }, EVERY_MS);
  await go();
}

start();
