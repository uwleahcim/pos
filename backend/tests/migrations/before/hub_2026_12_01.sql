-- The hub's database as the last build before the migrations made it (main at bb54c7d, 2026-12-01): every
-- store's own CREATE TABLE and ALTER TABLE, run by a hub that started on an empty database.
--
-- Written by `pg_dump --schema-only --no-owner --no-privileges --no-comments` (PostgreSQL 16), with the
-- session's settings taken out and no schema named, so that it loads into whichever schema a test works in.
-- It is what migration 1 must leave untouched on a hub that is updated, and must make on a new one
-- (test_baseline.py). It is never edited: a hub from before the migrations does not change any more.

CREATE TYPE allergen_level AS ENUM (
    'contains',
    'may_contain',
    'free'
);

CREATE TYPE avail_status AS ENUM (
    'available',
    'sold_out',
    'hidden'
);

CREATE TYPE ingredient_kind AS ENUM (
    'stock',
    'prep'
);

CREATE TYPE owner_kind AS ENUM (
    'item',
    'variant',
    'ingredient',
    'category'
);

CREATE TABLE allergen (
    code text NOT NULL,
    names jsonb NOT NULL,
    is_major boolean DEFAULT false NOT NULL,
    sort integer DEFAULT 0 NOT NULL
);

CREATE TABLE audit_log (
    id bigint NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL,
    actor text,
    table_name text NOT NULL,
    row_id text NOT NULL,
    action text NOT NULL,
    before jsonb,
    after jsonb
);

ALTER TABLE audit_log ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME audit_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE availability_state (
    target_id uuid NOT NULL,
    status avail_status NOT NULL,
    until timestamp with time zone,
    reason text,
    set_by text,
    set_at timestamp with time zone DEFAULT now() NOT NULL,
    remaining integer,
    total integer
);

CREATE TABLE call_recording (
    call_id text NOT NULL,
    started_ms bigint NOT NULL,
    number text DEFAULT ''::text NOT NULL,
    direction text DEFAULT 'in'::text NOT NULL,
    extension text DEFAULT ''::text NOT NULL,
    dialed text DEFAULT ''::text NOT NULL,
    path text DEFAULT ''::text NOT NULL,
    size bigint DEFAULT 0 NOT NULL,
    stereo_path text DEFAULT ''::text NOT NULL,
    stereo_size bigint DEFAULT 0 NOT NULL,
    seconds integer,
    measured bigint DEFAULT 0 NOT NULL
);

CREATE TABLE call_recording_cursor (
    one boolean DEFAULT true NOT NULL,
    since bigint NOT NULL,
    CONSTRAINT call_recording_cursor_one_check CHECK (one)
);

