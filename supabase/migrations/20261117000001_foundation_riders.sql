-- =============================================================================
-- 001_foundation_riders.sql
-- Extensions, shared enums, audit plumbing, and the rider layer:
-- rider / bike / riding style / connections (friends)
-- Target: PostgreSQL 15+ on Supabase
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS "pg_trgm";      -- fuzzy handle / name search
CREATE EXTENSION IF NOT EXISTS "citext";       -- case-insensitive handles

-- -----------------------------------------------------------------------------
-- Shared enums (system-controlled states only — human vocabulary such as
-- event kinds and riding styles lives in lookup tables)
-- -----------------------------------------------------------------------------
CREATE TYPE "public"."record_status"     AS ENUM ('active', 'suspended', 'deleted');
CREATE TYPE "public"."connection_status" AS ENUM ('pending', 'accepted', 'declined', 'blocked');
CREATE TYPE "public"."org_role"          AS ENUM ('owner', 'admin', 'member');
CREATE TYPE "public"."member_status"     AS ENUM ('requested', 'invited', 'active', 'left', 'removed', 'banned');
CREATE TYPE "public"."join_policy"       AS ENUM ('open', 'request', 'invite_only');
CREATE TYPE "public"."event_visibility"  AS ENUM ('public', 'friends', 'org', 'invite_only');
CREATE TYPE "public"."event_status"      AS ENUM ('draft', 'scheduled', 'live', 'completed', 'canceled', 'postponed');
CREATE TYPE "public"."rsvp_response"     AS ENUM ('going', 'maybe', 'not_going', 'waitlist');
CREATE TYPE "public"."invite_status"     AS ENUM ('sent', 'accepted', 'declined', 'revoked');

-- -----------------------------------------------------------------------------
-- updated_at maintenance
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION "public"."fn_touch_updated_at"()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW."updated_at" := NOW();
    RETURN NEW;
END $$;

-- -----------------------------------------------------------------------------
-- Generic audit log — attach fn_audit_row('<pk column>') to any table
-- -----------------------------------------------------------------------------
CREATE TABLE "public"."audit_log"
(
    "audit_id"        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY
    , "table_name"    TEXT        NOT NULL
    , "row_pk"        UUID
    , "operation"     TEXT        NOT NULL CHECK ("operation" IN ('INSERT', 'UPDATE', 'DELETE'))
    , "changed_by"    UUID                        -- auth.uid() of the caller, when known
    , "changed_at"    TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "old_row"       JSONB
    , "new_row"       JSONB
);
CREATE INDEX "ix_audit_log_row" ON "public"."audit_log" ("table_name", "row_pk", "changed_at");

CREATE OR REPLACE FUNCTION "public"."fn_audit_row"()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO "audit_log"
    (
        "table_name"
        , "row_pk"
        , "operation"
        , "changed_by"
        , "old_row"
        , "new_row"
    )
    VALUES
    (
        TG_TABLE_NAME
        , COALESCE ( CAST ( TO_JSONB(NEW) ->> (TG_ARGV[0]) AS UUID ), CAST ( TO_JSONB(OLD) ->> (TG_ARGV[0]) AS UUID ) )
        , TG_OP
        , CAST ( NULLIF ( CURRENT_SETTING('request.jwt.claim.sub', TRUE), '' ) AS UUID )
        , CASE
            WHEN TG_OP <> 'INSERT' THEN TO_JSONB(OLD)
          END
        , CASE
            WHEN TG_OP <> 'DELETE' THEN TO_JSONB(NEW)
          END
    );
    RETURN COALESCE ( NEW, OLD );
END $$;

-- =============================================================================
-- RIDER LAYER
-- =============================================================================

