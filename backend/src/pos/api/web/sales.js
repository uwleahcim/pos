// Sales: one day in full (docs/web-dashboard.md, "Sales").
//
// The figures of The day (docs/day-report.md), from the same call, drawn: the day hour by hour, what sold
// by category, where the orders came from, what each person rang, how it was paid, and what came off. One
// row of buttons above picks the day, and everything under it is that day's.

import { card, lines, redraw, tile, withTable } from './cards.js';
import { columns, ranked, segmented, table } from './charts.js';
import { fill, h, icon, say } from './dom.js';
import { Refused, get } from './hub.js';
import { count, dayName, dollars, hourName, hubClock, isoDay, kindName, methodName, number, whole } from './words.js';

// A kind of order keeps its color wherever it shows, whatever else sold that day.
const SLOTS = { dine_in: 's1', takeout: 's2', delivery: 's3', tab: 's4' };

function shifted(day, by) {
  const [y, m, d] = day.split('-').map(Number);
  return isoDay(new Date(y, m - 1, d + by));
}

export function open(main, frame) {
  const today = () => isoDay(new Date(hubClock.now()));
  let day = today();
  let report = null;

  const says = h('span', { class: 'small', role: 'status' });
  const picker = h('input', { class: 'box', type: 'date', 'aria-label': 'The day to show' });
  picker.style.width = 'auto';
  const chip = (label, pick) => h('button', { class: 'chip', type: 'button', onclick: () => show(pick()) }, label);
  const todayChip = chip('Today', today);
  const yesterdayChip = chip('Yesterday', () => shifted(today(), -1));
  const weekChip = chip('A week ago', () => shifted(today(), -7));
  const earlier = h('button', { class: 'tool', type: 'button', 'aria-label': 'The day before', title: 'The day before', onclick: () => show(shifted(day, -1)) }, icon('left', 20));
  const later = h('button', { class: 'tool', type: 'button', 'aria-label': 'The day after', title: 'The day after', onclick: () => show(shifted(day, 1)) }, icon('right', 20));
  picker.addEventListener('change', () => picker.value && show(picker.value));
  const filters = h('div', { class: 'filters' }, h('div', { class: 'chips' }, todayChip, yesterdayChip, weekChip), h('div', { class: 'day-step' }, earlier, picker, later), says);

  const tiles = h('div', { class: 'tiles three six' });
  const tilesCard = h('section', { class: 'card w12', 'aria-label': 'The day in six figures' }, tiles);
  const chart = columns(['Dishes rung in'], 'Dishes rung in each hour of the day');
  let hourRows = [];
  const hours = withTable('Hour by hour', 'w8 h-m', (body, asTable) => {
    body.classList.toggle('fit', !asTable);
    if (asTable) fill(body, table(['Hour', { name: 'Dishes', num: true }, { name: 'Rung in', num: true }], hourRows.map((row) => [row.label, whole(row.count), row.said[0]])));
    else {
      fill(body, chart.el);
      chart.update(hourRows);
    }
  });
  const kinds = card('Where the orders came from', 'w4 h-m p-s');
  const categories = card('By category', 'w6 h-l');
  const staff = card('What each person rang in', 'w6 h-l p-s');
  const money = card('How it was paid', 'w6 h-m p-s');
  const off = card('Comps, discounts and what came off', 'w6 h-m');
  const grid = h('div', { class: 'grid' }, tilesCard, hours.el, kinds.el, categories.el, staff.el, money.el, off.el);
  fill(main, filters, grid);
  fill(tiles, ['Net sales', 'Checks', 'Guests', 'Tax', 'Gratuity', 'Taken in'].map((name) => tile(name, '—')));
  hours.again();

  function marks() {
    const now = today();
    picker.max = now;
    picker.value = day;
    later.disabled = day >= now;
    todayChip.setAttribute('aria-pressed', String(day === now));
    yesterdayChip.setAttribute('aria-pressed', String(day === shifted(now, -1)));
    weekChip.setAttribute('aria-pressed', String(day === shifted(now, -7)));
  }

  function draw() {
    const sales = report.sales;
    const perCheck = report.checks > 0 ? `${dollars(number(sales.net) / report.checks)} for each check` : '';
    redraw(tiles, [report.day, sales, report.checks, report.guests, report.money], () => [
      tile('Net sales', dollars(sales.net), Number(sales.discounts) > 0 ? `after ${dollars(sales.discounts)} off` : 'nothing taken off'),
      tile('Checks', whole(report.checks), perCheck),
      tile('Guests', whole(report.guests), 'at the tables'),
      tile('Tax', dollars(sales.tax), report.tax_exempt.count > 0 ? `${count(report.tax_exempt.count, 'check')} tax exempt` : ''),
      tile('Gratuity', dollars(sales.gratuity), number(sales.charges) > 0 ? `and ${dollars(sales.charges)} of charges` : 'added to the checks'),
      tile('Taken in', dollars(report.money.taken_total), number(report.money.due) > 0 ? `${dollars(report.money.due)} still to collect` : 'nothing still to collect'),
    ]);

    const byHour = new Map(report.hours.filter((row) => row.hour !== null).map((row) => [row.hour, row]));
    const all = [...byHour.keys()];
    const rows = [];
    for (let hour = Math.min(...all); all.length > 0 && hour <= Math.max(...all); hour += 1) {
      const row = byHour.get(hour) || { count: 0, amount: '0.00' };
      rows.push({ label: hourName(hour), a: number(row.amount), count: row.count, said: [dollars(row.amount)] });
    }
    if (JSON.stringify(rows) !== JSON.stringify(hourRows)) {
      hourRows = rows;
      hours.again();
    }

    redraw(kinds.body, report.kinds, () =>
      report.kinds.length === 0
        ? h('p', { class: 'empty' }, 'Nothing was sold that day.')
        : segmented(
            report.kinds.map((kind) => ({ name: kindName(kind.kind), value: number(kind.amount), says: dollars(kind.amount), slot: SLOTS[kind.kind] || 's4', more: `${count(kind.count, 'check')}${kind.guests ? `, ${count(kind.guests, 'guest')}` : ''}` })),
            'Sales by kind of order',
          ),
    );
    redraw(categories.body, report.categories, () =>
      report.categories.length === 0 ? h('p', { class: 'empty' }, 'Nothing was sold that day.') : ranked(report.categories.map((row) => ({ name: row.name, value: number(row.amount), says: dollars(row.amount), more: `${whole(row.count)} sold` }))),
    );
    redraw(staff.body, report.staff, () =>
      report.staff.length === 0 ? h('p', { class: 'empty' }, 'Nobody rang anything in that day.') : ranked(report.staff.map((row) => ({ name: row.name, value: number(row.amount), says: dollars(row.amount), more: `${whole(row.count)} dishes` }))),
    );
    const paid = report.money;
    redraw(money.body, paid, () => [
      paid.taken.length === 0 ? h('p', { class: 'empty' }, 'No money was taken that day.') : ranked(paid.taken.map((row) => ({ name: methodName(row.method), value: number(row.amount), says: dollars(row.amount), more: count(row.count, 'time', 'times') }))),
      lines(
        [
          { name: 'Taken in, all told', says: h('strong', {}, dollars(paid.taken_total)) },
          { name: 'Still to collect on that day’s checks', says: dollars(paid.due), level: number(paid.due) > 0 ? 'warn' : '' },
          number(paid.for_other_days) > 0 ? { name: 'Of it, for checks of other days', says: dollars(paid.for_other_days) } : null,
          number(paid.over) > 0 ? { name: 'Paid over the total', says: dollars(paid.over) } : null,
        ].filter(Boolean),
      ),
    ]);
    redraw(off.body, [report.discounts, report.voids, report.taken_off, report.voided_checks, report.typed], () =>
      lines(
        [
          ...report.discounts.map((row) => ({ name: row.name, small: count(row.count, 'time', 'times'), says: h('strong', {}, dollars(row.amount)) })),
          { name: 'Voids', small: count(report.voids.count, 'dish', 'dishes'), says: h('strong', {}, dollars(report.voids.amount)) },
          { name: 'Taken off before sending', small: count(report.taken_off.count, 'dish', 'dishes'), says: h('strong', {}, dollars(report.taken_off.amount)) },
          { name: 'Checks voided whole', small: count(report.voided_checks.count, 'check'), says: h('strong', {}, dollars(report.voided_checks.amount)) },
          report.typed && report.typed.count > 0 ? { name: 'Prices typed by hand', small: count(report.typed.count, 'dish', 'dishes'), says: h('strong', {}, dollars(report.typed.amount)) } : null,
        ].filter(Boolean),
      ),
    );
  }

  async function read() {
    marks();
    grid.classList.add('stale');
    try {
      report = await get(day === today() ? '/reports/day' : `/reports/day?day=${day}`);
      say(says, `${dayName(report.day)}${report.today ? ', so far' : ''}`);
      draw();
      frame.read();
    } catch (err) {
      if (err instanceof Refused && err.status !== 401) say(says, err.status === 403 ? 'This PIN may not see the reports.' : err.message || 'The hub would not show that day.');
      throw err;
    } finally {
      grid.classList.remove('stale');
    }
  }

  function show(next) {
    day = next > today() ? today() : next;
    read().catch(() => {});
  }

  return { refresh: read, move: async () => true, leave: async () => true, close() {} };
}
