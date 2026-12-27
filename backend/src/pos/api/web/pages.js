// The settings the dashboard offers, a page each (docs/web-dashboard.md, "Settings").
//
// Every page is one setting of the hub: it is read with `GET /settings/<key>` and saved whole with
// `PUT /settings/<key>`, the calls the app's own Location pages use. The pages stand under the app's
// headings and say what the app says, so a manager who knows one knows the other. A page is
// `{key, title, about, draw(d, f), check(d), out(d)}`: `draw` makes its controls over the draft `d` with the
// makers of fields.js, `check` answers what is wrong with the draft in words (or nothing), and `out` is what
// is sent. The hub checks everything again and its refusal is said in the Save bar.

import { channelName } from './words.js';

const whole = (n) => Number.isInteger(n) && n >= 0;
const zero = (n) => (n === null || n === undefined ? 0 : n);

/** What is wrong with a list of names: one empty, or two the same. */
function names(list, empty, twice) {
  const said = list.map((name) => name.trim().toLowerCase());
  if (said.some((name) => name === '')) return empty;
  if (new Set(said).size !== said.length) return twice;
  return null;
}

/** Amber before red, and both whole numbers: what the table timers and the kitchen screens both ask. */
function amberRed(times, wholeWords, orderWords) {
  if (!whole(times.warn) || !whole(times.late)) return wholeWords;
  if (times.late > 0 && times.late <= times.warn) return orderWords;
  return null;
}

const pinEntry = {
  key: 'pin_entry',
  title: 'Auto-confirm PINs',
  draw: (d, f) => [
    f.toggle({
      title: 'Auto-confirm PINs',
      about: () => (d.auto_confirm ? 'A PIN is taken the moment its fourth digit is typed, with nothing more to tap' : 'A PIN waits for OK after its fourth digit'),
      get: () => d.auto_confirm,
      set: (on) => (d.auto_confirm = on),
    }),
  ],
  out: (d) => ({ auto_confirm: d.auto_confirm }),
};

const seats = {
  key: 'seats',
  title: 'Guests and seats',
  draw: (d, f) => [
    f.toggle({
      title: 'Guests and seats',
      about: () => (d.enabled ? 'Opening a table asks how many guests; each dish is rung in for a seat, or for the whole table' : 'A table opens without asking how many guests; its order shows no guest count and no seats'),
      get: () => d.enabled,
      set: (on) => (d.enabled = on),
    }),
  ],
  out: (d) => ({ enabled: d.enabled }),
};

const coursing = {
  key: 'coursing',
  title: 'Courses',
  draw: (d, f) => [
    f.toggle({
      title: 'Course the dishes',
      about: () => (d.enabled ? 'Each dish goes to a course that is held and fired on its own' : 'Every dish is sent together; the order screen shows no courses'),
      get: () => d.enabled,
      set: (on) => (d.enabled = on),
    }),
    f.names({
      title: 'Courses',
      about: 'In the order the kitchen serves them. The star marks where a new dish goes; a course added here can take the star once it is saved.',
      add: 'Add course',
      word: 'Course',
      get: () => d.courses,
      set: (rows) => (d.courses = rows),
      star: { label: 'New dishes go here', get: () => d.default, set: (id) => (d.default = id) },
      when: () => d.enabled,
    }),
  ],
  check(d) {
    return names(d.courses.map((course) => course.name), 'Every course needs a name', 'Two courses have the same name');
  },
  out: (d) => ({ enabled: d.enabled, default: d.courses.some((course) => course.id === d.default) ? d.default : null, courses: d.courses.map((course) => ({ id: course.id ?? null, name: course.name.trim() })) }),
};

const STAGES = [
  ['sat', 'Seated, nothing ordered', 'From when the table is seated'],
  ['unsent', 'Dishes not sent', 'From the first dish nobody sent'],
  ['held', 'Course held', 'From when the course before it went'],
  ['fired', 'Everything sent', 'From the last dish sent: a nudge to look in'],
];

