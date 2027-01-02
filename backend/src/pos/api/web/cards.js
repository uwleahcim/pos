// The pieces every part's cards are made of (docs/web-dashboard.md, "For developers").

import { fill, h, icon } from './dom.js';

/** A card: its title, what stands at the right of the title (`tools`), a body that scrolls inside the card's
 * own height, and a foot for its buttons where it has any. */
export function card(title, cls = '', { tools = [], foot = false } = {}) {
  const body = h('div', { class: 'card-body' });
  const footer = foot ? h('div', { class: 'card-foot' }) : null;
  const el = h('section', { class: `card ${cls}`, 'aria-label': title }, h('div', { class: 'card-head' }, h('h2', {}, title), tools), body, footer);
  return { el, body, foot: footer };
}

const drawn = new WeakMap();

/** Draws `el` again from `data` only when `data` differs from what it was drawn from last, and keeps how far
 * the reader had scrolled: a reading that changed nothing touches nothing, and one that did moves nothing
 * under a finger (docs/nothing-shifts.md). */
export function redraw(el, data, build) {
  const now = JSON.stringify(data);
  if (drawn.get(el) === now) return;
  drawn.set(el, now);
  const top = el.scrollTop;
  fill(el, build());
  el.scrollTop = top;
}

/** A small button that is only a drawing, named for a screen reader. */
export function tool(name, label, onclick) {
  return h('button', { class: 'tool', type: 'button', title: label, 'aria-label': label, onclick }, icon(name, 20));
}

/** A figure with its name over it and a line under it. */
export function tile(name, value, more) {
  return h('div', { class: 'tile' }, h('div', { class: 'tile-name' }, name), h('div', { class: 'tile-value' }, value), h('div', { class: 'tile-more' }, more || ''));
}

/** A list of lines: `{name, small, whole, says, level, dot, act}`; `dot` is a level for a round mark before
 * the name, `act` a button after what the line says. A `whole` line cuts no words: it takes as many lines
 * of type as they need. */
export function lines(rows, none) {
  if (rows.length === 0) return h('p', { class: 'empty' }, none);
  return h(
    'ul',
    { class: 'rows' },
    rows.map((row) =>
      h(
        'li',
        {},
        row.dot === undefined ? null : h('span', { class: `dot ${row.dot}` }),
        h('span', { class: row.whole ? 'row-name whole' : 'row-name' }, row.name, row.small ? h('small', {}, row.small) : null),
        row.says === undefined ? null : h('span', { class: `row-says ${row.level || ''}` }, row.says),
        row.act || null,
      ),
    ),
  );
}

/** A card whose drawing has its figures as a table too: the button at the right of the title turns the one
 * into the other. `draw(body, asTable)` fills the body. */
export function withTable(title, cls, draw) {
  let asTable = false;
  const button = tool('rows', 'Show as a table', () => {
    asTable = !asTable;
    button.setAttribute('aria-pressed', String(asTable));
    button.title = asTable ? 'Show as a drawing' : 'Show as a table';
    button.setAttribute('aria-label', button.title);
    made.again();
  });
  button.setAttribute('aria-pressed', 'false');
  const made = card(title, cls, { tools: [button] });
  made.again = () => draw(made.body, asTable);
  return made;
}

/** The minute it is, for a card that says how long ago: such a card is drawn again when the minute turns. */
export const minute = (ms) => Math.floor(ms / 60000);
