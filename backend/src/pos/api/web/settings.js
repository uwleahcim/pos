// Settings: the hub's settings a manager changes from a browser (docs/web-dashboard.md, "Settings").
//
// The list at the left is the app's Location screen in small: the same headings, the same names. On a phone
// the list is one screen and a page the next. A page saves the way the app's settings do (docs/
// location-settings.md, "How a setting is saved"): nothing takes effect as it is changed; with the first
// change the one Save bar comes up at the foot of the screen with what is waiting on the left and Save on
// the right; what the hub refuses is said in that bar and the change keeps waiting; leaving with a change
// waiting asks first. While a change waits the page is not read again, so nothing typed is ever lost to a
// reading.
//
// Picking a page moves nothing but the page. Beside each other the list and the page are two panels, each
// scrolling by itself, and the window does not scroll at all: the list stays exactly where the hand left it,
// and the page's panel keeps what it shows until the hub has answered about the next one, so it changes once
// and is never seen empty. On a phone, where the list is a screen of its own, going back to it brings it back
// where it stood.

import { fill, h, icon, say } from './dom.js';
import { fields } from './fields.js';
import { Refused, Unreachable, get, put } from './hub.js';
import { GROUPS, PAGES } from './pages.js';
import { ask } from './signin.js';

const el = (id) => document.getElementById(id);

/** From this width on the list and the page are beside each other (the style sheet's own number). */
const BESIDE = '(min-width: 720px)';
/** A hub that takes longer than this to answer about a page is shown to be awaited. */
const SLOW_MS = 300;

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
  const beside = window.matchMedia(BESIDE);
  // (the style sheet's word for "the window does not scroll here: the two panels do")
  document.body.classList.add('panes');
  fill(main, root);

  let shown = null; // the key in the address: '' is the list
  let open = null; // {page, draft, base, made}: the page that is drawn, once the hub answered about it
  let waiting = false; // a change is not saved
  let problem = ''; // what is wrong with it, said in the bar
  let saving = false;
  let turn = 0; // which page was asked for last: a slow answer about another page is dropped
  let listAt = 0; // on a phone: how far down the list stood when a page was opened from it
  let menuTouched = 0; // when a hand last scrolled the list
  let asking = 0; // how many readings of a page are on their way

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

  /** The page's panel is the hand's again: what it shows is the page that was asked for. */
  function settled() {
    pane.inert = false;
    pane.removeAttribute('aria-busy');
    pane.classList.remove('waits');
  }

  /** Draws `page` as the hub answered it. `again` is the same page drawn once more (after Save, or changed
   * on another screen): the panel stays where it was scrolled to and the box being typed in keeps the
   * cursor. A page that was just picked starts at its top. */
  function draw(page, answer, again = false) {
    const focused = again && pane.contains(document.activeElement) ? document.activeElement.id : '';
    const at = again ? pane.scrollTop : 0;
    const draft = page.into ? page.into(structuredClone(answer)) : structuredClone(answer);
    const made = fields(touch);
    fill(pane, head(page), page.draw(draft, made));
    open = { page, draft, made, base: JSON.stringify(page.out(draft)), read: JSON.stringify(answer) };
    settled();
    pane.scrollTop = at;
    if (focused && document.getElementById(focused)) document.getElementById(focused).focus({ preventScroll: true });
  }

  async function read(page, mine) {
    asking += 1;
    try {
      const answer = await get(`/settings/${page.key}`);
      if (mine === turn) draw(page, answer);
    } catch (err) {
      if (mine !== turn) return;
      settled();
      pane.scrollTop = 0;
      // (the hour of the PIN is over: the top bar says to type one, and the page is read once it is typed)
      if (err instanceof Refused && err.status === 401) return void fill(pane, head(page));
      const again = h('button', { class: 'btn outlined', type: 'button', onclick: () => read(page, mine) }, 'Try again');
      fill(pane, head(page), h('p', { class: 'empty' }, err instanceof Unreachable ? 'The hub is not answering.' : 'The hub has not answered about this setting (an older hub: update it).'), again);
    } finally {
      asking -= 1;
    }
  }

  // --- the list stays where the hand left it -----------------------------------------------------------------

  for (const kind of ['wheel', 'touchmove', 'keydown', 'pointerdown']) {
    menu.addEventListener(kind, () => (menuTouched = performance.now()), { passive: true });
  }

  /** Nothing a pick does may scroll the list: it is put back where it stood, now and once the page is drawn,
   * unless a hand has scrolled it since. */
  function holdMenu(at, since) {
    const back = () => {
      if (menuTouched <= since && menu.scrollTop !== at) menu.scrollTop = at;
    };
    back();
    requestAnimationFrame(back);
  }

  const pageOf = (key) => PAGES.find((one) => one.key === key) || PAGES[0];

  async function show(key) {
    const from = shown;
    const menuAt = menu.scrollTop;
    const since = performance.now();
    shown = key;
    const page = pageOf(key);
    if (!beside.matches && key && !from) listAt = window.scrollY; // a phone: from the list into a page
    root.className = `settings ${key ? 'on-page' : 'on-list'}`;
    for (const [name, link] of links) {
      if (name === page.key) link.setAttribute('aria-current', 'page');
      else link.removeAttribute('aria-current');
    }
    turn += 1;
    const mine = turn;
    open = null;
    if (beside.matches && pane.firstChild) {
      // the panel keeps the page it shows, out of the hand's reach, until the hub has answered about this one
      pane.inert = true;
      pane.setAttribute('aria-busy', 'true');
      setTimeout(() => mine === turn && !open && pane.inert && pane.classList.add('waits'), SLOW_MS);
    } else {
      fill(pane, head(page));
      // a phone: a page starts at its top, and the list comes back where it stood
      if (!beside.matches) window.scrollTo(0, key ? 0 : listAt);
    }
    holdMenu(menuAt, since);
    await read(page, mine);
    holdMenu(menuAt, since);
  }

  show(rest || '');

  return {
    /** Reads the page again, but never under a change that waits, and never a page that says the same. */
    async refresh() {
      // (a page that could not be read, since the hour of the PIN was over, is read now)
      if (!open && !asking && shown !== null) await read(pageOf(shown), turn);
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
      document.body.classList.remove('panes');
    },
  };
}