const tableTimers = {
  key: 'table_timers',
  title: 'Table timers',
  draw: (d, f) => [
    f.toggle({
      title: 'Countdown ring on each table',
      about: 'The ring starts whole and unwinds counter-clockwise, like a timer. It turns amber after the first number of minutes and runs out, flashing red, after the second. 0 is never.',
      get: () => d.enabled,
      set: (on) => (d.enabled = on),
    }),
    ...STAGES.map(([stage, title, about]) =>
      f.numbers({
        title,
        about,
        when: () => d.enabled,
        cells: [
          { label: 'Amber', unit: 'min', get: () => d.stages[stage].warn, set: (n) => (d.stages[stage].warn = n) },
          { label: 'Red', unit: 'min', get: () => d.stages[stage].late, set: (n) => (d.stages[stage].late = n) },
        ],
      }),
    ),
  ],
  check(d) {
    for (const [stage, title] of STAGES) {
      const name = title.toLowerCase();
      const wrong = amberRed(d.stages[stage], `The minutes for "${name}" must be whole numbers, 0 for never`, `For "${name}", red must come after amber`);
      if (wrong) return wrong;
    }
    return null;
  },
  out: (d) => ({ enabled: d.enabled, stages: d.stages }),
};

const CHANNELS = ['counter', 'phone', 'online', 'delivery'];
const PRESETS = 4; // the app's `Quotes.presetsMax`: a to-go order has room for four time buttons

const quotes = {
  key: 'quotes',
  title: 'Quote times',
  about: 'Minutes promised for a new order, per channel.',
  // (the time buttons stand a box each, an empty box being no button: the draft keeps the four boxes)
  into: (d) => ({ ...d, big_orders: { dishes: d.big_orders.dishes || null, minutes: d.big_orders.minutes || null }, boxes: Array.from({ length: PRESETS }, (_, i) => d.presets[i] ?? null) }),
  draw: (d, f) => [
    ...CHANNELS.map((channel) => f.number({ title: channelName(channel), unit: 'min', get: () => d.minutes[channel], set: (n) => (d.minutes[channel] = n) })),
    f.picks({
      title: 'Pay at pickup',
      about: 'A highlighted channel offers "At pickup": nothing is taken, the order goes to the kitchen, and the ready text asks the customer to pay at pickup.',
      options: CHANNELS.map((channel) => ({ value: channel, name: channelName(channel) })),
      get: () => d.pay_at_pickup,
      set: (list) => (d.pay_at_pickup = list),
    }),
    f.part('Catering'),
    f.number({
      title: 'Ticket to the kitchen',
      about: 'How long before its time the kitchen gets the ticket of a catering order. It may always be sent with money still to collect.',
      unit: 'min',
      get: () => d.minutes.catering,
      set: (n) => (d.minutes.catering = n),
    }),
    f.part('Big orders'),
    f.numbers({
      title: 'Promise a big order later',
      about: 'An order with this many dishes or more is promised later. The time moves when the order is sent, and the order screen shows it before. Leave both empty for no extra time.',
      cells: [
        { label: 'From', unit: 'dishes', get: () => d.big_orders.dishes, set: (n) => (d.big_orders.dishes = n) },
        { label: 'Add', unit: 'min', get: () => d.big_orders.minutes, set: (n) => (d.big_orders.minutes = n) },
      ],
    }),
    f.part('Time buttons'),
    f.numbers({
      title: 'Times a to-go order offers',
      about: 'A to-go order offers these times from now, between ASAP and Later. Leave a box empty for one button fewer.',
      cells: d.boxes.map((_, i) => ({ unit: i === d.boxes.length - 1 ? 'min' : '', placeholder: 'min', get: () => d.boxes[i], set: (n) => (d.boxes[i] = n) })),
    }),
  ],
  check(d) {
    for (const channel of [...CHANNELS, 'catering']) {
      if (!whole(d.minutes[channel])) return `Minutes for ${channelName(channel).toLowerCase()} must be a whole number`;
    }
    const [dishes, more] = [zero(d.big_orders.dishes), zero(d.big_orders.minutes)];
    if (!whole(dishes) || !whole(more) || dishes > 0 !== more > 0) return 'For big orders, fill in both the dishes and the minutes, or leave both empty';
    if (d.boxes.some((n) => n !== null && !(whole(n) && n >= 1 && n <= 1440))) return 'A time button is 1 to 1440 minutes from now, or empty for none';
    return null;
  },
  // each time button once, the soonest first, whatever order they were typed in
  out: (d) => ({
    minutes: d.minutes,
    pay_at_pickup: d.pay_at_pickup,
    big_orders: { dishes: zero(d.big_orders.dishes), minutes: zero(d.big_orders.minutes) },
    presets: [...new Set(d.boxes.filter((n) => n !== null))].sort((a, b) => a - b),
  }),
};

