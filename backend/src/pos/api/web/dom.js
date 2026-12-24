// Making the page's elements (docs/web-dashboard.md, "For developers").
//
// Everything the hub answers reaches the page as text (`textContent`, a text node), never as markup: a
// dish, a guest or a screen is named by whoever typed it. Nothing here sets innerHTML, and the page's
// policy (pos/api/dashboard.py) would not run a script that got in anyway.

const SVG = 'http://www.w3.org/2000/svg';

function put(el, kids) {
  for (const kid of kids.flat(Infinity)) {
    if (kid !== null && kid !== undefined && kid !== false) el.append(kid);
  }
  return el;
}

/** An element: `h('button', {class: 'btn', onclick: go}, 'Save')`. A string child is text. */
export function h(tag, props, ...kids) {
  const el = document.createElement(tag);
  for (const [name, value] of Object.entries(props || {})) {
    if (value === null || value === undefined || value === false) continue;
    if (name === 'class') el.className = value;
    else if (name.startsWith('on')) el.addEventListener(name.slice(2), value);
    else if (name === 'data') Object.assign(el.dataset, value);
    else if (name in el && !name.startsWith('aria')) el[name] = value;
    else el.setAttribute(name, value === true ? '' : String(value));
  }
  return put(el, kids);
}

/** An element of a drawing. */
export function s(tag, attrs, ...kids) {
  const el = document.createElementNS(SVG, tag);
  for (const [name, value] of Object.entries(attrs || {})) {
    if (value === null || value === undefined || value === false) continue;
    if (name.startsWith('on')) el.addEventListener(name.slice(2), value);
    else el.setAttribute(name, String(value));
  }
  return put(el, kids);
}

/** Puts `kids` in place of what `el` holds. */
export function fill(el, ...kids) {
  el.replaceChildren();
  return put(el, kids);
}

/** Sets an element's words only when they differ, so a reading that changed nothing touches nothing. */
export function say(el, words) {
  const text = words === null || words === undefined ? '' : String(words);
  if (el.textContent !== text) el.textContent = text;
  return el;
}

// The dashboard's own small drawings, each on a 24 by 24 square: lines only, in the color of the words
// beside them.
const ICONS = {
  now: [['polyline', { points: '3,12 8,12 10.5,5 13.5,19 16,12 21,12' }]],
  sales: [['path', { d: 'M5 20v-8M12 20V5M19 20v-5' }]],
  system: [['rect', { x: 3, y: 4, width: 18, height: 12, rx: 2 }], ['path', { d: 'M8 20h8M12 16v4' }]],
  settings: [
    ['path', { d: 'M4 7h9M19 7h1M4 17h1M11 17h9' }],
    ['circle', { cx: 16, cy: 7, r: 2.5 }],
    ['circle', { cx: 8, cy: 17, r: 2.5 }],
  ],
  again: [['path', { d: 'M20 12a8 8 0 1 1-2.6-5.9' }], ['polyline', { points: '20,3.5 20,8 15.5,8' }]],
  alert: [['path', { d: 'M12 4l9 15.5H3z' }], ['path', { d: 'M12 10v4M12 16.6v.4' }]],
  stop: [['circle', { cx: 12, cy: 12, r: 9 }], ['path', { d: 'M9 9l6 6M15 9l-6 6' }]],
  info: [['circle', { cx: 12, cy: 12, r: 9 }], ['path', { d: 'M12 11v6M12 7.4v.4' }]],
  calm: [['circle', { cx: 12, cy: 12, r: 9 }], ['path', { d: 'M8.5 14.5c1 1.2 2.2 1.8 3.5 1.8s2.5-.6 3.5-1.8M9 10v.4M15 10v.4' }]],
  up: [['path', { d: 'M12 19V5M6 11l6-6 6 6' }]],
  down: [['path', { d: 'M12 5v14M6 13l6 6 6-6' }]],
  level: [['path', { d: 'M5 9h14M5 15h14' }]],
  rows: [['path', { d: 'M4 6h16M4 12h16M4 18h16' }]],
  bars: [['path', { d: 'M5 20v-8M12 20V5M19 20v-5' }]],
  right: [['polyline', { points: '9,6 15,12 9,18' }]],
  left: [['polyline', { points: '15,6 9,12 15,18' }]],
  upward: [['polyline', { points: '6,15 12,9 18,15' }]],
  downward: [['polyline', { points: '6,9 12,15 18,9' }]],
  remove: [['path', { d: 'M7 7l10 10M17 7L7 17' }]],
  star: [['polygon', { points: '12,3.5 14.6,9 20.5,9.7 16.1,13.8 17.3,19.7 12,16.7 6.7,19.7 7.9,13.8 3.5,9.7 9.4,9' }]],
  printer: [
    ['path', { d: 'M7 9V4h10v5' }],
    ['rect', { x: 4, y: 9, width: 16, height: 8, rx: 2 }],
    ['path', { d: 'M7 14h10v6H7z' }],
  ],
  screen: [['rect', { x: 5, y: 3, width: 14, height: 18, rx: 2.5 }], ['path', { d: 'M11 17.5h2' }]],
  flame: [['path', { d: 'M12 3c1 3.5 5 5.5 5 10a5 5 0 0 1-10 0c0-1.8.8-3 1.8-4 .4 1.4 1.2 2.2 2.2 2.6C10.6 9 11 6 12 3z' }]],
  clock: [['circle', { cx: 12, cy: 12, r: 9 }], ['path', { d: 'M12 7v5l3.5 2' }]],
  link: [['path', { d: 'M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1' }]],
  lock: [['rect', { x: 5, y: 11, width: 14, height: 9, rx: 2 }], ['path', { d: 'M8 11V8a4 4 0 0 1 8 0v3' }]],
};

/** One of the dashboard's drawings, `size` pixels square. It says nothing to a screen reader: the words
 * beside it do. */
export function icon(name, size = 20) {
  const parts = ICONS[name] || ICONS.info;
  return s(
    'svg',
    {
      viewBox: '0 0 24 24',
      width: size,
      height: size,
      fill: 'none',
      stroke: 'currentColor',
      'stroke-width': 2,
      'stroke-linecap': 'round',
      'stroke-linejoin': 'round',
      'aria-hidden': 'true',
    },
    parts.map(([tag, attrs]) => s(tag, attrs)),
  );
}
