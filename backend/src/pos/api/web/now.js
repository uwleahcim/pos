// Now: the night as it stands (docs/web-dashboard.md, "Now").
//
// The same figures as the app's Today (docs/today.md), from the same call, with room for more beside
// them: what needs somebody, the night hour by hour beside the same weekday a week ago, every open check,
// the kitchen's quote, what is sold out, what came off, who is on the clock and the online orders. It
// reads no more often than Today does, and three things on it act at once, as they do in the app: the
// rush, a dish brought back, and a look at the part that says more.

import { card, lines, minute, redraw, tile, withTable } from './cards.js';
import { columns, legend, table } from './charts.js';
import { fill, h, icon, say } from './dom.js';
import { Refused, Unreachable, post, put, readAll } from './hub.js';
import { age, ago, channelName, clockTime, count, dayName, dollars, hourName, hubClock, kindName, number, percent, printerTrouble, weekday, whole } from './words.js';

const RUSH = [0, 10, 15, 20, 30, 45]; // the app's own choices (lib/screens/rush.dart)
const STALE_MS = 30 * 60000;
const GONE_MS = 12 * 3600000;
const LATE_PAPER_MS = 60000;

/** What needs somebody, the worst first: `{level, icon, title, more, act}`. Nothing here is the page's own
 * opinion of the restaurant: each line is something the hub said is wrong or waiting. */
export function needsOf(read, nowMs) {
  const found = [];
  const add = (level, name, title, more, act) => found.push({ level, icon: name, title, more, act });
  const today = read.today;
  // (a ticket sent a moment ago is on its way; one that has waited a minute is stuck)
  const waiting = (read.prints?.prints || []).filter((paper) => paper.status === 'waiting' && nowMs - paper.at_ms > LATE_PAPER_MS);
  // The hub hands over the newest papers to look at, as many as were asked for, and says when its log holds
  // more (`next`). The papers counted here are then not all of them, and the oldest of them is not the
  // oldest: the line says "50 or more papers", never a part of them as the count.
  const cut = Boolean(read.prints?.next);
  const byPrinter = new Map();
  for (const paper of waiting) byPrinter.set(paper.name || paper.printer, [...(byPrinter.get(paper.name || paper.printer) || []), paper]);
  for (const [name, papers] of byPrinter) {
    const oldest = papers.reduce((a, b) => (a.at_ms < b.at_ms ? a : b));
    const failed = papers.find((paper) => paper.error);
    const trouble = failed ? printerTrouble(failed.error) : '';
    const why = trouble ? ` ${trouble.charAt(0).toUpperCase()}${trouble.slice(1)}.` : '';
    const some = cut ? `${whole(papers.length)} or more papers have` : count(papers.length, 'paper has', 'papers have');
    add('bad', 'printer', `${some} not come out at ${name}`, `${cut ? 'One of them was sent' : 'The oldest was sent'} ${ago(oldest.at_ms, nowMs)}: ${oldest.title}.${why}`, { label: 'Printers', go: '#system' });
  }
  for (const trouble of read.online?.trouble || []) {
    const title = trouble.code === 'pushes_refused' ? 'Online orders were turned away at the door' : 'The online orders are not coming in';
    add(trouble.urgent ? 'bad' : 'warn', 'alert', title, `${trouble.reason || ''} Since ${clockTime(trouble.since_ms)}.`.trim(), { label: 'System', go: '#system' });
  }
  if (read.online?.waiting > 0) add('warn', 'alert', `${count(read.online.waiting, 'online order waits', 'online orders wait')} to be put on the POS`, 'Open Online orders in the app to look at them.');
  if (read.health && read.health.role === 'replica') add('warn', 'info', 'This is the standby hub', 'It reads along with the main hub and takes no changes.');
  if (today && today.day.unsent > 0) {
    const held = [...today.day.earlier, ...today.day.open].filter((check) => check.unsent > 0).length;
    add('warn', 'flame', `${count(today.day.unsent, 'dish was', 'dishes were')} never sent to the kitchen`, `On ${count(held, 'open check')}. They are marked in the list of open checks.`);
  }
  if (today && today.day.earlier.length > 0) {
    const first = today.day.earlier[0];
    add('warn', 'clock', `${count(today.day.earlier.length, 'check is', 'checks are')} still open from an earlier day`, `The oldest is from ${dayName(first.day)}. They head the list of open checks.`);
  }
  // What nobody touched for days is on no list, here or in the app (docs/left-open.md): the hub counts it.
  if (today && today.day.left_open > 0) {
    add('info', 'clock', `${count(today.day.left_open, 'older check is', 'older checks are')} still open`, 'Nobody has touched them for days. A manager closes them all in one go in the app: Older checks, in its menu.');
  }
  if (read.phones && read.phones.configured && !read.phones.connected) add('warn', 'link', 'The desk phones are not connected', 'The hub is set up for the phone system and has no line to it now.', { label: 'System', go: '#system' });
  for (const screen of read.screens?.screens || []) {
    const quiet = nowMs - (screen.seen_ms || 0);
    if (!screen.revoked_ms && screen.seen_ms && quiet > STALE_MS && quiet < GONE_MS) add('info', 'screen', `${screen.name} has been quiet for ${age(screen.seen_ms, nowMs)}`, 'A screen that is switched off or asleep says nothing. One that should be working has lost the hub.');
  }
  const out = (read.board?.items || []).filter((item) => item.status === 'sold_out');
  if (out.length > 0) add('info', 'info', `Sold out: ${out.map((item) => item.name).join(', ')}`, 'Bring a dish back from the Sold out card when the kitchen has it again.');
  const order = { bad: 0, warn: 1, info: 2 };
  return found.sort((a, b) => order[a.level] - order[b.level]);
}

