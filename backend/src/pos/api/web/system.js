// System: whether everything the restaurant runs on is working (docs/web-dashboard.md, "System").
//
// The hub, each printer and the papers that did not come out, the screens and when each was last heard
// from, what the hub reaches outside the building, and which keys it holds. Of a key it says only whether
// it is set: no part of one is ever on this page. Two things here act: a test page at a printer, and a
// paper printed again.

import { card, lines, minute, redraw } from './cards.js';
import { table } from './charts.js';
import { fill, h } from './dom.js';
import { Unreachable, post, readAll } from './hub.js';
import { ago, clockTime, count, hubClock, printerTrouble, roleName, whole } from './words.js';

// The app's own names for the keys (apps/pos_app/lib/hub_keys.dart).
const KEYS = {
  maps: 'Map service (Geocodio)',
  maps_google: 'Google Maps',
  maps_mapbox: 'Mapbox',
  maps_azure: 'Azure Maps',
  online: 'GloriaFood (online orders)',
  online_push: 'GloriaFood push key',
  online_tunnel: 'Cloudflare Tunnel (the way in)',
  push_apple: 'Apple push key',
  texts: 'Texts to customers (Twilio)',
  shipday: 'Shipday (deliveries)',
};
const TUNNEL = { off: 'Off', starting: 'Starting', connected: 'Connected', failing: 'Failing' };
// The most jobs the hub lists at once (`GET /print/jobs`, pos/api/printing.py): a list as long as this may
// have been cut, and what is counted from it is then said as "or more".
const LISTED = 200;

function onOff(on) {
  return on ? 'On' : 'Off';
}

/** How each printer stands, from the queue and the log: `{state, level, last}` by printer id. `jobs` are
 * the jobs that wait; `cut` says that the hub may have more of them than it listed. */
export function printerStates(printers, jobs, log, cut = false) {
  const out = {};
  for (const printer of printers) {
    const mine = jobs.filter((job) => job.printer === printer.address && (job.status === 'queued' || job.status === 'leased'));
    const stuck = mine.find((job) => job.last_error || job.attempts > 0);
    const last = log.filter((paper) => paper.printer === printer.id && paper.printed_ms).reduce((latest, paper) => Math.max(latest, paper.printed_ms), 0);
    const waits = cut ? `${whole(mine.length)} or more papers wait` : count(mine.length, 'paper waits', 'papers wait');
    if (stuck) out[printer.id] = { level: 'bad', state: 'Not answering', more: waits, why: printerTrouble(stuck.last_error), last };
    else if (mine.length > 0) out[printer.id] = { level: 'warn', state: waits, more: '', why: '', last };
    else out[printer.id] = { level: 'good', state: 'Ready', more: '', why: '', last };
  }
  return out;
}

