// The dashboard's drawings (docs/web-dashboard.md, "The charts"): columns for two days side by side, ranked
// bars, one whole split into its parts, and the table every drawing has beside it.
//
// The rules they keep: one axis; one hue for what is counted and gray for what it is held against; a color
// belongs to the thing it names, whatever else is on the page; thin marks with a little air between them;
// every figure is also words (a legend, a table, the name of a mark for a screen reader), so no figure is
// only a color or only a hover. The colors themselves are in dashboard.css and were checked for
// color-blind readers on both surfaces.

import { fill, h, s } from './dom.js';
import { roundDollars } from './words.js';

// --- the one box of figures that follows the pointer --------------------------------------------------------

let box = null;

function tipBox() {
  if (!box) {
    box = h('div', { class: 'tip', role: 'tooltip', hidden: true });
    document.body.append(box);
  }
  return box;
}

/** Shows the figures of one mark beside the point `(x, y)` of the window. `rows` are `{key, name, value}`:
 * the value leads, a short stroke of the mark's color names it. */
export function showTip(x, y, title, rows) {
  const el = tipBox();
  fill(
    el,
    h('div', { class: 'tip-title' }, title),
    rows.map((row) => h('div', { class: 'tip-row' }, h('i', { class: row.key || '' }), h('span', {}, row.name), h('strong', {}, row.value))),
  );
  el.hidden = false;
  const { width, height } = el.getBoundingClientRect();
  const left = x + 14 + width > window.innerWidth - 8 ? x - 14 - width : x + 14;
  const top = Math.min(Math.max(8, y - height / 2), window.innerHeight - height - 8);
  el.style.left = `${Math.max(8, left)}px`;
  el.style.top = `${top}px`;
}

export function hideTip() {
  if (box) box.hidden = true;
}

// The box belongs to the mark under the pointer: when the page scrolls or another part opens, that mark is
// no longer there.
window.addEventListener('scroll', hideTip, { passive: true, capture: true });
window.addEventListener('hashchange', hideTip);

function tipOn(el, title, rows) {
  el.addEventListener('pointermove', (event) => showTip(event.clientX, event.clientY, title, rows));
  el.addEventListener('pointerleave', hideTip);
  el.addEventListener('focus', () => {
    const at = el.getBoundingClientRect();
    showTip(at.left + at.width / 2, at.top + Math.min(at.height / 2, 60), title, rows);
  });
  el.addEventListener('blur', hideTip);
  el.addEventListener('pointercancel', hideTip);
}

// --- columns: two days, hour by hour -------------------------------------------------------------------------

function step(most, lines) {
  const rough = most / lines;
  const power = 10 ** Math.floor(Math.log10(Math.max(rough, 1)));
  const found = [1, 2, 2.5, 5, 10].map((n) => n * power).find((n) => n >= rough);
  return found || 10 * power;
}

function column(x, base, width, height, cls) {
  if (height <= 0) return null;
  const r = Math.min(4, width / 2, height);
  const y = base - height;
  const d = `M${x},${base}V${y + r}Q${x},${y} ${x + r},${y}H${x + width - r}Q${x + width},${y} ${x + width},${y + r}V${base}Z`;
  return s('path', { d, class: cls });
}

/** Columns for two days side by side: `rows` are `{label, a, b, said}`, `a` what is counted (in the hue) and
 * `b` what it is held against (gray), both numbers; `said` the two as words, for the box of figures and for
 * a screen reader. With one name there is one column to a row, and `b` is not read. Draws itself again when
 * its room changes. */
export function columns(first, label) {
  let names = first;
  const root = h('div', { class: 'chart' });
  let rows = [];
  const draw = () => {
    const width = root.clientWidth;
    const height = root.clientHeight;
    if (width < 40 || height < 40) return;
    const left = 46;
    const right = 6;
    const top = 16;
    const bottom = 22;
    const plotW = width - left - right;
    const plotH = height - top - bottom;
    const base = top + plotH;
    const two = names.length > 1;
    const most = Math.max(1, ...rows.flatMap((row) => (two ? [row.a, row.b] : [row.a])));
    const each = step(most, 4);
    const ceiling = Math.ceil(most / each) * each;
    const svg = s('svg', { viewBox: `0 0 ${width} ${height}`, role: 'group', 'aria-label': label });
    for (let value = 0; value <= ceiling + each / 2; value += each) {
      const y = Math.round(base - (value / ceiling) * plotH) + 0.5;
      svg.append(s('line', { x1: left, x2: width - right, y1: y, y2: y, class: value === 0 ? 'base-line' : 'grid-line' }));
      svg.append(s('text', { x: left - 8, y: y + 4, 'text-anchor': 'end', class: 'axis-text' }, roundDollars(value)));
    }
    const band = plotW / Math.max(1, rows.length);
    const bar = Math.max(3, Math.min(24, two ? (band - 8) / 2 - 1 : band - 8));
    const every = band < 30 ? 3 : band < 44 ? 2 : 1;
    const best = rows.reduce((found, row, i) => (row.a > (rows[found]?.a ?? -1) ? i : found), 0);
    rows.forEach((row, i) => {
      const middle = left + i * band + band / 2;
      const figures = names.map((name, n) => ({ key: n === 0 ? '' : 'beside', name, value: row.said[n] }));
      const hit = s('rect', { x: left + i * band, y: top - 12, width: band, height: plotH + 12, class: 'hit', tabindex: 0, role: 'img', 'aria-label': `${row.label}: ${figures.map((figure) => `${figure.name} ${figure.value}`).join(', ')}` });
      tipOn(hit, row.label, figures);
      svg.append(hit);
      const at = two ? middle + 1 : middle - bar / 2;
      if (two) svg.append(column(middle - bar - 1, base, bar, (row.b / ceiling) * plotH, 'col-b') || '');
      svg.append(column(at, base, bar, (row.a / ceiling) * plotH, 'col-a') || '');
      if (i === best && row.a > 0) {
        svg.append(s('text', { x: at + bar / 2, y: base - (row.a / ceiling) * plotH - 5, 'text-anchor': 'middle', class: 'end-text' }, roundDollars(row.a)));
      }
      if (i % every === 0) svg.append(s('text', { x: middle, y: height - 6, 'text-anchor': 'middle', class: 'axis-text' }, row.label));
    });
    fill(root, svg);
  };
  new ResizeObserver(draw).observe(root);
  return {
    el: root,
    /** New rows, and new names for the two days where the day they are held against changed. */
    update(next, named) {
      rows = next;
      if (named) names = named;
      draw();
    },
  };
}