CREATE TABLE category (
    id uuid NOT NULL,
    parent_id uuid,
    code text NOT NULL,
    names jsonb NOT NULL,
    tax_class text,
    station_id uuid,
    prep_minutes integer,
    sort integer DEFAULT 0 NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE check_guest (
    source text NOT NULL,
    source_id text NOT NULL,
    order_id text NOT NULL,
    phone text NOT NULL,
    name text DEFAULT ''::text NOT NULL,
    at_ms bigint NOT NULL,
    pays boolean DEFAULT false NOT NULL,
    pays_by text DEFAULT ''::text NOT NULL
);

CREATE TABLE clock_log (
    seq bigint NOT NULL,
    entry_id text NOT NULL,
    shift_id text NOT NULL,
    staff_id text NOT NULL,
    action text NOT NULL,
    at_ms bigint NOT NULL,
    by_id text DEFAULT ''::text NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    device text DEFAULT ''::text NOT NULL,
    reason text DEFAULT ''::text NOT NULL,
    before jsonb,
    after jsonb
);

CREATE SEQUENCE clock_log_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE clock_log_seq_seq OWNED BY clock_log.seq;

CREATE TABLE clock_shift (
    shift_id text NOT NULL,
    staff_id text NOT NULL,
    name text DEFAULT ''::text NOT NULL,
    role text DEFAULT ''::text NOT NULL,
    in_ms bigint NOT NULL,
    out_ms bigint,
    breaks jsonb DEFAULT '[]'::jsonb NOT NULL,
    closed_by text DEFAULT ''::text NOT NULL,
    edited boolean DEFAULT false NOT NULL,
    removed boolean DEFAULT false NOT NULL
);

CREATE TABLE customer_note (
    phone text NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    updated_by text DEFAULT ''::text NOT NULL,
    updated_ms bigint DEFAULT 0 NOT NULL
);

CREATE TABLE guest_tag (
    phone text NOT NULL,
    tags jsonb DEFAULT '[]'::jsonb NOT NULL,
    updated_by text DEFAULT ''::text NOT NULL,
    updated_ms bigint DEFAULT 0 NOT NULL,
    name text DEFAULT ''::text NOT NULL
);

CREATE TABLE held_ticket (
    order_id text NOT NULL,
    start_ms bigint NOT NULL,
    parts jsonb NOT NULL
);

CREATE TABLE hub_key (
    name text NOT NULL,
    sealed bytea,
    ending text DEFAULT ''::text NOT NULL,
    shown jsonb DEFAULT '{}'::jsonb NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    at_ms bigint DEFAULT 0 NOT NULL
);

CREATE TABLE ingredient (
    id uuid NOT NULL,
    code text NOT NULL,
    names jsonb NOT NULL,
    kind ingredient_kind NOT NULL,
    category text,
    base_unit text NOT NULL,
    each_grams numeric(10,3),
    grams_per_ml numeric(10,4),
    yield_pct numeric(5,2) DEFAULT 100 NOT NULL,
    cost_per_base_unit numeric(12,6) DEFAULT 0 NOT NULL,
    dietary_tags text[] DEFAULT '{}'::text[] NOT NULL,
    allergens_reviewed_at timestamp with time zone,
    track_stock boolean DEFAULT true NOT NULL,
    critical boolean DEFAULT false NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE ingredient_allergen (
    ingredient_id uuid NOT NULL,
    allergen_code text NOT NULL,
    level allergen_level NOT NULL,
    verified boolean DEFAULT false NOT NULL,
    source text,
    CONSTRAINT ingredient_allergen_level_check CHECK ((level <> 'free'::allergen_level))
);

CREATE TABLE item (
    id uuid NOT NULL,
    code text NOT NULL,
    category_id uuid NOT NULL,
    kind text DEFAULT 'standard'::text NOT NULL,
    names jsonb NOT NULL,
    aliases text[] DEFAULT '{}'::text[] NOT NULL,
    description jsonb DEFAULT '{}'::jsonb NOT NULL,
    tax_class text,
    station_id uuid,
    prep_minutes integer,
    tags text[] DEFAULT '{}'::text[] NOT NULL,
    attrs jsonb DEFAULT '{}'::jsonb NOT NULL,
    active boolean DEFAULT true NOT NULL,
    sort integer DEFAULT 0 NOT NULL,
    CONSTRAINT item_kind_check CHECK ((kind = ANY (ARRAY['standard'::text, 'combo'::text])))
);

CREATE TABLE item_allergen_override (
    id uuid NOT NULL,
    owner_kind owner_kind NOT NULL,
    owner_id uuid NOT NULL,
    allergen_code text NOT NULL,
    level allergen_level NOT NULL,
    reason text NOT NULL,
    set_by text,
    set_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT item_allergen_override_owner_kind_check CHECK ((owner_kind = ANY (ARRAY['item'::owner_kind, 'variant'::owner_kind])))
);

CREATE TABLE item_variant (
    id uuid NOT NULL,
    item_id uuid NOT NULL,
    code text NOT NULL,
    names jsonb NOT NULL,
    base_price numeric(10,2) NOT NULL,
    recipe_scale numeric(8,4) DEFAULT 1 NOT NULL,
    component_overrides jsonb DEFAULT '[]'::jsonb NOT NULL,
    plu text,
    sort integer DEFAULT 0 NOT NULL,
    active boolean DEFAULT true NOT NULL,
    cost numeric(10,2)
);

CREATE TABLE manager_log (
    seq bigint NOT NULL,
    entry_id text NOT NULL,
    subject text NOT NULL,
    text text NOT NULL,
    by_id text DEFAULT ''::text NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    at_ms bigint NOT NULL,
    device text DEFAULT ''::text NOT NULL,
    struck_ms bigint,
    struck_by text DEFAULT ''::text NOT NULL
);

CREATE SEQUENCE manager_log_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE manager_log_seq_seq OWNED BY manager_log.seq;

CREATE TABLE map_asked (
    service text NOT NULL,
    month text NOT NULL,
    asked bigint DEFAULT 0 NOT NULL
);

CREATE TABLE menu (
    id uuid NOT NULL,
    code text NOT NULL,
    names jsonb NOT NULL,
    channels text[] NOT NULL,
    schedule jsonb DEFAULT '{}'::jsonb NOT NULL,
    priority integer DEFAULT 0 NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE menu_entry (
    id uuid NOT NULL,
    menu_id uuid NOT NULL,
    section_id uuid NOT NULL,
    item_id uuid NOT NULL,
    code text NOT NULL,
    number text,
    variant_ids uuid[],
    price_overrides jsonb DEFAULT '{}'::jsonb NOT NULL,
    availability jsonb DEFAULT '{}'::jsonb NOT NULL,
    visible boolean DEFAULT true NOT NULL,
    featured boolean DEFAULT false NOT NULL,
    display jsonb DEFAULT '{}'::jsonb NOT NULL,
    sort integer DEFAULT 0 NOT NULL
);

CREATE TABLE menu_section (
    id uuid NOT NULL,
    menu_id uuid NOT NULL,
    parent_id uuid,
    code text NOT NULL,
    names jsonb NOT NULL,
    display jsonb DEFAULT '{}'::jsonb NOT NULL,
    sort integer DEFAULT 0 NOT NULL
);

CREATE TABLE modifier_attachment (
    id uuid NOT NULL,
    owner_kind owner_kind NOT NULL,
    owner_id uuid NOT NULL,
    group_id uuid NOT NULL,
    overrides jsonb DEFAULT '{}'::jsonb NOT NULL,
    excluded boolean DEFAULT false NOT NULL,
    sort integer DEFAULT 0 NOT NULL,
    CONSTRAINT modifier_attachment_owner_kind_check CHECK ((owner_kind = ANY (ARRAY['item'::owner_kind, 'category'::owner_kind])))
);

CREATE TABLE modifier_group (
    id uuid NOT NULL,
    code text NOT NULL,
    names jsonb NOT NULL,
    min_select integer DEFAULT 0 NOT NULL,
    max_select integer,
    free_count integer DEFAULT 0 NOT NULL,
    allow_quantity boolean DEFAULT false NOT NULL,
    allow_duplicates boolean DEFAULT false NOT NULL,
    display text DEFAULT 'inline'::text NOT NULL,
    sort integer DEFAULT 0 NOT NULL,
    source_category_id uuid,
    hidden_station_ids uuid[],
    word_factors jsonb
);

CREATE TABLE modifier_option (
    id uuid NOT NULL,
    group_id uuid NOT NULL,
    code text NOT NULL,
    names jsonb NOT NULL,
    kitchen_label text,
    price_mode text DEFAULT 'delta'::text NOT NULL,
    price numeric(10,2) DEFAULT 0 NOT NULL,
    is_default boolean DEFAULT false NOT NULL,
    max_qty integer,
    effects jsonb DEFAULT '[]'::jsonb NOT NULL,
    linked_variant_id uuid,
    child_group_ids uuid[] DEFAULT '{}'::uuid[] NOT NULL,
    station_id uuid,
    routes_to_id uuid,
    sort integer DEFAULT 0 NOT NULL,
    active boolean DEFAULT true NOT NULL,
    CONSTRAINT modifier_option_price_mode_check CHECK ((price_mode = ANY (ARRAY['delta'::text, 'absolute'::text, 'free'::text, 'linked'::text])))
);

CREATE TABLE online_order (
    seq bigint NOT NULL,
    source text NOT NULL,
    ext_id text NOT NULL,
    fetched_ms bigint NOT NULL,
    raw jsonb,
    kind text DEFAULT ''::text NOT NULL,
    state text DEFAULT 'new'::text NOT NULL,
    order_id text,
    said text DEFAULT ''::text NOT NULL,
    tries integer DEFAULT 0 NOT NULL,
    settled_ms bigint,
    via text DEFAULT 'poll'::text NOT NULL,
    account text DEFAULT ''::text NOT NULL
);

CREATE SEQUENCE online_order_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE online_order_seq_seq OWNED BY online_order.seq;

CREATE TABLE ops (
    seq bigint NOT NULL,
    op_id text NOT NULL,
    order_id text NOT NULL,
    hlc_wall bigint NOT NULL,
    hlc_counter integer NOT NULL,
    hlc_node text NOT NULL,
    device text NOT NULL,
    kind text NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    received_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE option_word (
    code text NOT NULL,
    factor numeric(6,3) NOT NULL,
    CONSTRAINT option_word_code_check CHECK ((code = ANY (ARRAY['extra'::text, 'side'::text, 'light'::text]))),
    CONSTRAINT option_word_factor_check CHECK ((factor >= (0)::numeric))
);

CREATE TABLE orders (
    order_id text NOT NULL,
    status text NOT NULL,
    first_ms bigint,
    last_ms bigint,
    version bigint NOT NULL,
    tip text NOT NULL,
    phone text DEFAULT ''::text NOT NULL,
    promised_ms bigint
);

CREATE TABLE point_change (
    seq bigint NOT NULL,
    change_id text NOT NULL,
    phone text NOT NULL,
    points integer NOT NULL,
    reason text NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    by_id text DEFAULT ''::text NOT NULL,
    at_ms bigint NOT NULL
);

CREATE SEQUENCE point_change_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE point_change_seq_seq OWNED BY point_change.seq;

CREATE TABLE print_log (
    job_id text NOT NULL,
    at_ms bigint NOT NULL,
    printer text NOT NULL,
    trouble boolean NOT NULL,
    entry jsonb NOT NULL,
    script jsonb NOT NULL,
    types text,
    words text
);

CREATE TABLE push_device (
    token text NOT NULL,
    device text NOT NULL,
    platform text NOT NULL,
    kind text NOT NULL,
    extension text DEFAULT ''::text NOT NULL,
    env text,
    seen_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE recipe (
    id uuid NOT NULL,
    owner_kind owner_kind NOT NULL,
    owner_id uuid NOT NULL,
    version integer NOT NULL,
    yield_qty numeric(12,3) DEFAULT 1 NOT NULL,
    yield_unit text,
    notes text,
    is_current boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by text
);

CREATE TABLE recipe_component (
    id uuid NOT NULL,
    recipe_id uuid NOT NULL,
    code text NOT NULL,
    component_kind text DEFAULT 'ingredient'::text NOT NULL,
    ingredient_id uuid,
    variant_id uuid,
    qty numeric(12,4) NOT NULL,
    unit text NOT NULL,
    role text,
    optional boolean DEFAULT false NOT NULL,
    scales boolean DEFAULT true NOT NULL,
    defaults jsonb DEFAULT '{}'::jsonb NOT NULL,
    locked boolean DEFAULT false NOT NULL,
    sort integer DEFAULT 0 NOT NULL,
    CONSTRAINT recipe_component_component_kind_check CHECK ((component_kind = ANY (ARRAY['ingredient'::text, 'variant'::text])))
);

CREATE TABLE reservation (
    seq bigint NOT NULL,
    booking_id text NOT NULL,
    name text DEFAULT ''::text NOT NULL,
    size integer NOT NULL,
    at_ms bigint NOT NULL,
    phone text DEFAULT ''::text NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    table_id text DEFAULT ''::text NOT NULL,
    table_label text DEFAULT ''::text NOT NULL,
    made_ms bigint NOT NULL,
    by_id text DEFAULT ''::text NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    arrived_ms bigint,
    seated_ms bigint,
    seated_table text DEFAULT ''::text NOT NULL,
    seated_label text DEFAULT ''::text NOT NULL,
    order_id text DEFAULT ''::text NOT NULL,
    ended_ms bigint,
    ended_why text DEFAULT ''::text NOT NULL,
    ended_by text DEFAULT ''::text NOT NULL
);

CREATE SEQUENCE reservation_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE reservation_seq_seq OWNED BY reservation.seq;

CREATE TABLE setting (
    key text NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE shift_note (
    note_id text NOT NULL,
    text text NOT NULL,
    by_id text DEFAULT ''::text NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    at_ms bigint NOT NULL,
    until_ms bigint,
    edited_ms bigint,
    edited_by text DEFAULT ''::text NOT NULL,
    removed_ms bigint,
    removed_by text DEFAULT ''::text NOT NULL
);

CREATE TABLE shift_note_seen (
    note_id text NOT NULL,
    staff_id text NOT NULL,
    at_ms bigint NOT NULL
);

CREATE TABLE staff_face (
    sample_id text NOT NULL,
    staff_id text NOT NULL,
    model text NOT NULL,
    vector bytea NOT NULL,
    device text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE staff_member (
    staff_id text NOT NULL,
    seq bigint NOT NULL,
    name text NOT NULL,
    role text NOT NULL,
    pin_salt text DEFAULT ''::text NOT NULL,
    pin_hash text DEFAULT ''::text NOT NULL,
    removed boolean DEFAULT false NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    at_ms bigint DEFAULT 0 NOT NULL,
    pin_from text DEFAULT 'app'::text NOT NULL,
    pin_by text DEFAULT ''::text NOT NULL,
    pin_at_ms bigint DEFAULT 0 NOT NULL
);

CREATE SEQUENCE staff_member_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE staff_member_seq_seq OWNED BY staff_member.seq;

CREATE TABLE staff_preference (
    staff_id text NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE staff_tag (
    staff_id text NOT NULL,
    uid text NOT NULL,
    device text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE station (
    id uuid NOT NULL,
    code text NOT NULL,
    names jsonb NOT NULL,
    printers text[] DEFAULT '{}'::text[] NOT NULL,
    cross_contact text[] DEFAULT '{}'::text[] NOT NULL
);

CREATE TABLE text_message (
    seq bigint NOT NULL,
    text_id text NOT NULL,
    sid text,
    phone text NOT NULL,
    inbound boolean NOT NULL,
    body text DEFAULT ''::text NOT NULL,
    at_ms bigint NOT NULL,
    state text NOT NULL,
    channel text DEFAULT 'sms'::text NOT NULL,
    pictures jsonb DEFAULT '[]'::jsonb NOT NULL,
    pictures_n integer DEFAULT 0 NOT NULL,
    code integer,
    said text DEFAULT ''::text NOT NULL,
    kind text DEFAULT ''::text NOT NULL,
    order_id text DEFAULT ''::text NOT NULL,
    by_id text DEFAULT ''::text NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    device text DEFAULT ''::text NOT NULL
);

CREATE SEQUENCE text_message_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE text_message_seq_seq OWNED BY text_message.seq;

CREATE TABLE text_picture (
    sid text NOT NULL,
    n integer NOT NULL,
    kind text DEFAULT ''::text NOT NULL,
    data bytea NOT NULL,
    at_ms bigint NOT NULL
);

CREATE TABLE text_thread (
    phone text NOT NULL,
    name text DEFAULT ''::text NOT NULL,
    read_seq bigint DEFAULT 0 NOT NULL,
    read_by text DEFAULT ''::text NOT NULL,
    stopped_ms bigint
);

CREATE TABLE unit (
    code text NOT NULL,
    dimension text NOT NULL,
    to_base numeric(14,6) NOT NULL,
    CONSTRAINT unit_dimension_check CHECK ((dimension = ANY (ARRAY['mass'::text, 'volume'::text, 'count'::text])))
);

CREATE TABLE waitlist_party (
    seq bigint NOT NULL,
    party_id text NOT NULL,
    name text DEFAULT ''::text NOT NULL,
    size integer NOT NULL,
    phone text DEFAULT ''::text NOT NULL,
    quoted_min integer,
    note text DEFAULT ''::text NOT NULL,
    at_ms bigint NOT NULL,
    by_id text DEFAULT ''::text NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    called_ms bigint,
    seated_ms bigint,
    table_id text DEFAULT ''::text NOT NULL,
    table_label text DEFAULT ''::text NOT NULL,
    order_id text DEFAULT ''::text NOT NULL,
    left_ms bigint,
    left_why text DEFAULT ''::text NOT NULL,
    ended_by text DEFAULT ''::text NOT NULL
);

CREATE SEQUENCE waitlist_party_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE waitlist_party_seq_seq OWNED BY waitlist_party.seq;

CREATE TABLE waste_entry (
    seq bigint NOT NULL,
    entry_id text NOT NULL,
    at_ms bigint NOT NULL,
    name text NOT NULL,
    qty integer NOT NULL,
    reason text NOT NULL,
    item text,
    variant_id text,
    each text,
    note text DEFAULT ''::text NOT NULL,
    by_id text DEFAULT ''::text NOT NULL,
    by_name text DEFAULT ''::text NOT NULL,
    device text DEFAULT ''::text NOT NULL,
    struck_ms bigint,
    struck_by text DEFAULT ''::text NOT NULL
);

CREATE SEQUENCE waste_entry_seq_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

ALTER SEQUENCE waste_entry_seq_seq OWNED BY waste_entry.seq;

ALTER TABLE ONLY clock_log ALTER COLUMN seq SET DEFAULT nextval('clock_log_seq_seq'::regclass);

ALTER TABLE ONLY manager_log ALTER COLUMN seq SET DEFAULT nextval('manager_log_seq_seq'::regclass);

ALTER TABLE ONLY online_order ALTER COLUMN seq SET DEFAULT nextval('online_order_seq_seq'::regclass);

ALTER TABLE ONLY point_change ALTER COLUMN seq SET DEFAULT nextval('point_change_seq_seq'::regclass);

ALTER TABLE ONLY reservation ALTER COLUMN seq SET DEFAULT nextval('reservation_seq_seq'::regclass);

ALTER TABLE ONLY staff_member ALTER COLUMN seq SET DEFAULT nextval('staff_member_seq_seq'::regclass);

ALTER TABLE ONLY text_message ALTER COLUMN seq SET DEFAULT nextval('text_message_seq_seq'::regclass);

ALTER TABLE ONLY waitlist_party ALTER COLUMN seq SET DEFAULT nextval('waitlist_party_seq_seq'::regclass);

ALTER TABLE ONLY waste_entry ALTER COLUMN seq SET DEFAULT nextval('waste_entry_seq_seq'::regclass);

ALTER TABLE ONLY allergen
    ADD CONSTRAINT allergen_pkey PRIMARY KEY (code);

ALTER TABLE ONLY audit_log
    ADD CONSTRAINT audit_log_pkey PRIMARY KEY (id);

ALTER TABLE ONLY availability_state
    ADD CONSTRAINT availability_state_pkey PRIMARY KEY (target_id);

ALTER TABLE ONLY call_recording_cursor
    ADD CONSTRAINT call_recording_cursor_pkey PRIMARY KEY (one);

ALTER TABLE ONLY call_recording
    ADD CONSTRAINT call_recording_pkey PRIMARY KEY (call_id);

ALTER TABLE ONLY category
    ADD CONSTRAINT category_code_key UNIQUE (code);

ALTER TABLE ONLY category
    ADD CONSTRAINT category_pkey PRIMARY KEY (id);

ALTER TABLE ONLY check_guest
    ADD CONSTRAINT check_guest_pkey PRIMARY KEY (source, source_id);

ALTER TABLE ONLY clock_log
    ADD CONSTRAINT clock_log_entry_id_key UNIQUE (entry_id);

ALTER TABLE ONLY clock_log
    ADD CONSTRAINT clock_log_pkey PRIMARY KEY (seq);

ALTER TABLE ONLY clock_shift
    ADD CONSTRAINT clock_shift_pkey PRIMARY KEY (shift_id);

ALTER TABLE ONLY customer_note
    ADD CONSTRAINT customer_note_pkey PRIMARY KEY (phone);

ALTER TABLE ONLY guest_tag
    ADD CONSTRAINT guest_tag_pkey PRIMARY KEY (phone);

ALTER TABLE ONLY held_ticket
    ADD CONSTRAINT held_ticket_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY hub_key
    ADD CONSTRAINT hub_key_pkey PRIMARY KEY (name);

ALTER TABLE ONLY ingredient_allergen
    ADD CONSTRAINT ingredient_allergen_pkey PRIMARY KEY (ingredient_id, allergen_code);

ALTER TABLE ONLY ingredient
    ADD CONSTRAINT ingredient_code_key UNIQUE (code);

ALTER TABLE ONLY ingredient
    ADD CONSTRAINT ingredient_pkey PRIMARY KEY (id);

ALTER TABLE ONLY item_allergen_override
    ADD CONSTRAINT item_allergen_override_pkey PRIMARY KEY (id);

ALTER TABLE ONLY item
    ADD CONSTRAINT item_code_key UNIQUE (code);

ALTER TABLE ONLY item
    ADD CONSTRAINT item_pkey PRIMARY KEY (id);

ALTER TABLE ONLY item_variant
    ADD CONSTRAINT item_variant_item_id_code_key UNIQUE (item_id, code);

ALTER TABLE ONLY item_variant
    ADD CONSTRAINT item_variant_pkey PRIMARY KEY (id);

ALTER TABLE ONLY manager_log
    ADD CONSTRAINT manager_log_entry_id_key UNIQUE (entry_id);

ALTER TABLE ONLY manager_log
    ADD CONSTRAINT manager_log_pkey PRIMARY KEY (seq);

ALTER TABLE ONLY map_asked
    ADD CONSTRAINT map_asked_pkey PRIMARY KEY (service, month);

ALTER TABLE ONLY menu
    ADD CONSTRAINT menu_code_key UNIQUE (code);

ALTER TABLE ONLY menu_entry
    ADD CONSTRAINT menu_entry_menu_id_code_key UNIQUE (menu_id, code);

ALTER TABLE ONLY menu_entry
    ADD CONSTRAINT menu_entry_menu_id_number_key UNIQUE (menu_id, number) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY menu_entry
    ADD CONSTRAINT menu_entry_pkey PRIMARY KEY (id);

ALTER TABLE ONLY menu
    ADD CONSTRAINT menu_pkey PRIMARY KEY (id);

ALTER TABLE ONLY menu_section
    ADD CONSTRAINT menu_section_menu_id_code_key UNIQUE (menu_id, code);

ALTER TABLE ONLY menu_section
    ADD CONSTRAINT menu_section_pkey PRIMARY KEY (id);

ALTER TABLE ONLY modifier_attachment
    ADD CONSTRAINT modifier_attachment_owner_kind_owner_id_group_id_key UNIQUE (owner_kind, owner_id, group_id);

ALTER TABLE ONLY modifier_attachment
    ADD CONSTRAINT modifier_attachment_pkey PRIMARY KEY (id);

ALTER TABLE ONLY modifier_group
    ADD CONSTRAINT modifier_group_code_key UNIQUE (code);

ALTER TABLE ONLY modifier_group
    ADD CONSTRAINT modifier_group_pkey PRIMARY KEY (id);

ALTER TABLE ONLY modifier_option
    ADD CONSTRAINT modifier_option_group_id_code_key UNIQUE (group_id, code);

ALTER TABLE ONLY modifier_option
    ADD CONSTRAINT modifier_option_pkey PRIMARY KEY (id);

ALTER TABLE ONLY online_order
    ADD CONSTRAINT online_order_pkey PRIMARY KEY (seq);

ALTER TABLE ONLY online_order
    ADD CONSTRAINT online_order_source_ext_id_key UNIQUE (source, ext_id);

ALTER TABLE ONLY ops
    ADD CONSTRAINT ops_op_id_key UNIQUE (op_id);

ALTER TABLE ONLY ops
    ADD CONSTRAINT ops_pkey PRIMARY KEY (seq);

ALTER TABLE ONLY option_word
    ADD CONSTRAINT option_word_pkey PRIMARY KEY (code);

ALTER TABLE ONLY orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY point_change
    ADD CONSTRAINT point_change_change_id_key UNIQUE (change_id);

ALTER TABLE ONLY point_change
    ADD CONSTRAINT point_change_pkey PRIMARY KEY (seq);

ALTER TABLE ONLY print_log
    ADD CONSTRAINT print_log_pkey PRIMARY KEY (job_id);

ALTER TABLE ONLY push_device
    ADD CONSTRAINT push_device_pkey PRIMARY KEY (token);

ALTER TABLE ONLY recipe_component
    ADD CONSTRAINT recipe_component_pkey PRIMARY KEY (id);

ALTER TABLE ONLY recipe_component
    ADD CONSTRAINT recipe_component_recipe_id_code_key UNIQUE (recipe_id, code);

ALTER TABLE ONLY recipe
    ADD CONSTRAINT recipe_owner_kind_owner_id_version_key UNIQUE (owner_kind, owner_id, version);

ALTER TABLE ONLY recipe
    ADD CONSTRAINT recipe_pkey PRIMARY KEY (id);

ALTER TABLE ONLY reservation
    ADD CONSTRAINT reservation_pkey PRIMARY KEY (booking_id);

ALTER TABLE ONLY setting
    ADD CONSTRAINT setting_pkey PRIMARY KEY (key);

ALTER TABLE ONLY shift_note
    ADD CONSTRAINT shift_note_pkey PRIMARY KEY (note_id);

ALTER TABLE ONLY shift_note_seen
    ADD CONSTRAINT shift_note_seen_pkey PRIMARY KEY (note_id, staff_id);

ALTER TABLE ONLY staff_face
    ADD CONSTRAINT staff_face_pkey PRIMARY KEY (sample_id);

ALTER TABLE ONLY staff_member
    ADD CONSTRAINT staff_member_pkey PRIMARY KEY (staff_id);

ALTER TABLE ONLY staff_preference
    ADD CONSTRAINT staff_preference_pkey PRIMARY KEY (staff_id);

ALTER TABLE ONLY staff_tag
    ADD CONSTRAINT staff_tag_pkey PRIMARY KEY (staff_id);

ALTER TABLE ONLY staff_tag
    ADD CONSTRAINT staff_tag_uid_key UNIQUE (uid);

ALTER TABLE ONLY station
    ADD CONSTRAINT station_code_key UNIQUE (code);

ALTER TABLE ONLY station
    ADD CONSTRAINT station_pkey PRIMARY KEY (id);

ALTER TABLE ONLY text_message
    ADD CONSTRAINT text_message_pkey PRIMARY KEY (seq);

ALTER TABLE ONLY text_message
    ADD CONSTRAINT text_message_sid_key UNIQUE (sid);

ALTER TABLE ONLY text_message
    ADD CONSTRAINT text_message_text_id_key UNIQUE (text_id);

ALTER TABLE ONLY text_picture
    ADD CONSTRAINT text_picture_pkey PRIMARY KEY (sid, n);

ALTER TABLE ONLY text_thread
    ADD CONSTRAINT text_thread_pkey PRIMARY KEY (phone);

ALTER TABLE ONLY unit
    ADD CONSTRAINT unit_pkey PRIMARY KEY (code);

ALTER TABLE ONLY waitlist_party
    ADD CONSTRAINT waitlist_party_pkey PRIMARY KEY (party_id);

ALTER TABLE ONLY waste_entry
    ADD CONSTRAINT waste_entry_entry_id_key UNIQUE (entry_id);

ALTER TABLE ONLY waste_entry
    ADD CONSTRAINT waste_entry_pkey PRIMARY KEY (seq);

CREATE INDEX call_recording_number ON call_recording USING btree (number, started_ms);

CREATE INDEX check_guest_at ON check_guest USING btree (at_ms);

CREATE INDEX check_guest_order ON check_guest USING btree (order_id);

CREATE INDEX check_guest_phone ON check_guest USING btree (phone);

CREATE INDEX clock_log_shift ON clock_log USING btree (shift_id);

CREATE INDEX clock_shift_began ON clock_shift USING btree (in_ms);

CREATE UNIQUE INDEX clock_shift_open ON clock_shift USING btree (staff_id) WHERE ((out_ms IS NULL) AND (NOT removed));

CREATE INDEX held_ticket_start_ms ON held_ticket USING btree (start_ms);

CREATE INDEX manager_log_subject ON manager_log USING btree (subject);

CREATE INDEX online_order_fetched ON online_order USING btree (fetched_ms);

CREATE INDEX ops_order_id ON ops USING btree (order_id, seq);

CREATE INDEX orders_first_ms ON orders USING btree (first_ms);

CREATE INDEX orders_last_ms ON orders USING btree (last_ms);

CREATE INDEX orders_open ON orders USING btree (order_id) WHERE (status = 'open'::text);

CREATE INDEX orders_phone ON orders USING btree (phone, first_ms) WHERE (phone <> ''::text);

CREATE INDEX orders_promised_ms ON orders USING btree (promised_ms) WHERE (promised_ms IS NOT NULL);

CREATE INDEX point_change_at ON point_change USING btree (at_ms);

CREATE INDEX point_change_phone ON point_change USING btree (phone);

CREATE INDEX print_log_newest ON print_log USING btree (at_ms DESC, job_id);

CREATE INDEX print_log_printer ON print_log USING btree (printer, at_ms DESC, job_id);

CREATE INDEX recipe_component_ingredient ON recipe_component USING btree (ingredient_id);

CREATE INDEX recipe_component_variant ON recipe_component USING btree (variant_id);

CREATE UNIQUE INDEX recipe_current ON recipe USING btree (owner_kind, owner_id) WHERE is_current;

CREATE INDEX reservation_at ON reservation USING btree (at_ms);

CREATE INDEX shift_note_written ON shift_note USING btree (at_ms);

CREATE INDEX staff_face_staff ON staff_face USING btree (staff_id);

CREATE INDEX text_message_phone ON text_message USING btree (phone, at_ms);

CREATE INDEX waitlist_party_added ON waitlist_party USING btree (at_ms);

CREATE INDEX waste_entry_written ON waste_entry USING btree (at_ms);

ALTER TABLE ONLY category
    ADD CONSTRAINT category_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES category(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY category
    ADD CONSTRAINT category_station_id_fkey FOREIGN KEY (station_id) REFERENCES station(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY ingredient_allergen
    ADD CONSTRAINT ingredient_allergen_allergen_code_fkey FOREIGN KEY (allergen_code) REFERENCES allergen(code) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY ingredient_allergen
    ADD CONSTRAINT ingredient_allergen_ingredient_id_fkey FOREIGN KEY (ingredient_id) REFERENCES ingredient(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY ingredient
    ADD CONSTRAINT ingredient_base_unit_fkey FOREIGN KEY (base_unit) REFERENCES unit(code) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY item_allergen_override
    ADD CONSTRAINT item_allergen_override_allergen_code_fkey FOREIGN KEY (allergen_code) REFERENCES allergen(code) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY item
    ADD CONSTRAINT item_category_id_fkey FOREIGN KEY (category_id) REFERENCES category(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY item
    ADD CONSTRAINT item_station_id_fkey FOREIGN KEY (station_id) REFERENCES station(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY item_variant
    ADD CONSTRAINT item_variant_item_id_fkey FOREIGN KEY (item_id) REFERENCES item(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY menu_entry
    ADD CONSTRAINT menu_entry_item_id_fkey FOREIGN KEY (item_id) REFERENCES item(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY menu_entry
    ADD CONSTRAINT menu_entry_menu_id_fkey FOREIGN KEY (menu_id) REFERENCES menu(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY menu_entry
    ADD CONSTRAINT menu_entry_section_id_fkey FOREIGN KEY (section_id) REFERENCES menu_section(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY menu_section
    ADD CONSTRAINT menu_section_menu_id_fkey FOREIGN KEY (menu_id) REFERENCES menu(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY menu_section
    ADD CONSTRAINT menu_section_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES menu_section(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY modifier_attachment
    ADD CONSTRAINT modifier_attachment_group_id_fkey FOREIGN KEY (group_id) REFERENCES modifier_group(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY modifier_group
    ADD CONSTRAINT modifier_group_source_category_id_fkey FOREIGN KEY (source_category_id) REFERENCES category(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY modifier_option
    ADD CONSTRAINT modifier_option_group_id_fkey FOREIGN KEY (group_id) REFERENCES modifier_group(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY modifier_option
    ADD CONSTRAINT modifier_option_linked_variant_id_fkey FOREIGN KEY (linked_variant_id) REFERENCES item_variant(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY modifier_option
    ADD CONSTRAINT modifier_option_routes_to_id_fkey FOREIGN KEY (routes_to_id) REFERENCES station(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY modifier_option
    ADD CONSTRAINT modifier_option_station_id_fkey FOREIGN KEY (station_id) REFERENCES station(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY recipe_component
    ADD CONSTRAINT recipe_component_ingredient_id_fkey FOREIGN KEY (ingredient_id) REFERENCES ingredient(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY recipe_component
    ADD CONSTRAINT recipe_component_recipe_id_fkey FOREIGN KEY (recipe_id) REFERENCES recipe(id) ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY recipe_component
    ADD CONSTRAINT recipe_component_unit_fkey FOREIGN KEY (unit) REFERENCES unit(code) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY recipe_component
    ADD CONSTRAINT recipe_component_variant_id_fkey FOREIGN KEY (variant_id) REFERENCES item_variant(id) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY recipe
    ADD CONSTRAINT recipe_yield_unit_fkey FOREIGN KEY (yield_unit) REFERENCES unit(code) DEFERRABLE INITIALLY DEFERRED;