const bag = {
  key: 'bag',
  title: 'To-go question',
  draw: (d, f) => [
    f.toggle({
      title: 'Ask before a to-go order is sent',
      about: () => (d.enabled ? 'Once an order. It is not sent until somebody answers, and "Nothing" is an answer' : 'To-go orders are sent with nothing asked'),
      get: () => d.enabled,
      set: (on) => (d.enabled = on),
    }),
    f.text({ title: 'The question', max: 60, get: () => d.question, set: (words) => (d.question = words), when: () => d.enabled }),
    f.names({
      title: 'What it offers',
      about: "One button each, in this order. The answer prints on the takeout station's ticket.",
      add: 'Add choice',
      word: 'Choice',
      get: () => d.choices,
      set: (rows) => (d.choices = rows),
      when: () => d.enabled,
    }),
  ],
  check(d) {
    if (d.enabled && d.choices.length === 0) return 'List at least one thing to offer, or turn the question off';
    return names(d.choices.map((choice) => choice.name), 'Every choice needs a name', 'Two choices have the same name');
  },
  out: (d) => ({ enabled: d.enabled, question: d.question.trim(), choices: d.choices.map((choice) => ({ id: choice.id ?? null, name: choice.name.trim() })) }),
};

const kitchenScreens = {
  key: 'kitchen_screens',
  title: 'Kitchen screens',
  about: "A ticket on a station's screen changes colour by the minutes it has been in the kitchen. 0 is never.",
  draw: (d, f) => [
    f.number({ title: 'Amber', about: 'Minutes until amber', unit: 'min', get: () => d.warn, set: (n) => (d.warn = n) }),
    f.number({ title: 'Red', about: 'Minutes until red', unit: 'min', get: () => d.late, set: (n) => (d.late = n) }),
    // (a hub older than the switch answers without it: the page then keeps to the minutes)
    ...(typeof d.marks_ready === 'boolean'
      ? [
          f.toggle({
            title: 'The kitchen marks to-go orders Ready',
            about: () =>
              d.marks_ready
                ? 'When the last dish of a to-go order is marked at the takeout station, or sent out at the pass, the order is marked Ready, as a tap on Ready does: the customer gets the ready text'
                : 'The staff tap Ready on a to-go order',
            get: () => d.marks_ready,
            set: (on) => (d.marks_ready = on),
          }),
        ]
      : []),
  ],
  check: (d) => amberRed(d, 'The minutes must be whole numbers, 0 for never', 'Red must come after amber'),
  out: (d) => ({ warn: d.warn, late: d.late, ...(typeof d.marks_ready === 'boolean' ? { marks_ready: d.marks_ready } : {}) }),
};

const kitchenNotes = {
  key: 'kitchen_notes',
  title: 'Kitchen notes',
  draw: (d, f) => [
    f.names({
      title: 'Notes',
      about: "One button each over a dish's note, in this order. A tap puts the words in the note, which prints under the dish. With no note listed, a note to the kitchen is typed.",
      add: 'Add note',
      word: 'Note',
      plain: true,
      max: 200,
      get: () => d.notes,
      set: (rows) => (d.notes = rows),
    }),
  ],
  check: (d) => names(d.notes, 'Every note needs its words', 'Two notes say the same'),
  out: (d) => ({ notes: d.notes.map((note) => note.trim()) }),
};

const voids = {
  key: 'voids',
  title: 'Voids',
  draw: (d, f) => [
    f.toggle({
      title: 'A manager approves each void',
      about: () => (d.approval === 'manager' ? "A manager's PIN is typed for every dish voided after it went to the kitchen" : 'Whoever is on the check voids a sent dish with a reason alone'),
      get: () => d.approval === 'manager',
      set: (on) => (d.approval = on ? 'manager' : 'none'),
    }),
    f.names({
      title: 'Reasons',
      about: 'The person voiding picks one. A dish the kitchen has not seen comes off with nothing asked.',
      add: 'Add reason',
      word: 'Reason',
      max: 100,
      get: () => d.reasons,
      set: (rows) => (d.reasons = rows),
    }),
  ],
  check(d) {
    if (d.reasons.length === 0) return 'List at least one reason to pick from';
    return names(d.reasons.map((reason) => reason.name), 'Every reason needs a name', 'Two reasons have the same name');
  },
  out: (d) => ({ approval: d.approval, reasons: d.reasons.map((reason) => ({ id: reason.id ?? null, name: reason.name.trim() })) }),
};