/** The two names of a columns drawing, each with its swatch. */
export function legend(names) {
  return h('div', { class: 'legend' }, h('span', { class: 'key' }, h('i', {}), names[0]), h('span', { class: 'key' }, h('i', { class: 'beside' }), names[1]));
}

// --- ranked bars: one hue, the figure at the tip -------------------------------------------------------------

/** One bar for each of `rows` (`{name, value, says, more}`), the longest first as the hub sent them, all in
 * the one hue: the length says how much, and the figure stands at the end in words. */
export function ranked(rows) {
  const most = Math.max(0.01, ...rows.map((row) => row.value));
  return h(
    'ul',
    { class: 'bars' },
    rows.map((row) => {
      const bar = h('div', { class: 'bars-fill' });
      bar.style.width = `${Math.max(0, (row.value / most) * 100)}%`;
      return h('li', {}, h('span', { class: 'bars-name', title: row.name }, row.name), h('div', { class: 'bars-track' }, bar), h('span', { class: 'bars-value' }, row.says, row.more ? h('small', {}, row.more) : null));
    }),
  );
}

// --- one whole, split into its parts -------------------------------------------------------------------------

/** A tall bar split into `parts` (`{name, value, says, slot}`), and under it each part by name with its
 * figure. `slot` is the part's own color (s1 to s4) wherever it shows: it follows the thing, not its rank. */
export function segmented(parts, label) {
  const whole = parts.reduce((sum, part) => sum + part.value, 0);
  const shown = parts.filter((part) => part.value > 0);
  const share = (part) => (whole > 0 ? part.value / whole : 0);
  const words = (part) => `${Math.round(share(part) * 100)}%`;
  const bar = h(
    'div',
    { class: 'seg', role: 'group', 'aria-label': label },
    shown.map((part) => {
      const block = h('div', { class: `seg-part ${part.slot}`, tabindex: 0, role: 'img', 'aria-label': `${part.name}: ${part.says}, ${words(part)}` }, share(part) >= 0.14 ? words(part) : '');
      block.style.flex = `${part.value} 1 0`;
      tipOn(block, part.name, [
        { key: part.slot, name: 'Sales', value: part.says },
        { key: part.slot, name: 'Share', value: words(part) },
      ]);
      return block;
    }),
  );
  const list = h(
    'ul',
    { class: 'seg-legend' },
    parts.map((part) => h('li', {}, h('span', { class: 'key' }, h('i', { class: part.slot })), h('span', { class: 'row-name' }, part.name, part.more ? h('small', {}, part.more) : null), h('span', { class: 'row-says' }, h('strong', {}, part.says))),
    ),
  );
  return h('div', {}, whole > 0 ? bar : null, list);
}

// --- the table beside a drawing ------------------------------------------------------------------------------

const cls = (col) => [col?.num ? 'num' : '', col?.wide ? 'wide' : '', col?.wraps ? 'wraps' : ''].join(' ').trim();

/** A table: `head` is `[name | {name, num, wide, wraps}]`, `rows` lists of cells (a string, or an element).
 * A `num` column is figures, set to the right; a `wide` column is left out on a phone, where the table keeps
 * what is acted on; a `wraps` column may take two lines. */
export function table(head, rows) {
  const cols = head.map((col) => (typeof col === 'string' ? { name: col } : col));
  return h(
    'table',
    { class: 'table' },
    h('thead', {}, h('tr', {}, cols.map((col) => h('th', { class: cls(col), scope: 'col' }, col.name)))),
    h('tbody', {}, rows.map((row) => h('tr', {}, row.map((cell, i) => h('td', { class: cls(cols[i]) }, cell))))),
  );
}