-- rider is the atom. Everyone in the scene goes by a handle; legal names are
-- optional and never shown publicly (see vw_rider_public in 005).
-- auth_subject = the identity provider's user id (Supabase auth.users.id).
-- Kept as a plain uuid, as in Rec'd It, so the model isn't welded to Supabase.
CREATE TABLE "public"."rider"
(
    "rider_id"          UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "auth_subject"    UUID NOT NULL UNIQUE
    , "handle"          CITEXT NOT NULL UNIQUE
                        CHECK ("handle" ~ '^[A-Za-z0-9_.]{3,30}$')
    , "display_name"    TEXT
    , "bio"             TEXT CHECK (LENGTH("bio") <= 500)
    , "avatar_url"      TEXT
    , "home_area"       TEXT                        -- 'Kalamazoo, MI' — city-level only, never an address
    , "instagram"       TEXT
    , "is_discoverable" BOOLEAN NOT NULL DEFAULT TRUE   -- show up in rider search
    , "status"          "public"."record_status" NOT NULL DEFAULT 'active'
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "updated_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX "ix_rider_handle_trgm" ON "public"."rider" USING GIN ((CAST ( "handle" AS TEXT )) gin_trgm_ops);

CREATE TRIGGER "tr_rider_touch" BEFORE UPDATE ON "public"."rider"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_touch_updated_at"();
CREATE TRIGGER "tr_rider_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."rider"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('rider_id');

-- Riding styles: lookup, not an enum — the scene invents categories.
CREATE TABLE "public"."riding_style"
(
    "riding_style_id"   SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY
    , "code"            TEXT NOT NULL UNIQUE
    , "name"            TEXT NOT NULL
);
INSERT INTO "public"."riding_style"
(
    "code"
    , "name"
)
VALUES
    ('STUNT',     'Stunt')
    , ('SPORT',     'Sport')
    , ('CRUISER',   'Cruiser')
    , ('TOURING',   'Touring')
    , ('DIRT',      'Dirt / Pit')
    , ('SUPERMOTO', 'Supermoto')
    , ('ATV',       'Quad / ATV')
    , ('TRACK',     'Track Day');

CREATE TABLE "public"."rider_riding_style"
(
    "rider_id"          UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "riding_style_id" SMALLINT NOT NULL REFERENCES "public"."riding_style"
    , PRIMARY KEY ("rider_id", "riding_style_id")
);

-- The garage. One rider, many bikes; one can be flagged as the main ride.
CREATE TABLE "public"."bike"
(
    "bike_id"           UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "rider_id"        UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "make"            TEXT NOT NULL
    , "model"           TEXT NOT NULL
    , "model_year"      SMALLINT CHECK ("model_year" BETWEEN 1900 AND 2100)
    , "nickname"        TEXT
    , "photo_url"       TEXT
    , "build_notes"     TEXT                        -- 'subcage, 12-bar, rear brake'
    , "is_primary"      BOOLEAN NOT NULL DEFAULT FALSE
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "updated_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX "ix_bike_rider" ON "public"."bike" ("rider_id");
CREATE UNIQUE INDEX "ux_bike_one_primary" ON "public"."bike" ("rider_id") WHERE "is_primary";
CREATE TRIGGER "tr_bike_touch" BEFORE UPDATE ON "public"."bike"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_touch_updated_at"();

-- -----------------------------------------------------------------------------
-- Connections (friends). One row per pair, stored low-id / high-id so a pair
-- can never be duplicated in either direction. requested_by says who asked;
-- for 'blocked', blocked_by says who pulled the plug.
-- -----------------------------------------------------------------------------
CREATE TABLE "public"."connection"
(
    "rider_low_id"      UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "rider_high_id"   UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "status"          "public"."connection_status" NOT NULL DEFAULT 'pending'
    , "requested_by"    UUID NOT NULL REFERENCES "public"."rider"
    , "blocked_by"      UUID REFERENCES "public"."rider"
    , "requested_at"    TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "responded_at"    TIMESTAMPTZ
    , PRIMARY KEY ("rider_low_id", "rider_high_id")
    , CHECK ("rider_low_id" < "rider_high_id")
    , CHECK ("requested_by" IN ("rider_low_id", "rider_high_id"))
    , CHECK (("status" = 'blocked') = ("blocked_by" IS NOT NULL))
    , CHECK ("blocked_by" IS NULL OR "blocked_by" IN ("rider_low_id", "rider_high_id"))
);
CREATE INDEX "ix_connection_high" ON "public"."connection" ("rider_high_id");
CREATE TRIGGER "tr_connection_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."connection"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('requested_by');
