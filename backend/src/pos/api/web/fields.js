// The controls a settings page is made of (docs/web-dashboard.md, "Settings").
//
// Each is the app's own control for that job: a switch, a box of minutes, a list that is typed into and put
// in order, buttons of which the picked one is highlighted (no tick). A control changes the page's draft
// and says so (`touch`); nothing is sent to the hub before Save. A control that hangs on another (`when`)
// stays where it is and goes pale when the other is off, so a switch moves nothing on the page.

import { fill, h, icon } from './dom.js';

let serial = 0;
const fresh = () => `field-${(serial += 1)}`;

function words(title, about, forId) {
  const line = h('div', { class: 'field-about' });
  const sync = () => {
    const now = typeof about === 'function' ? about() : about || '';
    if (line.textContent !== now) line.textContent = now;
    line.hidden = !now;
  };
  sync();
  return { el: h(forId ? 'label' : 'div', { class: 'field-words', for: forId || null }, h('div', { class: 'field-title' }, title), line), sync };
}

/** The whole number a box holds: null for an empty box, NaN for anything that is no whole number. */
function wholeOf(text) {
  const typed = text.trim();
  if (typed === '') return null;
  return /^\d{1,6}$/.test(typed) ? Number(typed) : NaN;
}

function numberBox(get, set, touch, { label, unit, placeholder } = {}) {
  const key = fresh();
  const shown = get();
  const box = h('input', { class: 'box short', id: key, type: 'text', inputMode: 'numeric', autocomplete: 'off', maxLength: 6, placeholder: placeholder || '', value: shown === null || shown === undefined ? '' : String(shown) });
  box.addEventListener('input', () => {
    set(wholeOf(box.value));
    touch();
  });
  const el = h('div', {}, label ? h('label', { for: key }, label) : null, h('span', { class: 'unit' }, box, unit || null));
  return { el, box, key };
}