export function open(main, frame) {
  const hub = card('The hub', 'w4 h-m');
  const printers = card('Printers', 'w8 h-m');
  const papers = card('Papers that did not come out', 'w6 h-m');
  const screens = card('Screens', 'w6 h-m');
  const links = card('What the hub reaches', 'w6 h-l');
  const keys = card('Keys', 'w6 h-l');
  fill(main, h('div', { class: 'grid' }, hub.el, printers.el, papers.el, screens.el, links.el, keys.el));
  let acting = false;

  async function act(words, run) {
    if (acting) return;
    acting = true;
    try {
      await run();
      frame.note(words);
    } catch (err) {
      frame.note(err instanceof Unreachable ? 'The hub is not answering' : err.message || 'The hub would not do that', 'bad');
    }
    acting = false;
    refresh().catch(() => {});
  }

  function drawHub(read) {
    const { health, me, screens: listed } = read;
    redraw(hub.body, [health, me, listed && [listed.enrolled_only, listed.encrypted_only]], () => {
      if (!health) return h('p', { class: 'empty' }, 'The hub has not answered.');
      const tls = me && me.tls;
      return lines([
        { name: 'The hub', dot: 'good', says: 'Answering', level: 'good' },
        { name: 'Which hub this is', says: roleName(health.role), level: health.role === 'replica' ? 'warn' : '' },
        { name: 'Screens following it live', says: whole(health.screens) },
        health.schema === undefined ? null : { name: 'Database', says: `at step ${health.schema}` },
        { name: 'Encryption', small: tls ? `https on port ${tls.port}; its certificate is good until ${new Date(tls.expires * 1000).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' })}` : 'This hub serves plain http alone', says: me && me.encrypted ? 'This page: on' : 'This page: off', level: me && me.encrypted ? 'good' : tls ? 'warn' : '' },
        listed ? { name: 'Answers only screens it knows', says: onOff(listed.enrolled_only) } : null,
        listed ? { name: 'Answers only over https', says: onOff(listed.encrypted_only) } : null,
      ].filter(Boolean));
    });
  }

  function drawPrinters(read, nowMs) {
    const list = read.printers?.printers || [];
    // (what waits and what is being handed over are asked for by themselves: of the jobs of any kind the hub
    // lists the newest, which on a busy night are papers that printed, and a printer whose papers have
    // waited since before those would read "Ready")
    const waiting = [...(read.queued?.jobs || []), ...(read.leased?.jobs || [])];
    const states = printerStates(list, waiting, read.log?.prints || [], (read.queued?.jobs || []).length >= LISTED);
    // a printer is called what its tickets are headed ("Sushi bar"), where a paper of today says so: one of
    // the newest, or one of those that did not come out (a printer that prints nothing has none among the
    // newest, and is the one that is looked for here)
    const called = Object.fromEntries([...(read.trouble?.prints || []), ...(read.log?.prints || [])].filter((paper) => paper.name).map((paper) => [paper.printer, paper.name]));
    redraw(printers.body, [list, states, called, minute(nowMs), acting, read.printers === null], () => {
      if (read.printers === null) return h('p', { class: 'empty' }, 'The hub has not answered about its printers.');
      if (list.length === 0) return h('p', { class: 'empty' }, 'No printer yet. Printers are added under Location, Printers in the app.');
      return table(
        [{ name: 'Printer', wraps: true }, { name: 'Prints for', wide: true }, { name: 'How it stands', wraps: true }, { name: 'Last paper', num: true, wide: true }, ''],
        list.map((printer) => {
          const state = states[printer.id];
          return [
            h('span', {}, called[printer.id] || printer.name, h('small', {}, ` ${printer.address}`)),
            (printer.stations || []).join(', ') || printer.station || '—',
            h('span', { title: state.why }, h('span', { class: `tag ${state.level}` }, state.state), state.more ? h('small', {}, ` ${state.more}`) : null),
            state.last ? ago(state.last, nowMs) : 'none today',
            h('button', { class: 'btn text small', type: 'button', disabled: acting, onclick: () => act(`A test page is on its way to ${called[printer.id] || printer.name}`, () => post('/print/test', { printer: printer.id })) }, 'Test print'),
          ];
        }),
      );
    });
  }

  function drawPapers(read, nowMs) {
    // (a paper sent this minute is on its way, not in trouble: the Now page counts the same way)
    const list = (read.trouble?.prints || []).filter((paper) => paper.status !== 'waiting' || nowMs - paper.at_ms > 60000);
    redraw(papers.body, [list.map((paper) => [paper.job_id, paper.status, paper.error, paper.printed_ms]), minute(nowMs), acting, read.trouble === null], () => {
      if (read.trouble === null) return h('p', { class: 'empty' }, 'The hub has not answered about its print log.');
      const words = { waiting: 'Waiting', lost: 'Never came out', printed: 'Came out late or elsewhere' };
      return lines(
        list.map((paper) => ({
          name: `${paper.title || 'A paper'} at ${paper.printed_name || paper.name}`,
          small: [`sent ${clockTime(paper.at_ms)}`, printerTrouble(paper.error)].filter(Boolean).join(' · '),
          dot: paper.status === 'printed' ? 'warn' : 'bad',
          says: words[paper.status] || paper.status,
          act: paper.status === 'waiting' ? null : h('button', { class: 'btn text small', type: 'button', disabled: acting, onclick: () => act(`${paper.title || 'The paper'} is printing again`, () => post('/print/log/reprint', { job: paper.job_id })) }, 'Print again'),
        })),
        'Every paper came out where it was meant to.',
      );
    });
  }

  function drawScreens(read, nowMs) {
    const listed = read.screens;
    redraw(screens.body, [listed, minute(nowMs)], () => {
      if (!listed) return h('p', { class: 'empty' }, 'The hub has not answered about its screens.');
      const rows = [
        ...listed.screens.map((screen) => [
          h('span', {}, screen.name, screen.this ? h('small', {}, ' this browser') : null),
          screen.revoked_ms ? h('span', { class: 'tag bad' }, 'Key taken back') : h('span', { class: 'tag good' }, 'Has a key'),
          screen.seen_ms ? ago(screen.seen_ms, nowMs) : 'never',
          screen.enrolled_by || '—',
        ]),
        ...listed.unenrolled.map((device) => [device.device, h('span', { class: 'tag' }, 'No key'), ago(device.seen_ms, nowMs), '—']),
      ];
      if (rows.length === 0) return h('p', { class: 'empty' }, 'No screen has a key yet. A screen is given one under Location, Screens in the app.');
      return table(['Screen', 'Key', { name: 'Last heard', num: true }, { name: 'Added by', wide: true }], rows);
    });
  }

  function drawLinks(read, nowMs) {
    const { online, phones, maps, push, keys: kept } = read;
    redraw(links.body, [online && [online.configured, online.running, online.answered_ms, online.last_failure, online.trouble], phones, maps && [maps.configured, maps.asked_today, maps.daily_most, maps.last_failure], push && [push.configured, push.devices], kept && [kept.way_in, kept.texts, kept.shipday], minute(nowMs)], () => {
      const rows = [];
      if (online) {
        const wrong = online.trouble.length > 0 || online.last_failure;
        rows.push({ name: 'Online orders', dot: !online.configured ? '' : wrong ? 'bad' : 'good', small: online.configured ? `${whole(online.today.came)} came in today` : '', says: !online.configured ? 'Not set up' : wrong ? 'Not coming in' : online.answered_ms ? `Answered ${ago(online.answered_ms, nowMs)}` : 'Waiting for its first answer', level: wrong && online.configured ? 'bad' : '' });
      }
      if (kept) {
        const tunnel = kept.way_in.tunnel;
        rows.push({ name: 'The way in from the internet', dot: tunnel.state === 'connected' ? 'good' : tunnel.state === 'failing' ? 'bad' : '', small: tunnel.reason || 'For online orders pushed to the hub, and texts', says: TUNNEL[tunnel.state] || tunnel.state, level: tunnel.state === 'failing' ? 'bad' : '' });
      }
      if (phones) rows.push({ name: 'Desk phones', dot: !phones.configured ? '' : phones.connected ? 'good' : 'bad', small: phones.configured ? `${count(phones.links, 'phone')} tied to a screen` : '', says: !phones.configured ? 'Not set up' : phones.connected ? 'Connected' : 'Not connected', level: phones.configured && !phones.connected ? 'bad' : '' });
      if (kept) {
        const texts = kept.texts;
        const real = texts.provider !== 'log';
        rows.push({ name: 'Texts to customers', dot: !real ? '' : texts.last_failed ? 'warn' : 'good', small: real ? (texts.sender ? `sent from ${texts.sender}` : '') : 'A text is only written down on the hub, not sent', says: !real ? 'Not set up' : texts.last_failed ? 'The last one failed' : 'Sending', level: real && texts.last_failed ? 'warn' : '' });
        const shipday = kept.shipday;
        rows.push({ name: 'Shipday', dot: !shipday.on ? '' : shipday.trouble ? 'bad' : 'good', small: shipday.on ? `${count(shipday.orders, 'delivery', 'deliveries')}, ${count(shipday.on_shift, 'driver')} on shift` : '', says: !shipday.on ? 'Off' : shipday.trouble ? 'Trouble' : shipday.answered_ms ? `Answered ${ago(shipday.answered_ms, nowMs)}` : 'On', level: shipday.on && shipday.trouble ? 'bad' : '' });
      }
      if (maps) rows.push({ name: 'Maps, for delivery distances', dot: !maps.configured ? '' : maps.last_failure ? 'warn' : 'good', small: maps.last_failure || '', says: maps.configured ? `${whole(maps.asked_today)} of ${whole(maps.daily_most)} lookups today` : 'Not set up', level: maps.configured && maps.last_failure ? 'warn' : '' });
      if (push) rows.push({ name: 'Calls ringing on staff phones', dot: push.configured ? 'good' : '', says: push.configured ? `${count((push.devices.voip || 0) + (push.devices.alert || 0), 'phone')} signed up` : 'Not set up' });
      return lines(rows, 'The hub has not answered about what it reaches.');
    });
  }

  function drawKeys(read) {
    const kept = read.keys;
    redraw(keys.body, kept && kept.keys.map((key) => [key.name, key.set, key.unreadable, key.by, key.at_ms]), () => {
      if (!kept) return h('p', { class: 'empty' }, 'The hub has not answered about its keys.');
      return [
        lines(
          kept.keys.map((key) => ({
            name: KEYS[key.name] || key.name,
            small: key.set && key.by ? `typed by ${key.by}${key.at_ms ? `, ${new Date(key.at_ms).toLocaleDateString('en-US', { month: 'short', day: 'numeric' })}` : ''}` : '',
            dot: key.unreadable ? 'bad' : key.set ? 'good' : '',
            says: key.unreadable ? 'Kept, but cannot be read' : key.set ? 'Set' : 'Not set',
            level: key.unreadable ? 'bad' : '',
          })),
        ),
        h('p', { class: 'small' }, 'Keys are typed and changed under Location, Keys and connections in the app. This page never shows one.'),
      ];
    });
  }

  async function refresh() {
    const read = await readAll({
      health: '/health',
      me: '/screens/me',
      screens: '/screens',
      printers: '/print/printers',
      queued: '/print/jobs?status=queued',
      leased: '/print/jobs?status=leased',
      log: '/print/log?limit=200',
      trouble: '/print/log?only=trouble&limit=40',
      online: '/online/status',
      phones: '/phones/status',
      maps: '/maps/status',
      push: '/push/status',
      keys: '/hub/keys',
    });
    const nowMs = hubClock.now();
    drawHub(read);
    drawPrinters(read, nowMs);
    drawPapers(read, nowMs);
    drawScreens(read, nowMs);
    drawLinks(read, nowMs);
    drawKeys(read);
    frame.read();
  }

  return { refresh, move: async () => true, leave: async () => true, close() {} };
}
