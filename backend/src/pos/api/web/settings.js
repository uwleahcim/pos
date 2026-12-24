// Settings: the hub's settings a manager changes from a browser (docs/web-dashboard.md, "Settings").
//
// The list at the left is the app's Location screen in small: the same headings, the same names. On a phone
// the list is one screen and a page the next. A page saves the way the app's settings do (docs/
// location-settings.md, "How a setting is saved"): nothing takes effect as it is changed; with the first
// change the one Save bar comes up at the foot of the screen with what is waiting on the left and Save on
// the right; what the hub refuses is said in that bar and the change keeps waiting; leaving with a change
// waiting asks first. While a change waits the page is not read again, so nothing typed is ever lost to a
// reading.

import { fill, h, icon, say } from './dom.js';
import { fields } from './fields.js';
import { Refused, Unreachable, get, put } from './hub.js';
import { GROUPS, PAGES } from './pages.js';
import { ask } from './signin.js';

const el = (id) => document.getElementById(id);

export function open(main, frame, rest) {
  const bar = { el: el('save'), says: el('save-says'), go: el('save-go') };
  const links = new Map();
  const menu = h(
    'nav',
    { class: 'menu', 'aria-label': 'Settings' },
    GROUPS.map((group) => [
      h('h2', {}, group.title),
      group.pages.map((page) => {
        const link = h('a', { href: `#settings/${page.key}` }, page.title);
        links.set(page.key, link);
        return link;
      }),
    ]),
  );
  const pane = h('section', { class: 'page' });
  const root = h('div', { class: 'settings on-list' }, menu, pane);
  fill(main, root);

  let shown = null; // the key in the address: '' is the list
  let open = null; // {page, draft, base, made}: the page that is drawn, once the hub answered about it
  let waiting = false; // a change is not saved
  let problem = ''; // what is wrong with it, said in the bar
  let saving = false;
  let turn = 0; // which page was asked for last: a slow answer about another page is dropped

  // --- the Save bar ----------------------------------------------------------------------------------------

  function drawBar() {
    bar.el.hidden = !waiting;
    bar.says.className = `save-says ${problem ? 'bad' : ''}`;
    say(bar.says, problem || 'Changes not saved');
    bar.go.disabled = saving;
    say(bar.go, saving ? 'Saving' : 'Save');
  }

  function touch() {
    if (!open) return;
    open.made.sync();
    waiting = JSON.stringify(open.page.out(open.draft)) !== open.base;
    problem = '';
    drawBar();
  }

  async function save() {
    if (!open || !waiting || saving) return;
    const { page, draft } = open;
    problem = (page.check && page.check(draft)) || '';
    if (problem) return drawBar();
    saving = true;
    drawBar();
    try {
      const kept = await put(`/settings/${page.key}`, page.out(draft));
      saving = false;
      waiting = false;
      drawBar();
      frame.note(`${page.title}: saved`);
      // what the hub kept is what the page now shows: a new row has its id, a list is in the hub's order
      draw(page, kept && typeof kept === 'object' ? { ...draft, ...kept } : draft, true);
      if (page.key === 'restaurant') frame.renamed((kept && kept.name) || '');
    } catch (err) {
      saving = false;
      if (err instanceof Unreachable) problem = 'The hub is not answering, so nothing was saved. The change is still here.';
      else if (err instanceof Refused && err.status === 401) problem = 'The hour of this PIN is over. Type a PIN at the top, then Save again.';
      else if (err instanceof Refused && err.word === 'read_only') problem = 'This hub is the standby: it reads only, and nothing was saved.';
      else if (err instanceof Refused && err.status === 403) problem = 'This PIN may not change the settings.';
      else problem = (err && err.message) || 'The hub would not save that.';
      drawBar();
    }
  }

  async function mayLeave() {
    if (!waiting) return true;
    if (!(await ask('Leave without saving?', 'Your changes are not saved.', 'Discard changes', 'Keep editing'))) return false;
    waiting = false;
    problem = '';
    drawBar();
    return true;
  }

  const unload = (event) => {
    if (!waiting) return;
    event.preventDefault();
    event.returnValue = '';
  };
  window.addEventListener('beforeunload', unload);
  bar.go.addEventListener('click', save);

  // --- a page ----------------------------------------------------------------------------------------------

  function head(page) {
    return [
      h('a', { class: 'back', href: '#settings' }, icon('left', 20), 'Settings'),
      h('div', { class: 'page-head' }, h('h2', {}, page.title), page.about ? h('p', {}, page.about) : null),
    ];
  }

  function draw(page, answer, keepFocus = false) {
    const focused = keepFocus && pane.contains(document.activeElement) ? document.activeElement.id : '';
    const draft = page.into ? page.into(structuredClone(answer)) : structuredClone(answer);
    const made = fields(touch);
    fill(pane, head(page), page.draw(draft, made));
    open = { page, draft, made, base: JSON.stringify(page.out(draft)), read: JSON.stringify(answer) };
    if (focused && document.getElementById(focused)) document.getElementById(focused).focus();
  }

  async function read(page, mine) {
    try {
      const answer = await get(`/settings/${page.key}`);
      if (mine !== turn) return;
      draw(page, answer);
    } catch (err) {
      if (mine !== turn) return;
      if (err instanceof Refused && err.status === 401) return; // the top bar says to type a PIN
      const again = h('button', { class: 'btn outlined', type: 'button', onclick: () => read(page, mine) }, 'Try again');
      fill(pane, head(page), h('p', { class: 'empty' }, err instanceof Unreachable ? 'The hub is not answering.' : 'The hub has not answered about this setting (an older hub: update it).'), again);
    }
  }

  function show(key) {
    shown = key;
    const page = PAGES.find((one) => one.key === key) || PAGES[0];
    root.className = `settings ${key ? 'on-page' : 'on-list'}`;
    for (const [name, link] of links) {
      if (name === page.key) link.setAttribute('aria-current', 'page');
      else link.removeAttribute('aria-current');
    }
    turn += 1;
    open = null;
    fill(pane, head(page));
    window.scrollTo(0, 0);
    return read(page, turn);
  }

  show(rest || '');

  return {
    /** Reads the page again, but never under a change that waits, and never a page that says the same. */
    async refresh() {
      if (!open || waiting || saving) return frame.read();
      const { page } = open;
      const mine = turn;
      const answer = await get(`/settings/${page.key}`);
      if (mine !== turn || waiting || saving) return;
      if (JSON.stringify(answer) !== open.read) {
        draw(page, answer, true);
        frame.note(`${page.title} was changed on another screen: this page shows it as it is now`);
      }
      frame.read();
    },
    async move(next) {
      if ((next || '') === shown) return true;
      if (!(await mayLeave())) return false;
      show(next || '');
      return true;
    },
    leave: mayLeave,
    close() {
      turn += 1;
      window.removeEventListener('beforeunload', unload);
      bar.go.removeEventListener('click', save);
      bar.el.hidden = true;
    },
  };
}