/** The controls of one page: each maker adds to `made`, which the page asks to `sync` after any change. */
export function fields(touch) {
  const made = [];
  const add = (field) => {
    made.push(field);
    field.sync();
    return field.el;
  };
  const off = (el, when, controls) => {
    const disabled = when ? !when() : false;
    el.classList.toggle('off', disabled);
    for (const control of controls()) control.disabled = disabled;
  };

  return {
    sync() {
      for (const field of made) field.sync();
    },

    /** A heading over the controls that follow, with a line about them. */
    part(title, about) {
      return h('div', { class: 'part' }, title, about ? h('div', { class: 'field-about' }, about) : null);
    },

    /** A line of plain words. */
    note(about) {
      return h('p', { class: 'field-note' }, about);
    },

    /** A switch. */
    toggle({ title, about, get, set, when }) {
      const key = fresh();
      const input = h('input', { type: 'checkbox', id: key, role: 'switch' });
      input.checked = Boolean(get());
      input.addEventListener('change', () => {
        set(input.checked);
        touch();
      });
      const said = words(title, about, key);
      const el = h('div', { class: 'field' }, said.el, h('span', { class: 'switch' }, input, h('span', {})));
      return add({ el, sync: () => (said.sync(), off(el, when, () => [input])) });
    },

    /** A box for a whole number, with its unit after it. */
    number({ title, about, unit, get, set, when, placeholder }) {
      const made1 = numberBox(get, set, touch, { unit, placeholder });
      const said = words(title, about, made1.key);
      const el = h('div', { class: 'field' }, said.el, made1.el);
      return add({ el, sync: () => (said.sync(), off(el, when, () => [made1.box])) });
    },

    /** Several boxes for whole numbers on one line: `cells` are `{label, unit, get, set, placeholder}`. */
    numbers({ title, about, cells, when }) {
      const boxes = cells.map((cell) => numberBox(cell.get, cell.set, touch, cell));
      const said = words(title, about);
      const el = h('div', { class: 'field wrap' }, said.el, h('div', { class: 'pair' }, boxes.map((box) => box.el)));
      return add({ el, sync: () => (said.sync(), off(el, when, () => boxes.map((box) => box.box))) });
    },

    /** A box of words on one line. */
    text({ title, about, get, set, when, max = 200, placeholder, kind = 'text' }) {
      const key = fresh();
      const box = h('input', { class: 'box', id: key, type: kind, maxLength: max, autocomplete: 'off', placeholder: placeholder || '', value: get() || '' });
      box.addEventListener('input', () => {
        set(box.value);
        touch();
      });
      const said = words(title, about, key);
      const el = h('div', { class: 'field stack' }, said.el, box);
      return add({ el, sync: () => (said.sync(), off(el, when, () => [box])) });
    },

    /** A box of several lines, one thing a line: the value is the list of lines that hold something. */
    lines({ title, about, get, set, when, rows = 3, placeholder }) {
      const key = fresh();
      const box = h('textarea', { class: 'box', id: key, rows, placeholder: placeholder || '', value: (get() || []).join('\n') });
      box.addEventListener('input', () => {
        set(box.value.split('\n').map((line) => line.trim()).filter(Boolean));
        touch();
      });
      const said = words(title, about, key);
      const el = h('div', { class: 'field stack' }, said.el, box);
      return add({ el, sync: () => (said.sync(), off(el, when, () => [box])) });
    },

    /** Buttons of which one is picked: `options` are `{value, name}`. */
    pick({ title, about, options, get, set, when, stack = false }) {
      const said = words(title, about);
      const buttons = options.map((option) =>
        h('button', { class: 'chip', type: 'button', onclick: () => (set(option.value), touch()) }, option.name),
      );
      const el = h('div', { class: `field ${stack ? 'stack' : 'wrap'}` }, said.el, h('div', { class: 'chips', role: 'group', 'aria-label': title }, buttons));
      const sync = () => {
        said.sync();
        buttons.forEach((button, i) => button.setAttribute('aria-pressed', String(options[i].value === get())));
        off(el, when, () => buttons);
      };
      return add({ el, sync });
    },

    /** Buttons of which any number are picked: the value is the list of the picked ones. */
    picks({ title, about, options, get, set, when }) {
      const said = words(title, about);
      const flip = (value) => {
        const now = get() || [];
        set(now.includes(value) ? now.filter((one) => one !== value) : [...now, value]);
        touch();
      };
      const buttons = options.map((option) => h('button', { class: 'chip', type: 'button', onclick: () => flip(option.value) }, option.name));
      const el = h('div', { class: 'field stack' }, said.el, h('div', { class: 'chips', role: 'group', 'aria-label': title }, buttons));
      const sync = () => {
        said.sync();
        buttons.forEach((button, i) => button.setAttribute('aria-pressed', String((get() || []).includes(options[i].value))));
        off(el, when, () => buttons);
      };
      return add({ el, sync });
    },

    /** A list that is typed into, put in order and added to. Its rows are words (`plain`) or `{id, name}`,
     * and a row keeps its `id` however it is renamed or moved. `star` marks one row: `{get, set, label}`. */
    names({ title, about, get, set, when, add: addWords, word, max = 50, most = 40, plain = false, star }) {
      const said = words(title, about);
      const list = h('ul', { class: 'list' });
      const more = h('button', { class: 'btn outlined small', type: 'button' }, addWords);
      const el = h('div', { class: 'field stack' }, said.el, list, more);
      const rows = () => get() || [];
      const nameOf = (row) => (plain ? row : row.name);
      const change = (next, focus) => {
        set(next);
        touch();
        draw(focus);
      };
      const step = (at, name, label, disabled, onclick) => {
        const button = h('button', { class: 'tool', type: 'button', title: label, 'aria-label': label, data: { at }, onclick }, icon(name, 20));
        button.disabled = disabled;
        return button;
      };
      function draw(focus) {
        const now = rows();
        fill(
          list,
          now.map((row, i) => {
            const box = h('input', { class: 'box', type: 'text', maxLength: most, autocomplete: 'off', placeholder: word, 'aria-label': `${word} ${i + 1}`, data: { at: 'box' }, value: nameOf(row) });
            box.addEventListener('input', () => {
              const next = rows().slice();
              next[i] = plain ? box.value : { ...next[i], name: box.value };
              set(next);
              touch();
            });
            const swap = (to, at) => () => {
              const next = rows().slice();
              [next[i], next[to]] = [next[to], next[i]];
              change(next, { row: to, at });
            };
            const mark = () => {
              star.set(row.id);
              touch();
              draw({ row: i, at: 'star' });
            };
            const starred = star && star.get() === row.id;
            const starring = star ? step('star', 'star', `${star.label}: ${nameOf(row) || word}`, row.id === undefined || row.id === null, mark) : null;
            if (starring) starring.setAttribute('aria-pressed', String(Boolean(starred)));
            return h(
              'li',
              {},
              box,
              starring,
              step('up', 'upward', 'Move up', i === 0, swap(i - 1, 'up')),
              step('down', 'downward', 'Move down', i === now.length - 1, swap(i + 1, 'down')),
              step('remove', 'remove', `Remove this ${word.toLowerCase()}`, false, () => change(rows().filter((_, at) => at !== i), { row: i, at: 'box' })),
            );
          }),
        );
        more.hidden = now.length >= max;
        if (!focus) return;
        const li = list.children[Math.min(focus.row, list.children.length - 1)];
        const target = li && li.querySelector(`[data-at="${focus.at}"]`);
        if (target && !target.disabled) target.focus();
        else if (li) li.querySelector('.box').focus();
        else more.focus();
      }
      more.addEventListener('click', () => change([...rows(), plain ? '' : { name: '' }], { row: rows().length, at: 'box' }));
      draw();
      return add({ el, sync: () => (said.sync(), el.classList.toggle('off', when ? !when() : false), pale(el, when ? !when() : false)) });
    },
  };
}

/** Turns every control inside `el` off or back on, leaving off the ones that were off for their own reason
 * (the first row's "Move up"). */
function pale(el, disabled) {
  for (const control of el.querySelectorAll('input, button')) {
    if (disabled) {
      if (!control.disabled) control.dataset.paled = '1';
      control.disabled = true;
    } else if (control.dataset.paled) {
      delete control.dataset.paled;
      control.disabled = false;
    }
  }
}