const RULES = {
  half_up: ['Half up', 'To the nearest cent. Exactly half a cent goes to the higher cent.'],
  half_down: ['Half down', 'To the nearest cent. Exactly half a cent goes to the lower cent.'],
  half_away_from_zero: ['Half away from zero', 'To the nearest cent. Exactly half a cent goes to the cent further from zero.'],
  half_toward_zero: ['Half toward zero', 'To the nearest cent. Exactly half a cent goes to the cent nearer to zero.'],
  half_even: ['Half even', 'To the nearest cent. Exactly half a cent goes to the cent that ends in an even digit.'],
  ceiling: ['Ceiling', 'Always to the next cent up, however little is past the cent.'],
  floor: ['Floor', 'Always to the next cent down, however much is past the cent.'],
};

const centRounding = {
  key: 'cent_rounding',
  title: 'Rounding to the cent',
  about: 'Which cent an amount becomes when it falls between two: a percentage off, a percentage charged, the sales tax, the tips a bill suggests. Orders opened from now on go by the rule picked here. A check that is already open keeps the rule it was opened under.',
  draw: (d, f) => [
    f.pick({
      title: 'The rule',
      about: () => (RULES[d.rule] || ['', ''])[1],
      stack: true,
      options: d.rules.map((rule) => ({ value: rule, name: `${(RULES[rule] || [rule])[0]}${rule === d.standard ? ' (as it has been until now)' : ''}` })),
      get: () => d.rule,
      set: (rule) => (d.rule = rule),
    }),
    f.note('Above zero, Half up and Half away from zero come to the same cent, and so do Half down and Half toward zero. They part only below zero, and nothing worked out on a check is below zero.'),
    f.note('The sales tax is rounded by this rule too. A state may say how its tax is rounded: ask your accountant before you change this.'),
  ],
  out: (d) => ({ rule: d.rule }),
};

const waste = {
  key: 'waste',
  title: 'Waste reasons',
  draw: (d, f) => [
    f.names({
      title: 'Reasons',
      about: 'Why food goes into the waste log, one button each, in this order. A dish given to a guest is not waste: it is a comp, on the check.',
      add: 'Add reason',
      word: 'Reason',
      plain: true,
      max: d.limits?.reasons || 12,
      most: d.limits?.reason || 24,
      get: () => d.reasons,
      set: (rows) => (d.reasons = rows),
    }),
  ],
  check(d) {
    if (d.reasons.length === 0) return 'The log needs at least one reason to pick from';
    return names(d.reasons, 'Every reason needs its words', 'Two reasons say the same');
  },
  out: (d) => ({ reasons: d.reasons.map((reason) => reason.trim()) }),
};

const restaurant = {
  key: 'restaurant',
  title: 'Restaurant details',
  about: 'A bill prints the name, the address and the phone number at its top. The fax number, the email address, the website and the hours print where a layout turns them on (Ticket and bill layouts, in the app). An empty box prints nothing.',
  draw: (d, f) => [
    !d.saved && (d.name || d.address.length > 0) ? f.note('The name and the address here are the lines that were typed at the top of the bill. A phone number among them belongs in its own box.') : null,
    f.text({ title: 'Name', max: 60, get: () => d.name, set: (words) => (d.name = words) }),
    f.lines({ title: 'Address', about: 'One line each, as it is to print.', rows: 3, placeholder: 'Street\nTown, state and ZIP', get: () => d.address, set: (rows) => (d.address = rows) }),
    f.text({ title: 'Phone', kind: 'tel', max: 40, get: () => d.phone, set: (words) => (d.phone = words) }),
    f.text({ title: 'Fax', kind: 'tel', max: 40, get: () => d.fax, set: (words) => (d.fax = words) }),
    f.text({ title: 'Email', kind: 'email', max: 80, get: () => d.email, set: (words) => (d.email = words) }),
    f.text({ title: 'Website', kind: 'url', max: 80, get: () => d.website, set: (words) => (d.website = words) }),
    f.lines({ title: 'Hours', about: 'One line each, as it is to print.', rows: 4, placeholder: 'Mon-Thu 11:30 AM - 9:30 PM\nFri-Sat 11:30 AM - 10:30 PM', get: () => d.hours, set: (rows) => (d.hours = rows) }),
  ],
  out: (d) => ({ name: d.name.trim(), address: d.address, phone: d.phone.trim(), fax: d.fax.trim(), email: d.email.trim(), website: d.website.trim(), hours: d.hours }),
};

