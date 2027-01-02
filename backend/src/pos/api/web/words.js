// How the dashboard says money, counts and times (docs/web-dashboard.md, "For developers").
//
// Money comes from the hub as text ("3356.95") and is only ever shown: nothing here adds two amounts up to
// say a third. Where a share or a pace is worked out for a drawing, it is from the hub's own figures and
// is said as a percentage, never as money.

/** The hub's clock, as far as the page knows it: what the hub last said the time was, carried on by this
 * device's clock. An age ("4 min") is reckoned by it, so a laptop whose clock is off says no wrong age. */
export const hubClock = {
  ahead: 0,
  set(nowMs) {
    if (typeof nowMs === 'number' && nowMs > 0) this.ahead = nowMs - Date.now(); // (NaN is no number over 0)
  },
  now() {
    return Date.now() + this.ahead;
  },
};

export function number(value) {
  const n = typeof value === 'number' ? value : Number.parseFloat(value);
  return Number.isFinite(n) ? n : 0;
}

/** "$3,356.95", from the hub's "3356.95"; an em dash for nothing at all. */
export function dollars(value) {
  if (value === null || value === undefined || value === '') return '—';
  const n = number(value);
  const text = Math.abs(n).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  return `${n < 0 ? '-' : ''}$${text}`;
}

/** "$3,357": for an axis and a bar's end, where cents are noise. */
export function roundDollars(value) {
  const n = Math.round(number(value));
  return `${n < 0 ? '-' : ''}$${Math.abs(n).toLocaleString('en-US')}`;
}

export function whole(value) {
  return Math.round(number(value)).toLocaleString('en-US');
}

/** "1 check", "3 checks". */
export function count(n, one, many) {
  return `${whole(n)} ${number(n) === 1 ? one : many || `${one}s`}`;
}

/** "7:41 PM" on this device's clock. */
export function clockTime(ms) {
  if (!ms) return '';
  return new Date(ms).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });
}

/** How long ago that was by the hub's clock: "just now", "12 min", "1 h 35 min", "3 days". Nothing is
 * said in seconds: a figure that changed at every reading would be the only thing moving on the page. */
export function age(ms, nowMs = hubClock.now()) {
  if (!ms) return '';
  const seconds = Math.max(0, Math.round((nowMs - ms) / 1000));
  if (seconds < 60) return 'just now';
  const minutes = Math.round(seconds / 60);
  if (minutes < 60) return `${minutes} min`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return minutes % 60 ? `${hours} h ${minutes % 60} min` : `${hours} h`;
  const days = Math.round(hours / 24);
  return days === 1 ? '1 day' : `${days} days`;
}

/** "ago" where there was a time to say: "12 min ago", "just now". */
export function ago(ms, nowMs) {
  const said = age(ms, nowMs);
  return said === '' || said === 'just now' ? said : `${said} ago`;
}

/** An hour of the day as a clock says it: 17 is "5 PM". */
export function hourName(hour) {
  return `${hour % 12 === 0 ? 12 : hour % 12} ${hour < 12 ? 'AM' : 'PM'}`;
}

/** The weekday of a day the hub names ("2026-12-17"): "Thursday". */
export function weekday(day) {
  const [y, m, d] = String(day || '').split('-').map(Number);
  if (!y || !m || !d) return '';
  return new Date(y, m - 1, d).toLocaleDateString('en-US', { weekday: 'long' });
}

/** "Thu, Dec 17" for a day the hub names. */
export function dayName(day) {
  const [y, m, d] = String(day || '').split('-').map(Number);
  if (!y || !m || !d) return '';
  return new Date(y, m - 1, d).toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' });
}

/** A day as the hub names it, from this device's calendar: "2026-12-24". */
export function isoDay(date) {
  const two = (n) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())}`;
}

/** What a printer said went wrong, in a restaurant's words: the app's own for each (`printerTrouble`,
 * apps/pos_app/lib/print_log.dart), and the hub's words where the trouble is not one of these. The hub
 * keeps what the network said ("[Errno 111] Connection refused"), which tells a manager nothing. */
export function printerTrouble(error) {
  const said = String(error || '').toLowerCase();
  if (said.includes('timed out') || said.includes('timeout')) return 'the printer did not answer';
  if (said.includes('refused')) return 'the printer refused the connection';
  if (said.includes('no route') || said.includes('unreachable')) return 'the printer cannot be reached on the network';
  if (said.includes('reset') || said.includes('broken pipe')) return 'the printer hung up part way';
  if (said.includes('name or service') || said.includes('getaddrinfo')) return 'the printer’s address is not known';
  if (said.includes('not a printer address')) return 'what is set as the printer’s address is not one';
  return String(error || '');
}

/** How a line of the 86 board stands, in the words of the app's own list (`BoardRow.said`,
 * apps/pos_app/lib/eighty_six.dart): "Out today", "Stays out · in Rice, Lunch Rice" (a choice, and the groups
 * it is out in), "3 of 12 left". */
export function boardSays(item) {
  if (item.status === 'available') return `${item.left} of ${item.total} left`;
  const back = item.until ? 'Out today' : 'Stays out';
  const sold = item.total ? `all ${item.total} sold` : '';
  const where = item.groups?.length ? `in ${item.groups.join(', ')}` : '';
  return [back, sold, where].filter(Boolean).join(' · ');
}

/** "13.6%" */
export function percent(share) {
  const n = Math.abs(share) * 100;
  return `${n >= 100 ? Math.round(n) : n.toFixed(1)}%`;
}

// The app's own words for these (apps/pos_app/lib/day_report.dart, takeout.dart).
const KINDS = { dine_in: 'Tables', tab: 'Bar tabs', takeout: 'To go', delivery: 'Delivery' };
const METHODS = { cash: 'Cash', card: 'Card', online: 'Paid online', elsewhere: 'Paid elsewhere' };
const CHANNELS = { counter: 'Counter', phone: 'Phone', online: 'Online', delivery: 'Delivery', catering: 'Catering' };
const ROLES = { primary: 'The main hub', replica: 'The standby hub', memory: 'A trial hub that keeps nothing' };

export const kindName = (kind) => KINDS[kind] || kind;
export const methodName = (method) => METHODS[method] || method;
export const channelName = (channel) => CHANNELS[channel] || channel;
export const roleName = (role) => ROLES[role] || role;
