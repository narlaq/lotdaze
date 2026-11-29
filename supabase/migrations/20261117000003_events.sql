-- =============================================================================
-- 003_events.sql
-- Events (Lot Days, Ride Outs, Shows, Hang Outs ...), hosted by a rider OR an
-- org. Exact location lives in its own table so it can be hidden until a
-- reveal time. Invites, RSVPs, check-ins, and host updates hang off event.
-- =============================================================================

-- Admin-extensible lookup (not an enum on purpose): the scene invents event kinds.
CREATE TABLE "public"."event_type"
(
    "event_type_id"     SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY
    , "code"            TEXT NOT NULL UNIQUE
    , "name"            TEXT NOT NULL
    , "is_moving"       BOOLEAN NOT NULL DEFAULT FALSE  -- ride outs: start point + route, not one spot
    , "sort_order"      SMALLINT NOT NULL DEFAULT 100
);
INSERT INTO "public"."event_type"
(
    "code"
    , "name"
    , "is_moving"
    , "sort_order"
)
VALUES
    ('LOT_DAY',    'Lot Day',        FALSE, 10)
    , ('RIDE_OUT',   'Ride Out',       TRUE,  20)
    , ('SHOW',       'Show',           FALSE, 30)
    , ('HANG_OUT',   'Hang Out',       FALSE, 40)
    , ('BIKE_NIGHT', 'Bike Night',     FALSE, 50)
    , ('TRACK_DAY',  'Track Day',      FALSE, 60)
    , ('WRENCH',     'Wrench Session', FALSE, 70)
    , ('CHARITY',    'Charity Ride',   TRUE,  80);

-- -----------------------------------------------------------------------------
-- Spots: saved places a rider or org reuses ("the usual lot"). Private to the
-- owner — sharing a spot happens only by attaching it to an event.
-- -----------------------------------------------------------------------------
CREATE TABLE "public"."spot"
(
    "spot_id"           UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "owner_rider_id"  UUID REFERENCES "public"."rider" ON DELETE CASCADE
    , "owner_org_id"    UUID REFERENCES "public"."org"   ON DELETE CASCADE
    , "name"            TEXT NOT NULL
    , "spot_kind"       TEXT NOT NULL DEFAULT 'lot'
                        CHECK ("spot_kind" IN ('lot', 'shop', 'track', 'venue', 'meet_point', 'other'))
    , "address"         TEXT
    , "latitude"        NUMERIC(9, 6) CHECK ("latitude"  BETWEEN -90  AND 90)
    , "longitude"       NUMERIC(9, 6) CHECK ("longitude" BETWEEN -180 AND 180)
    , "notes"           TEXT                        -- 'owner OK'd Sundays, stay off the grass'
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "updated_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK (NUM_NONNULLS("owner_rider_id", "owner_org_id") = 1)
);
CREATE TRIGGER "tr_spot_touch" BEFORE UPDATE ON "public"."spot"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_touch_updated_at"();

-- -----------------------------------------------------------------------------
-- Event
-- -----------------------------------------------------------------------------
CREATE TABLE "public"."event"
(
    "event_id"                  UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "event_type_id"           SMALLINT NOT NULL REFERENCES "public"."event_type"
    , "host_rider_id"           UUID REFERENCES "public"."rider"     -- exactly one of these two
    , "host_org_id"             UUID REFERENCES "public"."org"
    , "title"                   TEXT NOT NULL CHECK (LENGTH("title") BETWEEN 3 AND 120)
    , "description"             TEXT CHECK (LENGTH("description") <= 4000)
    , "house_rules"             TEXT                -- 'respect the lot, no street stunts on the way out'
    , "general_area"            TEXT NOT NULL       -- always visible: 'Portage, MI'
    , "starts_at"               TIMESTAMPTZ NOT NULL
    , "ends_at"                 TIMESTAMPTZ
    , "visibility"              "public"."event_visibility" NOT NULL DEFAULT 'friends'
    , "location_reveal_at"      TIMESTAMPTZ         -- NULL = exact spot visible to anyone who can see the event
    , "location_requires_rsvp"  BOOLEAN NOT NULL DEFAULT FALSE  -- true = only riders who RSVP'd going/maybe get the spot
    , "status"                  "public"."event_status" NOT NULL DEFAULT 'scheduled'
    , "capacity"                SMALLINT CHECK ("capacity" > 0)
    , "rsvp_closes_at"          TIMESTAMPTZ
    , "cover_url"               TEXT
    , "created_by"              UUID NOT NULL REFERENCES "public"."rider"
    , "created_at"              TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "updated_at"              TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK (NUM_NONNULLS("host_rider_id", "host_org_id") = 1)
    , CHECK ("ends_at" IS NULL OR "ends_at" > "starts_at")
    , CHECK ("location_reveal_at" IS NULL OR "location_reveal_at" <= "starts_at")
    -- 'org' visibility only makes sense when an org is hosting
    , CHECK ("visibility" <> 'org' OR "host_org_id" IS NOT NULL)
);
CREATE INDEX "ix_event_starts"     ON "public"."event" ("starts_at");
CREATE INDEX "ix_event_host_rider" ON "public"."event" ("host_rider_id") WHERE "host_rider_id" IS NOT NULL;
CREATE INDEX "ix_event_host_org"   ON "public"."event" ("host_org_id")   WHERE "host_org_id"   IS NOT NULL;
CREATE TRIGGER "tr_event_touch" BEFORE UPDATE ON "public"."event"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_touch_updated_at"();
CREATE TRIGGER "tr_event_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."event"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('event_id');