const TICKETS = [
  ['numbered', 'Number the tickets of one send', '"Ticket 2 of 3", when more than one station is cooking'],
  ['also_at', 'Name the other stations on each ticket', '"Also at: Wok 2, Sushi Bar", so a cook can time a dish against them'],
  ['paid', 'Print PAID or NOT PAID on to-go orders', "On the takeout station's ticket, with what is still to collect"],
  ['moved', 'Tell the kitchen when a table moves', 'A MOVED slip at each station still cooking for it, with the new table'],
  ['pack', 'Print a pack sheet with a catering order', 'With its first tickets, where to-go orders are packed: every dish with a box to tick'],
];

const tickets = {
  key: 'tickets',
  title: 'Kitchen tickets',
  draw: (d, f) => TICKETS.map(([key, title, about]) => f.toggle({ title, about, get: () => d[key], set: (on) => (d[key] = on) })),
  out: (d) => Object.fromEntries(TICKETS.map(([key]) => [key, d[key]])),
};

const timeClock = {
  key: 'time_clock',
  title: 'Time clock',
  draw: (d, f) => [
    f.toggle({
      title: 'Time clock',
      about: () => (d.enabled ? 'Staff clock in and out and take breaks with their own PIN: Time clock on the sign-in screen, or in the menu once signed in' : 'Off: nobody is asked to clock in'),
      get: () => d.enabled,
      set: (on) => (d.enabled = on),
    }),
    f.toggle({
      title: 'Breaks count as time worked',
      about: () => (d.breaks_paid ? 'A break stays in the hours' : 'Off: a break is taken out of the hours'),
      get: () => d.breaks_paid,
      set: (on) => (d.breaks_paid = on),
      when: () => d.enabled,
    }),
    f.pick({
      title: 'The pay week starts on',
      options: [
        { value: 'mon', name: 'Monday' },
        { value: 'sun', name: 'Sunday' },
      ],
      get: () => d.week_starts,
      set: (day) => (d.week_starts = day),
      when: () => d.enabled,
    }),
  ],
  out: (d) => ({ enabled: d.enabled, breaks_paid: d.breaks_paid, week_starts: d.week_starts }),
};

const textPreviews = {
  key: 'text_previews',
  title: 'Links and maps in texts',
  draw: (d, f) => [
    f.toggle({
      title: 'Preview links in texts',
      about: () => (d.links ? 'A link a customer texts shows what it leads to: a video, a place, a page. The hub looks it up' : 'A link in a text shows as its words only, and the hub looks nothing up'),
      get: () => d.links,
      set: (on) => (d.links = on),
    }),
    f.toggle({
      title: 'Maps in texts',
      about: () => (d.maps ? 'A place a customer shares shows on a small map, drawn from OpenStreetMap' : 'A place a customer shares shows by its name and address, with no map'),
      get: () => d.maps,
      set: (on) => (d.maps = on),
    }),
  ],
  out: (d) => ({ links: d.links, maps: d.maps }),
};

/** The pages, under the headings of the app's Location screen and in its order. */
export const GROUPS = [
  { title: 'Team & permissions', pages: [pinEntry] },
  { title: 'Dining & floor', pages: [seats, coursing, tableTimers] },
  { title: 'Takeout & delivery', pages: [quotes, bag] },
  { title: 'Kitchen, voids & food cost', pages: [kitchenScreens, kitchenNotes, voids, centRounding, waste] },
  { title: 'Printers, tickets & bills', pages: [restaurant, tickets] },
  { title: 'Loyalty, clock & phones', pages: [timeClock] },
  { title: 'Keys & connections', pages: [textPreviews] },
];

export const PAGES = GROUPS.flatMap((group) => group.pages);