function checkName(check) {
  if (check.table) return `Table ${check.table}`;
  const name = [check.order_no ? `#${check.order_no}` : '', check.customer_name || ''].join(' ').trim();
  return name || 'A check';
}

export function open(main, frame) {
  const heroValue = h('div', { class: 'hero-value' }, '—');
  const pace = h('div', { class: 'pace' });
  const meterFill = h('div', { class: 'meter-fill' });
  const meterMark = h('div', { class: 'meter-mark' }, h('span', {}));
  const meter = h('div', { class: 'meter', role: 'img' }, meterFill, meterMark);
  const heroMore = h('p', { class: 'hero-more' });
  const hero = card('Net sales so far', 'w5 h-s');
  fill(hero.body, heroValue, pace, meter, heroMore);
  const tiles = h('div', { class: 'tiles' });
  const tilesCard = h('section', { class: 'card w4 h-s', 'aria-label': 'Tonight in four figures' }, tiles);
  const needs = card('Needs somebody', 'w3 t6 h-m rows-2');
  const chart = columns(['Today', 'A week ago'], 'Dishes rung in each hour, today beside a week ago');
  let hourRows = [];
  let hourNames = ['Today', 'A week ago'];
  const hours = withTable('Today hour by hour', 'w9 h-m', (body, asTable) => {
    body.classList.toggle('fit', !asTable);
    if (asTable) {
      fill(body, table(['Hour', { name: hourNames[0], num: true }, { name: hourNames[1], num: true }], hourRows.map((row) => [row.label, row.said[0], row.said[1]])));
    } else {
      fill(body, legend(hourNames), chart.el);
      chart.update(hourRows, hourNames);
    }
  });
  const checks = card('Open checks', 'w6 h-l');
  const rush = card('Kitchen is busy', 'w3 h-l', { foot: true });
  const board = card('Sold out', 'w3 h-l p-s');
  const off = card('Came off the checks', 'w4 h-s');
  const onClock = card('On the clock', 'w4 h-s');
  const online = card('Online orders', 'w4 t6 h-s');
  fill(main, h('div', { class: 'grid' }, hero.el, tilesCard, needs.el, hours.el, checks.el, rush.el, board.el, off.el, onClock.el, online.el));
  fill(tiles, tile('Checks', '—'), tile('Guests', '—'), tile('For each check', '—'), tile('Open checks', '—'));
  hours.again();

  let latest = null;
  let acting = false;
  let rushRefused = '';

  function drawHero(today) {
    const then = weekday(today.before.first);
    say(heroValue, dollars(today.day.sales.net));
    const nowRung = number(today.pace.now);
    const before = number(today.pace.before);
    let level = '';
    let arrow = 'level';
    let words = `Level with last ${then} at this time`;
    if (before === 0) words = nowRung === 0 ? 'Nothing rung in yet today' : `Nothing had been rung in by this time last ${then}`;
    else if (nowRung > before) [level, arrow, words] = ['good', 'up', `${percent((nowRung - before) / before)} ahead of last ${then} at this time`];
    else if (nowRung < before) [level, arrow, words] = ['bad', 'down', `${percent((before - nowRung) / before)} behind last ${then} at this time`];
    redraw(pace, [level, words], () => {
      pace.className = `pace ${level}`;
      return [icon(arrow, 20), h('span', {}, words)];
    });
    const wholeDay = number(today.before.sales.gross);
    const scale = Math.max(wholeDay, nowRung, 1);
    meterFill.style.width = `${Math.min(100, (nowRung / scale) * 100)}%`;
    const at = Math.min(100, (before / scale) * 100);
    meterMark.hidden = before === 0;
    meterMark.style.left = `${at}%`;
    meterMark.className = `meter-mark ${at < 22 ? 'left' : at > 78 ? 'right' : ''}`;
    say(meterMark.firstChild, `Last ${then} by now`);
    meter.setAttribute('aria-label', `Rung in so far ${dollars(today.pace.now)}; by this time last ${then} ${dollars(today.pace.before)}; the whole of last ${then} ${dollars(today.before.sales.gross)}`);
    // (the app's own line under the pace, docs/today.md: net sales is after comps, the pace before, so the
    // two figures the percentage holds side by side are named)
    say(heroMore, `Dishes rung in by ${clockTime(today.now_ms)}, before comps and tax: ${dollars(today.pace.now)} today, ${dollars(today.pace.before)} then. The bar runs to the whole of last ${then} (${dollars(today.before.sales.gross)}).`);
  }

  function drawTiles(today) {
    const then = weekday(today.before.first);
    redraw(tiles, [today.day.checks, today.day.guests, today.per_check, today.open, today.day.left_open, today.before.checks, today.before.guests, today.before.per_check], () => [
      tile('Checks', whole(today.day.checks), `${whole(today.before.checks)} all of last ${then}`),
      tile('Guests', whole(today.day.guests), `${whole(today.before.guests)} last ${then}`),
      tile('For each check', dollars(today.per_check), today.before.per_check ? `${dollars(today.before.per_check)} last ${then}` : ''),
      tile('Open checks', whole(today.open.count), today.open.count > 0 ? `${dollars(today.open.due)} not paid yet` : today.day.left_open > 0 ? 'None from the last three days' : 'No check is open'),
    ]);
  }

  function drawHours(today) {
    const then = weekday(today.before.first);
    const byHour = new Map(today.hours.map((row) => [row.hour, row]));
    const all = [...byHour.keys()];
    const rows = [];
    for (let hour = Math.min(...all); all.length > 0 && hour <= Math.max(...all); hour += 1) {
      const row = byHour.get(hour) || { now: '0.00', before: '0.00' };
      rows.push({ label: hourName(hour), a: number(row.now), b: number(row.before), said: [dollars(row.now), dollars(row.before)] });
    }
    const names = ['Today', `Last ${then}`];
    if (JSON.stringify([rows, names]) === JSON.stringify([hourRows, hourNames])) return;
    [hourRows, hourNames] = [rows, names];
    hours.again();
  }

  function drawNeeds(found) {
    redraw(needs.body, found.map((need) => [need.level, need.title, need.more]), () => {
      if (found.length === 0) {
        return h('ul', { class: 'needs' }, h('li', {}, h('span', { class: 'sev good' }, icon('calm', 18)), h('div', { class: 'need-words' }, h('div', { class: 'need-title' }, 'All is well'), h('div', { class: 'need-more' }, 'Nothing the hub knows of needs somebody right now.'))));
      }
      return h(
        'ul',
        { class: 'needs' },
        found.map((need) =>
          h(
            'li',
            {},
            h('span', { class: `sev ${need.level}` }, icon(need.icon, 18)),
            h('div', { class: 'need-words' }, h('div', { class: 'need-title' }, need.title), h('div', { class: 'need-more' }, need.more), need.act ? h('a', { class: 'btn tonal small', href: need.act.go }, need.act.label) : null),
          ),
        ),
      );
    });
    const loud = found.filter((need) => need.level !== 'info');
    const worst = loud.find((need) => need.level === 'bad');
    frame.needs(loud.length);
    if (worst) frame.trouble({ words: loud.length > 1 ? `${worst.title}, and ${loud.length - 1} more` : worst.title, level: 'bad' });
    else if (loud.length > 0) frame.trouble({ words: loud.length === 1 ? loud[0].title : `${loud.length} things need somebody`, level: 'warn' });
    else frame.trouble(null);
  }

  function drawChecks(today, nowMs) {
    const rows = [...today.day.earlier, ...today.day.open];
    redraw(checks.body, [rows, today.day.left_open, minute(nowMs)], () => {
      if (rows.length === 0) return h('p', { class: 'empty' }, today.day.left_open > 0 ? 'No checks are open from the last three days.' : 'No check is open.');
      return table(
        [{ name: 'Check', wraps: true }, { name: 'Server', wide: true }, { name: 'Open for', num: true }, { name: 'Total', num: true, wide: true }, { name: 'Not paid', num: true }, ''],
        rows.map((check) => [
          h('span', {}, checkName(check), check.day ? h('small', {}, ` from ${dayName(check.day)}`) : check.table ? null : h('small', {}, ` ${kindName(check.order_type)}`)),
          check.server || '—',
          age(check.opened_ms, nowMs),
          dollars(check.total),
          dollars(check.due),
          check.unsent > 0 ? h('span', { class: 'tag warn' }, `${check.unsent} not sent`) : check.day ? h('span', { class: 'tag warn' }, 'earlier day') : '',
        ]),
      );
    });
  }

  // The rush acts at once, as in the app (lib/screens/rush.dart): it is the night's, not a setting to keep.
  async function setRush(minutes) {
    if (acting) return;
    acting = true;
    rushRefused = '';
    drawRush(latest.quotes);
    try {
      const quotes = await put('/settings/rush', { minutes });
      latest = { ...latest, quotes };
    } catch (err) {
      rushRefused = err instanceof Unreachable ? 'The hub is not answering: the rush is as it was.' : err instanceof Refused && err.status === 403 ? 'This PIN may not add minutes to the quotes.' : err.message || 'The hub would not take that.';
    }
    acting = false;
    drawRush(latest.quotes);
  }

  function drawRush(quotes) {
    if (!quotes) {
      redraw(rush.body, 'none', () => h('p', { class: 'empty' }, 'The hub has not answered about the quote times.'));
      return;
    }
    const added = quotes.rush ? quotes.rush.minutes : 0;
    const channels = ['counter', 'phone', 'online', 'delivery'].filter((channel) => quotes.minutes[channel] !== undefined);
    const about = added > 0 ? `Rush on: every new to-go quote is ${added} min longer until closing${quotes.rush.by ? ` (set by ${quotes.rush.by})` : ''}.` : 'No rush: a new to-go order gets the usual quote.';
    redraw(rush.body, [quotes.minutes, quotes.rush, rushRefused], () => [
      h('p', { class: rushRefused ? 'small bad' : 'small' }, rushRefused || about),
      lines(channels.map((channel) => ({ name: channelName(channel), says: h('strong', {}, `${quotes.minutes[channel] + added} min`), small: added > 0 ? `${quotes.minutes[channel]} min as a rule` : '' }))),
    ]);
    redraw(rush.foot, [added, acting], () =>
      h('div', { class: 'chips six', role: 'group', 'aria-label': 'Minutes added to every new quote' }, RUSH.map((minutes) => h('button', { class: 'chip', type: 'button', 'aria-pressed': String(minutes === added), disabled: acting, onclick: () => setRush(minutes) }, minutes === 0 ? 'Off' : `+${minutes}`))),
    );
  }

  async function bringBack(item) {
    if (acting) return;
    acting = true;
    try {
      const answer = await post('/menu/86', { target_id: item.target_id, status: 'available' });
      latest = { ...latest, board: answer };
    } catch (err) {
      frame.note(`Could not bring ${item.name} back: ${err.message}`, 'bad');
    }
    acting = false;
    drawBoard(latest.board);
  }

  function drawBoard(boardNow) {
    const items = boardNow?.items || [];
    redraw(board.body, [items, boardNow === null], () => {
      if (boardNow === null) return h('p', { class: 'empty' }, 'The hub has not answered about the board.');
      return lines(
        items.map((item) => {
          const out = item.status === 'sold_out';
          return {
            name: item.name,
            small: [out ? 'Sold out' : `${item.left} of ${item.total} left`, item.by].filter(Boolean).join(' · '),
            dot: out ? 'bad' : 'warn',
            act: h('button', { class: 'btn text small', type: 'button', onclick: () => bringBack(item) }, out ? 'Bring back' : 'No number'),
          };
        }),
        'Nothing is sold out, and no dish has a number left.',
      );
    });
  }

  function drawOff(today) {
    const day = today.day;
    const discounts = day.discounts.reduce((sum, row) => sum + row.count, 0);
    const rows = [
      { name: 'Voids', says: h('strong', {}, dollars(day.voids.amount)), small: count(day.voids.count, 'dish', 'dishes'), n: day.voids.count },
      { name: 'Comps and discounts', says: h('strong', {}, dollars(day.sales.discounts)), small: count(discounts, 'time', 'times'), n: discounts },
      { name: 'Taken off before sending', says: h('strong', {}, dollars(day.taken_off.amount)), small: count(day.taken_off.count, 'dish', 'dishes'), n: day.taken_off.count },
      { name: 'Checks voided whole', says: h('strong', {}, dollars(day.voided_checks.amount)), small: count(day.voided_checks.count, 'check'), n: day.voided_checks.count },
    ];
    redraw(off.body, [day.voids, day.sales.discounts, discounts, day.taken_off, day.voided_checks], () => (rows.every((row) => row.n === 0) ? h('p', { class: 'empty' }, 'Nothing came off today.') : lines(rows)));
  }

  function drawClock(today) {
    const clock = today.day.clock;
    redraw(onClock.body, [clock, minute(today.now_ms)], () => {
      if (!clock) return h('p', { class: 'empty' }, 'The time clock is off. It is turned on under Settings, Time clock.');
      const hoursWorked = (clock.worked_ms / 3600000).toFixed(1);
      return [
        lines([
          { name: 'Hours worked today', says: h('strong', {}, `${hoursWorked} h`), small: count(clock.people, 'person', 'people') },
          { name: 'Net sales per hour worked', says: h('strong', {}, dollars(clock.net_per_hour)) },
        ]),
        lines(
          clock.on_now.map((person) => ({ name: person.name, small: person.role, dot: person.state === 'in' ? 'good' : 'warn', says: person.state === 'in' ? `since ${clockTime(person.in_ms)}` : 'on a break' })),
          'Nobody is on the clock.',
        ),
      ];
    });
  }

  function drawOnline(status, nowMs) {
    redraw(online.body, [status, minute(nowMs)], () => {
      if (!status) return h('p', { class: 'empty' }, 'The hub has not answered about the online orders.');
      if (!status.configured) return h('p', { class: 'empty' }, 'Online orders are not set up on this hub. Their key is typed under Keys and connections in the app.');
      const today = status.today;
      return lines([
        { name: 'Came in today', says: h('strong', {}, whole(today.came)), small: `${whole(today.by_push)} pushed, ${whole(today.by_poll)} fetched` },
        { name: 'Put on the POS', says: h('strong', {}, whole(today.placed)) },
        { name: 'Waiting to be put on', says: whole(status.waiting), level: status.waiting > 0 ? 'warn' : '' },
        { name: 'Could not be placed', says: whole(today.failed), level: today.failed > 0 ? 'bad' : '' },
        { name: 'The service last answered', says: status.answered_ms ? ago(status.answered_ms, nowMs) : 'not yet', level: status.last_failure ? 'bad' : '' },
      ]);
    });
  }

  async function refresh() {
    const read = await readAll({
      today: '/reports/today?recent=true',
      quotes: '/settings/quotes',
      board: '/menu/86',
      prints: '/print/log?only=trouble&limit=50',
      screens: '/screens',
      online: '/online/status',
      phones: '/phones/status',
      health: '/health',
    });
    latest = read;
    const nowMs = hubClock.now();
    main.classList.remove('stale');
    if (read.today) {
      drawHero(read.today);
      drawTiles(read.today);
      drawHours(read.today);
      drawChecks(read.today, nowMs);
      drawOff(read.today);
      drawClock(read.today);
    } else {
      redraw(checks.body, 'none', () => h('p', { class: 'empty' }, 'This PIN may not see the reports, so the sales are not shown.'));
    }
    drawRush(read.quotes);
    drawBoard(read.board);
    drawOnline(read.online, nowMs);
    drawNeeds(needsOf(read, nowMs));
    frame.read();
  }

  return {
    refresh,
    move: async () => true,
    leave: async () => true,
    close() {},
  };
}