-- Exact location, 1:1 with event. Separate table = separate access rule
-- (see fn_can_see_location in 004). For ride outs this is the meet-up point.
CREATE TABLE "public"."event_location"
(
    "event_id"          UUID PRIMARY KEY REFERENCES "public"."event" ON DELETE CASCADE
    , "spot_id"         UUID REFERENCES "public"."spot" ON DELETE SET NULL
    , "place_name"      TEXT NOT NULL
    , "address"         TEXT
    , "latitude"        NUMERIC(9, 6) CHECK ("latitude"  BETWEEN -90  AND 90)
    , "longitude"       NUMERIC(9, 6) CHECK ("longitude" BETWEEN -180 AND 180)
    , "meet_notes"      TEXT                        -- 'back corner by the loading docks'
    , "route_url"       TEXT                        -- ride outs: link to a route
    , "updated_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE TRIGGER "tr_event_location_touch" BEFORE UPDATE ON "public"."event_location"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_touch_updated_at"();
CREATE TRIGGER "tr_event_location_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."event_location"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('event_id');

-- Invites: to a single rider, or to a whole org (= every active member).
CREATE TABLE "public"."event_invite"
(
    "event_invite_id"     UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "event_id"          UUID NOT NULL REFERENCES "public"."event" ON DELETE CASCADE
    , "invited_rider_id"  UUID REFERENCES "public"."rider" ON DELETE CASCADE
    , "invited_org_id"    UUID REFERENCES "public"."org"   ON DELETE CASCADE
    , "invited_by"        UUID NOT NULL REFERENCES "public"."rider"
    , "status"            "public"."invite_status" NOT NULL DEFAULT 'sent'
    , "created_at"        TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK (NUM_NONNULLS("invited_rider_id", "invited_org_id") = 1)
);
CREATE UNIQUE INDEX "ux_event_invite_rider" ON "public"."event_invite" ("event_id", "invited_rider_id") WHERE "invited_rider_id" IS NOT NULL;
CREATE UNIQUE INDEX "ux_event_invite_org"   ON "public"."event_invite" ("event_id", "invited_org_id")   WHERE "invited_org_id"   IS NOT NULL;
CREATE INDEX "ix_event_invite_rider" ON "public"."event_invite" ("invited_rider_id") WHERE "invited_rider_id" IS NOT NULL;

-- RSVP: one current answer per rider per event; history via the audit trigger.
CREATE TABLE "public"."event_rsvp"
(
    "event_rsvp_id"     UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "event_id"        UUID NOT NULL REFERENCES "public"."event" ON DELETE CASCADE
    , "rider_id"        UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "response"        "public"."rsvp_response" NOT NULL
    , "bike_id"         UUID REFERENCES "public"."bike" ON DELETE SET NULL  -- 'bringing the 636'
    , "plus_ones"       SMALLINT NOT NULL DEFAULT 0 CHECK ("plus_ones" BETWEEN 0 AND 10)
    , "note"            TEXT CHECK (LENGTH("note") <= 280)
    , "responded_at"    TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , UNIQUE ("event_id", "rider_id")
);
CREATE INDEX "ix_event_rsvp_rider" ON "public"."event_rsvp" ("rider_id");
CREATE TRIGGER "tr_event_rsvp_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."event_rsvp"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('event_rsvp_id');

-- Who actually showed up.
CREATE TABLE "public"."event_checkin"
(
    "event_id"          UUID NOT NULL REFERENCES "public"."event" ON DELETE CASCADE
    , "rider_id"        UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "checked_in_at"   TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , PRIMARY KEY ("event_id", "rider_id")
);

-- Host posts: 'lot changed', 'running 30 late', 'rain — moving to Sunday'.
-- Subscribe to this table with Supabase Realtime for live updates.
CREATE TABLE "public"."event_update"
(
    "event_update_id"   UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "event_id"        UUID NOT NULL REFERENCES "public"."event" ON DELETE CASCADE
    , "posted_by"       UUID NOT NULL REFERENCES "public"."rider"
    , "update_kind"     TEXT NOT NULL DEFAULT 'info'
                        CHECK ("update_kind" IN ('info', 'time_change', 'location_change', 'canceled', 'heads_up'))
    , "body"            TEXT NOT NULL CHECK (LENGTH("body") BETWEEN 1 AND 1000)
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX "ix_event_update_event" ON "public"."event_update" ("event_id", "created_at" DESC);
