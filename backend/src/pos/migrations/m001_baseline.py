"""Migration 1: every table the hub kept before there were migrations.

Until 2026-12 each store made its own tables as the hub started: `CREATE TABLE IF NOT EXISTS` for the table
as the newest build wrote it, and `ALTER TABLE ... ADD COLUMN IF NOT EXISTS` for each column it had gained
since its first hubs. This is all of that in one place, each store's statements as they stood and in the order
they stood in (docs/migrations.md lists where every table came from).

It meets two kinds of database and leaves both with the same tables, columns, constraints and indexes:

- an empty one (a new hub, a test): everything is made;
- one from before the migrations (a hub that is updated, a backup of one that is restored): what is there is
  kept as it is with every row in it, what is missing is added. Every statement says `IF NOT EXISTS`, so it
  does not matter which build the database last ran under, or whether it has run under this one before.

Nothing here drops, renames or rewrites anything. The one statement that changes rows marks an index of the
orders made before 2026-11-16 as behind the log, so that it is worked out again (see there).

This file is as hubs have applied it: it is not edited any more. A change to a table is a new migration.
"""

SQL = """
-- The order log and its index (pos.sync.pgstore)
CREATE TABLE IF NOT EXISTS ops (
    seq         BIGINT PRIMARY KEY,
    op_id       TEXT NOT NULL UNIQUE,
    order_id    TEXT NOT NULL,
    hlc_wall    BIGINT NOT NULL,
    hlc_counter INTEGER NOT NULL,
    hlc_node    TEXT NOT NULL,
    device      TEXT NOT NULL,
    kind        TEXT NOT NULL,
    data        JSONB NOT NULL DEFAULT '{}'::jsonb,
    received_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ops_order_id ON ops (order_id, seq);
CREATE TABLE IF NOT EXISTS orders (
    order_id TEXT PRIMARY KEY,
    status   TEXT NOT NULL,
    first_ms BIGINT,
    last_ms  BIGINT,
    version  BIGINT NOT NULL,
    tip      TEXT NOT NULL,
    phone    TEXT NOT NULL DEFAULT '',
    promised_ms BIGINT
);
CREATE INDEX IF NOT EXISTS orders_open ON orders (order_id) WHERE status = 'open';
CREATE INDEX IF NOT EXISTS orders_first_ms ON orders (first_ms);
CREATE INDEX IF NOT EXISTS orders_last_ms ON orders (last_ms);
-- What the index came to keep after it was first made: the customer's number on each order, as digits (added
-- 2026-11-15) and the time an order is promised for (added 2026-11-16). Both are in the log and not in the rows
-- of an index made before them: such an index has every row marked as behind the log (no order is at version
-- 0), and the hub that starts next works each of them out again from the log (PgOpStore._ensure_index).
DO $$ BEGIN
  IF (SELECT count(*) FROM information_schema.columns
      WHERE table_schema = current_schema() AND table_name = 'orders'
        AND column_name IN ('phone', 'promised_ms')) < 2 THEN
    UPDATE orders SET version = 0;
  END IF;
END $$;
ALTER TABLE orders ADD COLUMN IF NOT EXISTS phone TEXT NOT NULL DEFAULT '';
ALTER TABLE orders ADD COLUMN IF NOT EXISTS promised_ms BIGINT;
CREATE INDEX IF NOT EXISTS orders_phone ON orders (phone, first_ms) WHERE phone <> '';
CREATE INDEX IF NOT EXISTS orders_promised_ms ON orders (promised_ms) WHERE promised_ms IS NOT NULL;

-- The menu (pos.menu.store)
DO $$ BEGIN CREATE TYPE owner_kind AS ENUM ('item','variant','ingredient','category');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE TYPE ingredient_kind AS ENUM ('stock','prep');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE TYPE allergen_level AS ENUM ('contains','may_contain','free');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE TYPE avail_status AS ENUM ('available','sold_out','hidden');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE TABLE IF NOT EXISTS unit (
  code      text PRIMARY KEY,
  dimension text NOT NULL CHECK (dimension IN ('mass','volume','count')),
  to_base   numeric(14,6) NOT NULL
);
CREATE TABLE IF NOT EXISTS allergen (
  code     text PRIMARY KEY,
  names    jsonb NOT NULL,
  is_major boolean NOT NULL DEFAULT false,
  sort     int NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS station (
  id            uuid PRIMARY KEY,
  code          text UNIQUE NOT NULL,
  names         jsonb NOT NULL,
  printers      text[] NOT NULL DEFAULT '{}',
  cross_contact text[] NOT NULL DEFAULT '{}'
);
CREATE TABLE IF NOT EXISTS category (
  id           uuid PRIMARY KEY,
  parent_id    uuid REFERENCES category DEFERRABLE INITIALLY DEFERRED,
  code         text UNIQUE NOT NULL,
  names        jsonb NOT NULL,
  tax_class    text,
  station_id   uuid REFERENCES station DEFERRABLE INITIALLY DEFERRED,
  prep_minutes int,
  sort         int NOT NULL DEFAULT 0,
  active       boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS item (
  id           uuid PRIMARY KEY,
  code         text UNIQUE NOT NULL,
  category_id  uuid NOT NULL REFERENCES category DEFERRABLE INITIALLY DEFERRED,
  kind         text NOT NULL DEFAULT 'standard' CHECK (kind IN ('standard','combo')),
  names        jsonb NOT NULL,
  aliases      text[] NOT NULL DEFAULT '{}',
  description  jsonb NOT NULL DEFAULT '{}',
  tax_class    text,
  station_id   uuid REFERENCES station DEFERRABLE INITIALLY DEFERRED,
  prep_minutes int,
  tags         text[] NOT NULL DEFAULT '{}',
  attrs        jsonb NOT NULL DEFAULT '{}',
  active       boolean NOT NULL DEFAULT true,
  sort         int NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS item_variant (
  id                  uuid PRIMARY KEY,
  item_id             uuid NOT NULL REFERENCES item ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  code                text NOT NULL,
  names               jsonb NOT NULL,
  base_price          numeric(10,2) NOT NULL,
  recipe_scale        numeric(8,4) NOT NULL DEFAULT 1,
  component_overrides jsonb NOT NULL DEFAULT '[]',
  plu                 text,
  sort                int NOT NULL DEFAULT 0,
  active              boolean NOT NULL DEFAULT true,
  UNIQUE (item_id, code)
);
-- What one of the size costs to make, typed by the owner (2026-12, docs/cost-per-dish.md); NULL: not typed.
ALTER TABLE item_variant ADD COLUMN IF NOT EXISTS cost numeric(10,2);
CREATE TABLE IF NOT EXISTS modifier_group (
  id               uuid PRIMARY KEY,
  code             text UNIQUE NOT NULL,
  names            jsonb NOT NULL,
  min_select       int NOT NULL DEFAULT 0,
  max_select       int,
  free_count       int NOT NULL DEFAULT 0,
  allow_quantity   boolean NOT NULL DEFAULT false,
  allow_duplicates boolean NOT NULL DEFAULT false,
  display          text NOT NULL DEFAULT 'inline',
  sort             int NOT NULL DEFAULT 0,
  source_category_id uuid REFERENCES category DEFERRABLE INITIALLY DEFERRED,
  hidden_station_ids uuid[]
);
ALTER TABLE modifier_group
  ADD COLUMN IF NOT EXISTS source_category_id uuid REFERENCES category DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE modifier_group ADD COLUMN IF NOT EXISTS hidden_station_ids uuid[];
CREATE TABLE IF NOT EXISTS modifier_option (
  id                uuid PRIMARY KEY,
  group_id          uuid NOT NULL REFERENCES modifier_group ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  code              text NOT NULL,
  names             jsonb NOT NULL,
  kitchen_label     text,
  price_mode        text NOT NULL DEFAULT 'delta' CHECK (price_mode IN ('delta','absolute','free','linked')),
  price             numeric(10,2) NOT NULL DEFAULT 0,
  is_default        boolean NOT NULL DEFAULT false,
  max_qty           int,
  effects           jsonb NOT NULL DEFAULT '[]',
  linked_variant_id uuid REFERENCES item_variant DEFERRABLE INITIALLY DEFERRED,
  child_group_ids   uuid[] NOT NULL DEFAULT '{}',
  station_id        uuid REFERENCES station DEFERRABLE INITIALLY DEFERRED,
  routes_to_id      uuid REFERENCES station DEFERRABLE INITIALLY DEFERRED,
  sort              int NOT NULL DEFAULT 0,
  active            boolean NOT NULL DEFAULT true,
  UNIQUE (group_id, code)
);
ALTER TABLE modifier_option
  ADD COLUMN IF NOT EXISTS routes_to_id uuid REFERENCES station DEFERRABLE INITIALLY DEFERRED;
-- What a one-tap word on a choice charges (2026-11): times the option's price, for the location and by group.
CREATE TABLE IF NOT EXISTS option_word (
  code   text PRIMARY KEY CHECK (code IN ('extra','side','light')),
  factor numeric(6,3) NOT NULL CHECK (factor >= 0)
);
ALTER TABLE modifier_group ADD COLUMN IF NOT EXISTS word_factors jsonb;
CREATE TABLE IF NOT EXISTS modifier_attachment (
  id         uuid PRIMARY KEY,
  owner_kind owner_kind NOT NULL CHECK (owner_kind IN ('item','category')),
  owner_id   uuid NOT NULL,
  group_id   uuid NOT NULL REFERENCES modifier_group DEFERRABLE INITIALLY DEFERRED,
  overrides  jsonb NOT NULL DEFAULT '{}',
  excluded   boolean NOT NULL DEFAULT false,
  sort       int NOT NULL DEFAULT 0,
  UNIQUE (owner_kind, owner_id, group_id)
);
CREATE TABLE IF NOT EXISTS menu (
  id       uuid PRIMARY KEY,
  code     text UNIQUE NOT NULL,
  names    jsonb NOT NULL,
  channels text[] NOT NULL,
  schedule jsonb NOT NULL DEFAULT '{}',
  priority int NOT NULL DEFAULT 0,
  active   boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS menu_section (
  id        uuid PRIMARY KEY,
  menu_id   uuid NOT NULL REFERENCES menu ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  parent_id uuid REFERENCES menu_section DEFERRABLE INITIALLY DEFERRED,
  code      text NOT NULL,
  names     jsonb NOT NULL,
  display   jsonb NOT NULL DEFAULT '{}',
  sort      int NOT NULL DEFAULT 0,
  UNIQUE (menu_id, code)
);
CREATE TABLE IF NOT EXISTS menu_entry (
  id              uuid PRIMARY KEY,
  menu_id         uuid NOT NULL REFERENCES menu ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  section_id      uuid NOT NULL REFERENCES menu_section DEFERRABLE INITIALLY DEFERRED,
  item_id         uuid NOT NULL REFERENCES item DEFERRABLE INITIALLY DEFERRED,
  code            text NOT NULL,
  number          text,
  variant_ids     uuid[],
  price_overrides jsonb NOT NULL DEFAULT '{}',
  availability    jsonb NOT NULL DEFAULT '{}',
  visible         boolean NOT NULL DEFAULT true,
  featured        boolean NOT NULL DEFAULT false,
  display         jsonb NOT NULL DEFAULT '{}',
  sort            int NOT NULL DEFAULT 0,
  UNIQUE (menu_id, code),
  UNIQUE (menu_id, number) DEFERRABLE INITIALLY DEFERRED
);
CREATE TABLE IF NOT EXISTS availability_state (
  target_id uuid PRIMARY KEY,
  status    avail_status NOT NULL,
  until     timestamptz,
  reason    text,
  set_by    text,
  set_at    timestamptz NOT NULL DEFAULT now()
);
-- A number left on a dish (2026-11): `remaining` goes down as it sells, `total` is the number typed.
ALTER TABLE availability_state ADD COLUMN IF NOT EXISTS remaining int;
ALTER TABLE availability_state ADD COLUMN IF NOT EXISTS total int;
CREATE TABLE IF NOT EXISTS ingredient (
  id                    uuid PRIMARY KEY,
  code                  text UNIQUE NOT NULL,
  names                 jsonb NOT NULL,
  kind                  ingredient_kind NOT NULL,
  category              text,
  base_unit             text NOT NULL REFERENCES unit DEFERRABLE INITIALLY DEFERRED,
  each_grams            numeric(10,3),
  grams_per_ml          numeric(10,4),
  yield_pct             numeric(5,2) NOT NULL DEFAULT 100,
  cost_per_base_unit    numeric(12,6) NOT NULL DEFAULT 0,
  dietary_tags          text[] NOT NULL DEFAULT '{}',
  allergens_reviewed_at timestamptz,
  track_stock           boolean NOT NULL DEFAULT true,
  critical              boolean NOT NULL DEFAULT false,
  active                boolean NOT NULL DEFAULT true
);
CREATE TABLE IF NOT EXISTS ingredient_allergen (
  ingredient_id uuid NOT NULL REFERENCES ingredient ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  allergen_code text NOT NULL REFERENCES allergen DEFERRABLE INITIALLY DEFERRED,
  level         allergen_level NOT NULL CHECK (level <> 'free'),
  verified      boolean NOT NULL DEFAULT false,
  source        text,
  PRIMARY KEY (ingredient_id, allergen_code)
);
CREATE TABLE IF NOT EXISTS item_allergen_override (
  id            uuid PRIMARY KEY,
  owner_kind    owner_kind NOT NULL CHECK (owner_kind IN ('item','variant')),
  owner_id      uuid NOT NULL,
  allergen_code text NOT NULL REFERENCES allergen DEFERRABLE INITIALLY DEFERRED,
  level         allergen_level NOT NULL,
  reason        text NOT NULL,
  set_by        text,
  set_at        timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS recipe (
  id         uuid PRIMARY KEY,
  owner_kind owner_kind NOT NULL,
  owner_id   uuid NOT NULL,
  version    int NOT NULL,
  yield_qty  numeric(12,3) NOT NULL DEFAULT 1,
  yield_unit text REFERENCES unit DEFERRABLE INITIALLY DEFERRED,
  notes      text,
  is_current boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  created_by text,
  UNIQUE (owner_kind, owner_id, version)
);
CREATE UNIQUE INDEX IF NOT EXISTS recipe_current ON recipe (owner_kind, owner_id) WHERE is_current;
CREATE TABLE IF NOT EXISTS recipe_component (
  id             uuid PRIMARY KEY,
  recipe_id      uuid NOT NULL REFERENCES recipe ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED,
  code           text NOT NULL,
  component_kind text NOT NULL DEFAULT 'ingredient' CHECK (component_kind IN ('ingredient','variant')),
  ingredient_id  uuid REFERENCES ingredient DEFERRABLE INITIALLY DEFERRED,
  variant_id     uuid REFERENCES item_variant DEFERRABLE INITIALLY DEFERRED,
  qty            numeric(12,4) NOT NULL,
  unit           text NOT NULL REFERENCES unit DEFERRABLE INITIALLY DEFERRED,
  role           text,
  optional       boolean NOT NULL DEFAULT false,
  scales         boolean NOT NULL DEFAULT true,
  defaults       jsonb NOT NULL DEFAULT '{}',
  locked         boolean NOT NULL DEFAULT false,
  sort           int NOT NULL DEFAULT 0,
  UNIQUE (recipe_id, code)
);
CREATE INDEX IF NOT EXISTS recipe_component_ingredient ON recipe_component (ingredient_id);
CREATE INDEX IF NOT EXISTS recipe_component_variant ON recipe_component (variant_id);
CREATE TABLE IF NOT EXISTS audit_log (
  id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  at         timestamptz NOT NULL DEFAULT now(),
  actor      text,
  table_name text NOT NULL,
  row_id     text NOT NULL,
  action     text NOT NULL,
  before     jsonb,
  after      jsonb
);

-- Settings (pos.settings)
CREATE TABLE IF NOT EXISTS setting (
    key        TEXT PRIMARY KEY,
    data       JSONB NOT NULL DEFAULT '{}'::jsonb,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- The hub's keys (pos.keys)
CREATE TABLE IF NOT EXISTS hub_key (
    name       TEXT PRIMARY KEY,
    sealed     BYTEA,
    ending     TEXT NOT NULL DEFAULT '',
    shown      JSONB NOT NULL DEFAULT '{}'::jsonb,
    by_name    TEXT NOT NULL DEFAULT '',
    at_ms      BIGINT NOT NULL DEFAULT 0
);

-- The staff (pos.identity.staff_list)
CREATE TABLE IF NOT EXISTS staff_member (
    staff_id   TEXT PRIMARY KEY,
    seq        BIGSERIAL,
    name       TEXT NOT NULL,
    role       TEXT NOT NULL,
    pin_salt   TEXT NOT NULL DEFAULT '',
    pin_hash   TEXT NOT NULL DEFAULT '',
    removed    BOOLEAN NOT NULL DEFAULT FALSE,
    by_name    TEXT NOT NULL DEFAULT '',
    at_ms      BIGINT NOT NULL DEFAULT 0,
    pin_from   TEXT NOT NULL DEFAULT 'app',
    pin_by     TEXT NOT NULL DEFAULT '',
    pin_at_ms  BIGINT NOT NULL DEFAULT 0
);

-- Face templates (pos.identity.faces)
CREATE TABLE IF NOT EXISTS staff_face (
    sample_id  TEXT PRIMARY KEY,
    staff_id   TEXT NOT NULL,
    model      TEXT NOT NULL,
    vector     BYTEA NOT NULL,
    device     TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS staff_face_staff ON staff_face (staff_id);

-- Sign-in tags (pos.identity.tags)
CREATE TABLE IF NOT EXISTS staff_tag (
    staff_id   TEXT PRIMARY KEY,
    uid        TEXT NOT NULL UNIQUE,
    device     TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Staff preferences (pos.identity.preferences)
CREATE TABLE IF NOT EXISTS staff_preference (
    staff_id   TEXT PRIMARY KEY,
    data       JSONB NOT NULL DEFAULT '{}'::jsonb,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- The time clock (pos.timeclock)
CREATE TABLE IF NOT EXISTS clock_shift (
    shift_id  TEXT PRIMARY KEY,
    staff_id  TEXT NOT NULL,
    name      TEXT NOT NULL DEFAULT '',
    role      TEXT NOT NULL DEFAULT '',
    in_ms     BIGINT NOT NULL,
    out_ms    BIGINT,
    breaks    JSONB NOT NULL DEFAULT '[]'::jsonb,
    closed_by TEXT NOT NULL DEFAULT '',
    edited    BOOLEAN NOT NULL DEFAULT FALSE,
    removed   BOOLEAN NOT NULL DEFAULT FALSE
);
CREATE INDEX IF NOT EXISTS clock_shift_began ON clock_shift (in_ms);
CREATE UNIQUE INDEX IF NOT EXISTS clock_shift_open ON clock_shift (staff_id) WHERE out_ms IS NULL AND NOT removed;
CREATE TABLE IF NOT EXISTS clock_log (
    seq      BIGSERIAL PRIMARY KEY,
    entry_id TEXT NOT NULL UNIQUE,
    shift_id TEXT NOT NULL,
    staff_id TEXT NOT NULL,
    action   TEXT NOT NULL,
    at_ms    BIGINT NOT NULL,
    by_id    TEXT NOT NULL DEFAULT '',
    by_name  TEXT NOT NULL DEFAULT '',
    device   TEXT NOT NULL DEFAULT '',
    reason   TEXT NOT NULL DEFAULT '',
    before   JSONB,
    after    JSONB
);
CREATE INDEX IF NOT EXISTS clock_log_shift ON clock_log (shift_id);

-- Shift notes and the manager's log (pos.notes)
CREATE TABLE IF NOT EXISTS shift_note (
    note_id    TEXT PRIMARY KEY,
    text       TEXT NOT NULL,
    by_id      TEXT NOT NULL DEFAULT '',
    by_name    TEXT NOT NULL DEFAULT '',
    at_ms      BIGINT NOT NULL,
    until_ms   BIGINT,
    edited_ms  BIGINT,
    edited_by  TEXT NOT NULL DEFAULT '',
    removed_ms BIGINT,
    removed_by TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS shift_note_written ON shift_note (at_ms);
CREATE TABLE IF NOT EXISTS shift_note_seen (
    note_id  TEXT NOT NULL,
    staff_id TEXT NOT NULL,
    at_ms    BIGINT NOT NULL,
    PRIMARY KEY (note_id, staff_id)
);
CREATE TABLE IF NOT EXISTS manager_log (
    seq       BIGSERIAL PRIMARY KEY,
    entry_id  TEXT NOT NULL UNIQUE,
    subject   TEXT NOT NULL,
    text      TEXT NOT NULL,
    by_id     TEXT NOT NULL DEFAULT '',
    by_name   TEXT NOT NULL DEFAULT '',
    at_ms     BIGINT NOT NULL,
    device    TEXT NOT NULL DEFAULT '',
    struck_ms BIGINT,
    struck_by TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS manager_log_subject ON manager_log (subject);

-- Notes on a customer (pos.customers)
CREATE TABLE IF NOT EXISTS customer_note (
    phone      TEXT PRIMARY KEY,
    note       TEXT NOT NULL DEFAULT '',
    updated_by TEXT NOT NULL DEFAULT '',
    updated_ms BIGINT NOT NULL DEFAULT 0
);

-- Guest tags (pos.guest_tags)
CREATE TABLE IF NOT EXISTS guest_tag (
    phone      TEXT PRIMARY KEY,
    tags       JSONB NOT NULL DEFAULT '[]'::jsonb,
    updated_by TEXT NOT NULL DEFAULT '',
    updated_ms BIGINT NOT NULL DEFAULT 0
);
ALTER TABLE guest_tag ADD COLUMN IF NOT EXISTS name TEXT NOT NULL DEFAULT '';

-- The guests of a check (pos.check_guests)
CREATE TABLE IF NOT EXISTS check_guest (
    source    TEXT NOT NULL,
    source_id TEXT NOT NULL,
    order_id  TEXT NOT NULL,
    phone     TEXT NOT NULL,
    name      TEXT NOT NULL DEFAULT '',
    at_ms     BIGINT NOT NULL,
    PRIMARY KEY (source, source_id)
);
CREATE INDEX IF NOT EXISTS check_guest_order ON check_guest (order_id);
CREATE INDEX IF NOT EXISTS check_guest_phone ON check_guest (phone);
CREATE INDEX IF NOT EXISTS check_guest_at ON check_guest (at_ms);
ALTER TABLE check_guest ADD COLUMN IF NOT EXISTS pays BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE check_guest ADD COLUMN IF NOT EXISTS pays_by TEXT NOT NULL DEFAULT '';

-- Points changed by hand (pos.point_changes)
CREATE TABLE IF NOT EXISTS point_change (
    seq       BIGSERIAL PRIMARY KEY,
    change_id TEXT NOT NULL UNIQUE,
    phone     TEXT NOT NULL,
    points    INTEGER NOT NULL,
    reason    TEXT NOT NULL,
    by_name   TEXT NOT NULL DEFAULT '',
    by_id     TEXT NOT NULL DEFAULT '',
    at_ms     BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS point_change_phone ON point_change (phone);
CREATE INDEX IF NOT EXISTS point_change_at ON point_change (at_ms);

-- Reservations (pos.reservations)
CREATE TABLE IF NOT EXISTS reservation (
    seq          BIGSERIAL,
    booking_id   TEXT PRIMARY KEY,
    name         TEXT NOT NULL DEFAULT '',
    size         INTEGER NOT NULL,
    at_ms        BIGINT NOT NULL,
    phone        TEXT NOT NULL DEFAULT '',
    note         TEXT NOT NULL DEFAULT '',
    table_id     TEXT NOT NULL DEFAULT '',
    table_label  TEXT NOT NULL DEFAULT '',
    made_ms      BIGINT NOT NULL,
    by_id        TEXT NOT NULL DEFAULT '',
    by_name      TEXT NOT NULL DEFAULT '',
    arrived_ms   BIGINT,
    seated_ms    BIGINT,
    seated_table TEXT NOT NULL DEFAULT '',
    seated_label TEXT NOT NULL DEFAULT '',
    order_id     TEXT NOT NULL DEFAULT '',
    ended_ms     BIGINT,
    ended_why    TEXT NOT NULL DEFAULT '',
    ended_by     TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS reservation_at ON reservation (at_ms);

-- The waitlist (pos.waitlist)
CREATE TABLE IF NOT EXISTS waitlist_party (
    seq         BIGSERIAL,
    party_id    TEXT PRIMARY KEY,
    name        TEXT NOT NULL DEFAULT '',
    size        INTEGER NOT NULL,
    phone       TEXT NOT NULL DEFAULT '',
    quoted_min  INTEGER,
    note        TEXT NOT NULL DEFAULT '',
    at_ms       BIGINT NOT NULL,
    by_id       TEXT NOT NULL DEFAULT '',
    by_name     TEXT NOT NULL DEFAULT '',
    called_ms   BIGINT,
    seated_ms   BIGINT,
    table_id    TEXT NOT NULL DEFAULT '',
    table_label TEXT NOT NULL DEFAULT '',
    order_id    TEXT NOT NULL DEFAULT '',
    left_ms     BIGINT,
    left_why    TEXT NOT NULL DEFAULT '',
    ended_by    TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS waitlist_party_added ON waitlist_party (at_ms);

-- The waste log (pos.waste)
CREATE TABLE IF NOT EXISTS waste_entry (
    seq        BIGSERIAL PRIMARY KEY,
    entry_id   TEXT NOT NULL UNIQUE,
    at_ms      BIGINT NOT NULL,
    name       TEXT NOT NULL,
    qty        INTEGER NOT NULL,
    reason     TEXT NOT NULL,
    item       TEXT,
    variant_id TEXT,
    each       TEXT,
    note       TEXT NOT NULL DEFAULT '',
    by_id      TEXT NOT NULL DEFAULT '',
    by_name    TEXT NOT NULL DEFAULT '',
    device     TEXT NOT NULL DEFAULT '',
    struck_ms  BIGINT,
    struck_by  TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS waste_entry_written ON waste_entry (at_ms);

-- Tickets that wait for their time (pos.printing.held)
CREATE TABLE IF NOT EXISTS held_ticket (
    order_id TEXT PRIMARY KEY,
    start_ms BIGINT NOT NULL,
    parts    JSONB NOT NULL
);
CREATE INDEX IF NOT EXISTS held_ticket_start_ms ON held_ticket (start_ms);

-- The print log (pos.printing.log)
CREATE TABLE IF NOT EXISTS print_log (
    job_id  TEXT PRIMARY KEY,
    at_ms   BIGINT NOT NULL,
    printer TEXT NOT NULL,
    trouble BOOLEAN NOT NULL,
    entry   JSONB NOT NULL,
    script  JSONB NOT NULL
);
CREATE INDEX IF NOT EXISTS print_log_newest ON print_log (at_ms DESC, job_id);
CREATE INDEX IF NOT EXISTS print_log_printer ON print_log (printer, at_ms DESC, job_id);
-- `types` is the print's types between spaces (" kitchen reprint "), `words` what a search looks through.
-- Both are null on a print written by a hub from before them, until the log fills them (`restamp`).
ALTER TABLE print_log ADD COLUMN IF NOT EXISTS types TEXT;
ALTER TABLE print_log ADD COLUMN IF NOT EXISTS words TEXT;

-- Devices that take pushes (pos.push.devices)
CREATE TABLE IF NOT EXISTS push_device (
    token      TEXT PRIMARY KEY,
    device     TEXT NOT NULL,
    platform   TEXT NOT NULL,
    kind       TEXT NOT NULL,
    extension  TEXT NOT NULL DEFAULT '',
    env        TEXT,
    seen_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Call recordings (pos.phones.recordings)
CREATE TABLE IF NOT EXISTS call_recording (
    call_id     TEXT PRIMARY KEY,
    started_ms  BIGINT NOT NULL,
    number      TEXT NOT NULL DEFAULT '',
    direction   TEXT NOT NULL DEFAULT 'in',
    extension   TEXT NOT NULL DEFAULT '',
    dialed      TEXT NOT NULL DEFAULT '',
    path        TEXT NOT NULL DEFAULT '',
    size        BIGINT NOT NULL DEFAULT 0,
    stereo_path TEXT NOT NULL DEFAULT '',
    stereo_size BIGINT NOT NULL DEFAULT 0,
    seconds     INTEGER,
    measured    BIGINT NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS call_recording_number ON call_recording (number, started_ms);
CREATE TABLE IF NOT EXISTS call_recording_cursor (
    one   BOOLEAN PRIMARY KEY DEFAULT TRUE CHECK (one),
    since BIGINT NOT NULL
);

-- Online orders as they arrived (pos.online.inbox)
CREATE TABLE IF NOT EXISTS online_order (
    seq        BIGSERIAL PRIMARY KEY,
    source     TEXT NOT NULL,
    ext_id     TEXT NOT NULL,
    fetched_ms BIGINT NOT NULL,
    raw        JSONB,
    kind       TEXT NOT NULL DEFAULT '',
    state      TEXT NOT NULL DEFAULT 'new',
    order_id   TEXT,
    said       TEXT NOT NULL DEFAULT '',
    tries      INTEGER NOT NULL DEFAULT 0,
    settled_ms BIGINT,
    via        TEXT NOT NULL DEFAULT 'poll',
    account    TEXT NOT NULL DEFAULT '',
    UNIQUE (source, ext_id)
);
CREATE INDEX IF NOT EXISTS online_order_fetched ON online_order (fetched_ms);
-- A hub that wrote orders down before they could also be pushed has the table without `via`; one from
-- before a restaurant could have several accounts, without `account`.
ALTER TABLE online_order ADD COLUMN IF NOT EXISTS via TEXT NOT NULL DEFAULT 'poll';
ALTER TABLE online_order ADD COLUMN IF NOT EXISTS account TEXT NOT NULL DEFAULT '';

-- Texts (pos.texts)
CREATE TABLE IF NOT EXISTS text_message (
    seq        BIGSERIAL PRIMARY KEY,
    text_id    TEXT NOT NULL UNIQUE,
    sid        TEXT UNIQUE,
    phone      TEXT NOT NULL,
    inbound    BOOLEAN NOT NULL,
    body       TEXT NOT NULL DEFAULT '',
    at_ms      BIGINT NOT NULL,
    state      TEXT NOT NULL,
    channel    TEXT NOT NULL DEFAULT 'sms',
    pictures   JSONB NOT NULL DEFAULT '[]',
    pictures_n INT NOT NULL DEFAULT 0,
    code       INT,
    said       TEXT NOT NULL DEFAULT '',
    kind       TEXT NOT NULL DEFAULT '',
    order_id   TEXT NOT NULL DEFAULT '',
    by_id      TEXT NOT NULL DEFAULT '',
    by_name    TEXT NOT NULL DEFAULT '',
    device     TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS text_message_phone ON text_message (phone, at_ms);
CREATE TABLE IF NOT EXISTS text_thread (
    phone      TEXT PRIMARY KEY,
    name       TEXT NOT NULL DEFAULT '',
    read_seq   BIGINT NOT NULL DEFAULT 0,
    read_by    TEXT NOT NULL DEFAULT '',
    stopped_ms BIGINT
);
CREATE TABLE IF NOT EXISTS text_picture (
    sid   TEXT NOT NULL,
    n     INT NOT NULL,
    kind  TEXT NOT NULL DEFAULT '',
    data  BYTEA NOT NULL,
    at_ms BIGINT NOT NULL,
    PRIMARY KEY (sid, n)
);

-- How often each map service was asked (pos.addresses)
CREATE TABLE IF NOT EXISTS map_asked (
    service    TEXT NOT NULL,
    month      TEXT NOT NULL,
    asked      BIGINT NOT NULL DEFAULT 0,
    PRIMARY KEY (service, month)
);
"""
