-- =============================================================================
-- 008_proper_boltstack.sql
-- Proper BoltStack (PBS): the source of truth for accomplishments.
--
-- Separate but integrated: everything lives in schema `pbs`, which is NOT
-- exposed through the API. Riders and the public reach it only through the
-- fn_pbs_* functions in `public`. A PBS holder and a LotDaze rider each exist
-- on their own and can be linked (one active link per side).
--
-- Accomplishment lifecycle (data for every stage is kept):
--   logged -> witnessed (>= min witnesses) -> proper (stamped washer issued) ; voided via challenge
-- Witness and stamper are different functions and must be different people
-- from the holder.
--
-- Tamper evidence: every insert/update on a pbs table appends to pbs.ledger,
-- and each ledger entry carries the SHA-256 of the entry before it.
-- fn_pbs_verify_ledger() recomputes the chain; fn_pbs_ledger_head() returns the
-- latest hash so it can be published somewhere outside this database.
-- =============================================================================

CREATE SCHEMA "pbs";
REVOKE ALL ON SCHEMA "pbs" FROM PUBLIC;

-- -----------------------------------------------------------------------------
-- Tunable rules (see docs/concept.md "Tunable rules — where they live")
-- -----------------------------------------------------------------------------
CREATE TABLE "pbs"."setting"
(
    "key"             TEXT PRIMARY KEY
    , "value"         JSONB NOT NULL
    , "description"   TEXT NOT NULL
);
INSERT INTO "pbs"."setting"
(
    "key"
    , "value"
    , "description"
)
VALUES
    ('default_min_witnesses',     '1',           'Witnesses needed when an accomplishment does not set its own min_witnesses')
    , ('migration_admin_role',      '"pbs_admin"', 'pbs.staff role allowed to approve a migration when the old account cannot confirm')
    , ('migration_admin_wait_days', '7',           'Waiting period before an admin-reviewed migration can be approved');

CREATE OR REPLACE FUNCTION "pbs"."fn_setting"
(
    p_key TEXT
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public
AS $$
    SELECT "value"
    FROM "pbs"."setting"
    WHERE "key" = p_key;
$$;

-- -----------------------------------------------------------------------------
-- Ledger (append-only, hash-chained)
-- -----------------------------------------------------------------------------
CREATE TABLE "pbs"."ledger"
(
    "seq"             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY
    , "recorded_at"   TIMESTAMPTZ NOT NULL DEFAULT CLOCK_TIMESTAMP()
    , "table_name"    TEXT NOT NULL
    , "operation"     TEXT NOT NULL
    , "row_key"       TEXT NOT NULL
    , "actor"         UUID                        -- auth.uid() of whoever caused it
    , "payload"       JSONB NOT NULL
    , "prev_hash"     TEXT NOT NULL
    , "entry_hash"    TEXT NOT NULL UNIQUE
);

CREATE OR REPLACE FUNCTION "pbs"."fn_entry_hash"
(
    p_prev TEXT
    , p_seq BIGINT
    , p_at TIMESTAMPTZ
    , p_table TEXT
    , p_op TEXT
    , p_key TEXT
    , p_payload JSONB
)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT ENCODE(SHA256(CONVERT_TO(
        p_prev || '|' || p_seq || '|' || TO_CHAR(p_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') || '|'
        || p_table || '|' || p_op || '|' || p_key || '|' || CAST ( p_payload AS TEXT ), 'UTF8')), 'hex');
$$;

-- Trigger: append the changed row to the ledger. TG_ARGV[0] = key column.
CREATE OR REPLACE FUNCTION "pbs"."fn_ledger_append"()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pbs, public
AS $$
DECLARE
    v_prev    TEXT;
    v_seq     BIGINT;
    v_at      TIMESTAMPTZ := CLOCK_TIMESTAMP();
    v_payload JSONB := TO_JSONB(NEW) - 'claim_code_hash';     -- never ledger secrets
    v_key     TEXT  := TO_JSONB(NEW) ->> TG_ARGV[0];
BEGIN
    PERFORM PG_ADVISORY_XACT_LOCK(HASHTEXT('pbs.ledger'));    -- one writer at a time keeps the chain linear
    SELECT "entry_hash"
    INTO v_prev
    FROM "pbs"."ledger"
    ORDER BY
        "seq" DESC
    LIMIT 1;
    v_prev := COALESCE ( v_prev, 'GENESIS:properboltstack' );
    v_seq  := NEXTVAL(PG_GET_SERIAL_SEQUENCE('pbs.ledger', 'seq'));
    INSERT INTO "pbs"."ledger"
    (
        "seq"
        , "recorded_at"
        , "table_name"
        , "operation"
        , "row_key"
        , "actor"
        , "payload"
        , "prev_hash"
        , "entry_hash"
    )
    OVERRIDING SYSTEM VALUE
    VALUES
    (
        v_seq
        , v_at
        , TG_TABLE_NAME
        , TG_OP
        , v_key
        , "auth"."uid"()
        , v_payload
        , v_prev
        , "pbs"."fn_entry_hash"(v_prev, v_seq, v_at, TG_TABLE_NAME, TG_OP, v_key, v_payload)
    );
    RETURN NEW;
END $$;

-- Trigger: refuse UPDATE/DELETE on append-only tables.
CREATE OR REPLACE FUNCTION "pbs"."fn_append_only"()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'pbs.% is append-only (% refused)', TG_TABLE_NAME, TG_OP;
END $$;
CREATE TRIGGER "tr_ledger_append_only" BEFORE UPDATE OR DELETE ON "pbs"."ledger"
    FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_append_only"();

-- -----------------------------------------------------------------------------
-- Staff: PBS-specific roles, separate from LotDaze platform_staff.
--   pbs_admin — rules on challenges and migrations, manages catalog, can stamp
--   stamper   — issues propers (stamped washers) for witnessed accomplishments
-- -----------------------------------------------------------------------------
CREATE TYPE "pbs"."staff_role" AS ENUM ('pbs_admin', 'stamper');
CREATE TABLE "pbs"."staff"
(
    "rider_id"        UUID NOT NULL REFERENCES "public"."rider"
    , "role"          "pbs"."staff_role" NOT NULL
    , "granted_by"    UUID REFERENCES "public"."rider"
    , "granted_at"    TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "revoked_at"    TIMESTAMPTZ
    , PRIMARY KEY ("rider_id", "role")
);

CREATE OR REPLACE FUNCTION "pbs"."fn_has_role"
(
    p_rider UUID
    , p_role "pbs"."staff_role"
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public
AS $$
    SELECT EXISTS
    (
        SELECT 1
        FROM "pbs"."staff"
        WHERE
            "rider_id" = p_rider
            AND "revoked_at" IS NULL
            AND
            (
                "role" = p_role
                OR "role" = 'pbs_admin'     -- admin can do anything a stamper can
            )
    );
$$;

-- -----------------------------------------------------------------------------
-- Catalog
-- -----------------------------------------------------------------------------
CREATE TABLE "pbs"."vibe"
(
    "vibe_id"         SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY
    , "code"          TEXT NOT NULL UNIQUE CHECK ("code" ~ '^[A-Z0-9_]{2,30}$')
    , "name"          TEXT NOT NULL
    , "description"   TEXT
    , "sort_order"    SMALLINT NOT NULL DEFAULT 100
    , "status"        TEXT NOT NULL DEFAULT 'active' CHECK ("status" IN ('active', 'retired'))
);

CREATE TABLE "pbs"."accomplishment"
(
    "accomplishment_id"     SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY
    , "code"                TEXT NOT NULL UNIQUE CHECK ("code" ~ '^[A-Z0-9_]{2,40}$')
    , "vibe_id"             SMALLINT NOT NULL REFERENCES "pbs"."vibe"
    , "name"                TEXT NOT NULL
    , "description"         TEXT
    , "kind"                TEXT NOT NULL DEFAULT 'core' CHECK ("kind" IN ('core', 'season', 'limited'))
    , "season_label"        TEXT                -- 'Fall 2026 drop', 'Kzoo Lot Day #1'
    , "available_from"      DATE                -- season/limited windows; NULL = always
    , "available_until"     DATE
    , "min_witnesses"       SMALLINT CHECK ("min_witnesses" BETWEEN 1 AND 10)   -- NULL = pbs.setting default
    , "evidence_guidance"   TEXT                -- 'eye witness or video'
    , "sort_order"          SMALLINT NOT NULL DEFAULT 100
    , "status"              TEXT NOT NULL DEFAULT 'active' CHECK ("status" IN ('active', 'retired'))
    , "updated_at"          TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK ("kind" = 'core' OR "season_label" IS NOT NULL)
    , CHECK ("available_until" IS NULL OR "available_from" IS NULL OR "available_until" >= "available_from")
);

-- -----------------------------------------------------------------------------
-- Holders (accomplishment profiles) and links to LotDaze riders
-- -----------------------------------------------------------------------------
CREATE TABLE "pbs"."holder"
(
    "holder_id"         UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "public_code"     TEXT NOT NULL UNIQUE        -- 'PB-3F9A1C07' — printed/shared, used for lookup
    , "display_name"    TEXT NOT NULL CHECK (LENGTH("display_name") BETWEEN 2 AND 40)
    , "claim_code_hash" TEXT                        -- set when staff create a holder for someone not on the app
    , "created_via"     TEXT NOT NULL CHECK ("created_via" IN ('self', 'staff'))
    , "created_by"      UUID REFERENCES "public"."rider"
    , "status"          TEXT NOT NULL DEFAULT 'active' CHECK ("status" IN ('active', 'suspended'))
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE "pbs"."holder_link"
(
    "link_id"           UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "holder_id"       UUID NOT NULL REFERENCES "pbs"."holder"
    , "rider_id"        UUID NOT NULL REFERENCES "public"."rider"
    , "link_method"     TEXT NOT NULL CHECK ("link_method" IN
                        ('self_created', 'claim_code', 'migration_confirmed', 'migration_admin', 'admin'))
    , "linked_at"       TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "unlinked_at"     TIMESTAMPTZ
    , "unlink_reason"   TEXT
);
-- One account per profile, one profile per account — enforced here.
CREATE UNIQUE INDEX "ux_holder_link_holder" ON "pbs"."holder_link" ("holder_id") WHERE "unlinked_at" IS NULL;
CREATE UNIQUE INDEX "ux_holder_link_rider"  ON "pbs"."holder_link" ("rider_id")  WHERE "unlinked_at" IS NULL;

CREATE OR REPLACE FUNCTION "pbs"."fn_holder_of"
(
    p_rider UUID
)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public
AS $$
    SELECT "holder_id"
    FROM "pbs"."holder_link"
    WHERE
        "rider_id" = p_rider
        AND "unlinked_at" IS NULL;
$$;
CREATE OR REPLACE FUNCTION "pbs"."fn_rider_of"
(
    p_holder UUID
)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pbs, public
AS $$
    SELECT "rider_id"
    FROM "pbs"."holder_link"
    WHERE
        "holder_id" = p_holder
        AND "unlinked_at" IS NULL;
$$;

-- -----------------------------------------------------------------------------
-- Awards: logged -> witnessed -> proper (stamped) ; voided via challenge
-- -----------------------------------------------------------------------------
CREATE TABLE "pbs"."award"
(
    "award_id"              UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "holder_id"           UUID NOT NULL REFERENCES "pbs"."holder"
    , "accomplishment_id"   SMALLINT NOT NULL REFERENCES "pbs"."accomplishment"
    , "performed_at"        TIMESTAMPTZ NOT NULL
    , "event_id"            UUID REFERENCES "public"."event" ON DELETE SET NULL
    , "area"                TEXT                -- city-level only: 'Portage, MI'
    , "evidence_kind"       TEXT NOT NULL CHECK ("evidence_kind" IN ('eyewitness', 'video', 'both'))
    , "evidence_url"        TEXT
    , "note"                TEXT CHECK (LENGTH("note") <= 500)
    , "logged_by"           UUID NOT NULL REFERENCES "public"."rider"
    , "logged_at"           TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK ("evidence_kind" = 'eyewitness' OR "evidence_url" IS NOT NULL)
);
CREATE INDEX "ix_award_holder" ON "pbs"."award" ("holder_id");

CREATE TABLE "pbs"."award_witness"
(
    "award_id"              UUID NOT NULL REFERENCES "pbs"."award"
    , "witness_holder_id"   UUID NOT NULL REFERENCES "pbs"."holder"
    , "statement"           TEXT CHECK (LENGTH("statement") <= 500)
    , "entered_via"         TEXT NOT NULL CHECK ("entered_via" IN ('app', 'staff_entry'))
    , "recorded_by"         UUID NOT NULL REFERENCES "public"."rider"
    , "attested_at"         TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , PRIMARY KEY ("award_id", "witness_holder_id")
);

-- The proper: the stamped washer. One per award; serial is what's engraved.
CREATE TABLE "pbs"."proper"
(
    "award_id"          UUID PRIMARY KEY REFERENCES "pbs"."award"
    , "serial"          TEXT NOT NULL UNIQUE CHECK ("serial" ~ '^[A-Z0-9-]{4,24}$')
    , "stamper_id"      UUID NOT NULL REFERENCES "public"."rider"
    , "material"        TEXT NOT NULL DEFAULT 'steel' CHECK ("material" IN ('steel', 'printed', 'other'))
    , "stamped_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "notes"           TEXT
);

CREATE TABLE "pbs"."challenge"
(
    "challenge_id"      UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "award_id"        UUID NOT NULL REFERENCES "pbs"."award"
    , "raised_by"       UUID NOT NULL REFERENCES "public"."rider"
    , "reason"          TEXT NOT NULL CHECK (LENGTH("reason") BETWEEN 10 AND 2000)
    , "evidence_url"    TEXT
    , "status"          TEXT NOT NULL DEFAULT 'open' CHECK ("status" IN ('open', 'upheld', 'dismissed'))
    , "ruling"          TEXT
    , "ruled_by"        UUID REFERENCES "public"."rider"
    , "ruled_at"        TIMESTAMPTZ
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE "pbs"."void"
(
    "award_id"          UUID PRIMARY KEY REFERENCES "pbs"."award"
    , "challenge_id"    UUID NOT NULL REFERENCES "pbs"."challenge"
    , "voided_by"       UUID NOT NULL REFERENCES "public"."rider"
    , "voided_at"       TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- -----------------------------------------------------------------------------
-- Migrations (moving a holder to a different LotDaze account)
-- -----------------------------------------------------------------------------
CREATE TABLE "pbs"."migration"
(
    "migration_id"          UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "holder_id"           UUID NOT NULL REFERENCES "pbs"."holder"
    , "from_rider"          UUID NOT NULL REFERENCES "public"."rider"
    , "to_rider"            UUID NOT NULL REFERENCES "public"."rider"
    , "method"              TEXT NOT NULL CHECK ("method" IN ('old_account_confirm', 'admin_review'))
    , "status"              TEXT NOT NULL DEFAULT 'pending'
                            CHECK ("status" IN ('pending', 'completed', 'rejected', 'canceled'))
    , "witness_holder_id"   UUID REFERENCES "pbs"."holder"  -- someone who knows them, for admin_review
    , "witness_statement"   TEXT
    , "eligible_at"         TIMESTAMPTZ         -- admin_review: earliest approval time
    , "decided_by"          UUID REFERENCES "public"."rider"
    , "decision_note"       TEXT
    , "requested_at"        TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "closed_at"           TIMESTAMPTZ
    , CHECK ("from_rider" <> "to_rider")
    , CHECK ("method" <> 'admin_review' OR ("witness_holder_id" IS NOT NULL AND "witness_statement" IS NOT NULL
                                            AND "eligible_at" IS NOT NULL))
);
CREATE UNIQUE INDEX "ux_migration_one_open" ON "pbs"."migration" ("holder_id") WHERE "status" = 'pending';

-- -----------------------------------------------------------------------------
-- Wire every table to the ledger; lock the append-only ones.
-- -----------------------------------------------------------------------------
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."setting"        FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('key');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."staff"          FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('rider_id');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."vibe"           FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('code');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."accomplishment" FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('code');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."holder"         FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('holder_id');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."holder_link"    FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('link_id');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."award"          FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('award_id');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."award_witness"  FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('award_id');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."proper"         FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('award_id');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."challenge"      FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('challenge_id');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."void"           FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('award_id');
CREATE TRIGGER "tr_ledger" AFTER INSERT OR UPDATE ON "pbs"."migration"      FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_ledger_append"('migration_id');

CREATE TRIGGER "tr_append_only" BEFORE UPDATE OR DELETE ON "pbs"."award"         FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_append_only"();
CREATE TRIGGER "tr_append_only" BEFORE UPDATE OR DELETE ON "pbs"."award_witness" FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_append_only"();
CREATE TRIGGER "tr_append_only" BEFORE UPDATE OR DELETE ON "pbs"."proper"        FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_append_only"();
CREATE TRIGGER "tr_append_only" BEFORE UPDATE OR DELETE ON "pbs"."void"          FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_append_only"();
CREATE TRIGGER "tr_no_delete"   BEFORE DELETE ON "pbs"."holder"      FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_append_only"();
CREATE TRIGGER "tr_no_delete"   BEFORE DELETE ON "pbs"."holder_link" FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_append_only"();
CREATE TRIGGER "tr_no_delete"   BEFORE DELETE ON "pbs"."challenge"   FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_append_only"();
CREATE TRIGGER "tr_no_delete"   BEFORE DELETE ON "pbs"."migration"   FOR EACH ROW EXECUTE FUNCTION "pbs"."fn_append_only"();

-- Lock the schema down: nothing in pbs is reachable by API roles directly.
DO $$
DECLARE
    t TEXT;
BEGIN
    FOR t IN
        SELECT "tablename"
        FROM "pg_tables"
        WHERE "schemaname" = 'pbs'
    LOOP
        EXECUTE FORMAT('ALTER TABLE "pbs".%I ENABLE ROW LEVEL SECURITY', t);
        EXECUTE FORMAT('REVOKE ALL ON "pbs".%I FROM PUBLIC, "anon", "authenticated"', t);
    END LOOP;
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA "pbs" FROM PUBLIC, "anon", "authenticated";

-- -----------------------------------------------------------------------------
-- Status view (internal): every award with its stage.
-- -----------------------------------------------------------------------------
CREATE VIEW "pbs"."vw_award_status" AS
SELECT
    "award"."award_id"
    , "award"."holder_id"
    , "holder"."public_code" "holder_code"
    , "holder"."display_name" "holder_name"
    , "accomplishment"."code" "accomplishment_code"
    , "accomplishment"."name" "accomplishment"
    , "vibe"."code" "vibe_code"
    , "vibe"."name" "vibe"
    , "accomplishment"."kind"
    , "accomplishment"."season_label"
    , "award"."performed_at"
    , "award"."event_id"
    , "award"."area"
    , "award"."evidence_kind"
    ,
    (
        SELECT COUNT(*)
        FROM "pbs"."award_witness"
        WHERE "award_witness"."award_id" = "award"."award_id"
    ) "witness_count"
    , COALESCE ( "accomplishment"."min_witnesses", CAST ( "pbs"."fn_setting"('default_min_witnesses') #>> '{}' AS SMALLINT ) ) "witnesses_required"
    , "proper"."serial"
    , "proper"."stamped_at"
    , "proper"."stamper_id"
    , "void"."voided_at"
    , CASE
        WHEN "void"."award_id" IS NOT NULL THEN 'voided'
        WHEN "proper"."award_id" IS NOT NULL THEN 'proper'
        WHEN
        (
            SELECT COUNT(*)
            FROM "pbs"."award_witness"
            WHERE "award_witness"."award_id" = "award"."award_id"
        ) >= COALESCE ( "accomplishment"."min_witnesses", CAST ( "pbs"."fn_setting"('default_min_witnesses') #>> '{}' AS SMALLINT ) )
            THEN 'witnessed'
        ELSE 'logged'
      END "stage"
FROM
    "pbs"."award"
    INNER JOIN "pbs"."holder" ON "holder"."holder_id" = "award"."holder_id"
    INNER JOIN "pbs"."accomplishment" ON "accomplishment"."accomplishment_id" = "award"."accomplishment_id"
    INNER JOIN "pbs"."vibe" ON "vibe"."vibe_id" = "accomplishment"."vibe_id"
    LEFT JOIN "pbs"."proper" ON "proper"."award_id" = "award"."award_id"
    LEFT JOIN "pbs"."void" ON "void"."award_id" = "award"."award_id";
REVOKE ALL ON "pbs"."vw_award_status" FROM PUBLIC, "anon", "authenticated";

-- =============================================================================
-- Notifications (minimal; used by PBS migrations now, events/chat later)
-- =============================================================================
CREATE TABLE "public"."notification"
(
    "notification_id"   UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "rider_id"        UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "kind"            TEXT NOT NULL
    , "payload"         JSONB NOT NULL DEFAULT '{}'
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "read_at"         TIMESTAMPTZ
);
CREATE INDEX "ix_notification_rider" ON "public"."notification" ("rider_id", "created_at" DESC);
ALTER TABLE "public"."notification" ENABLE ROW LEVEL SECURITY;
CREATE POLICY "p_notification_own" ON "public"."notification"
FOR SELECT
TO "authenticated"
USING ("rider_id" = "public"."fn_me"());
CREATE POLICY "p_notification_mark_read" ON "public"."notification"
FOR UPDATE
TO "authenticated"
USING ("rider_id" = "public"."fn_me"())
WITH CHECK ("rider_id" = "public"."fn_me"());
REVOKE UPDATE ON "public"."notification" FROM "authenticated";
GRANT UPDATE ("read_at") ON "public"."notification" TO "authenticated";

CREATE OR REPLACE FUNCTION "pbs"."fn_notify"
(
    p_rider UUID
    , p_kind TEXT
    , p_payload JSONB
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = pbs, public
AS $$
    INSERT INTO "public"."notification"
    (
        "rider_id"
        , "kind"
        , "payload"
    )
    VALUES
    (
        p_rider
        , p_kind
        , p_payload
    );
$$;

-- =============================================================================
-- Internal helpers
-- =============================================================================
CREATE OR REPLACE FUNCTION "pbs"."fn_new_code"
(
    p_prefix TEXT
    , p_len INT
)
RETURNS TEXT
LANGUAGE sql
VOLATILE
AS $$
    SELECT p_prefix || UPPER(SUBSTR(REPLACE(CAST ( GEN_RANDOM_UUID() AS TEXT ), '-', ''), 1, p_len));
$$;

CREATE OR REPLACE FUNCTION "pbs"."fn_hash_claim"
(
    p_code TEXT
)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT ENCODE(SHA256(CONVERT_TO('pbs-claim|' || UPPER(BTRIM(p_code)), 'UTF8')), 'hex');
$$;

-- Complete a migration: archive the old link, create the new one, tell both sides.
CREATE OR REPLACE FUNCTION "pbs"."fn_complete_migration"
(
    p_migration UUID
    , p_method TEXT
    , p_decider UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pbs, public
AS $$
DECLARE
    m "pbs"."migration";
BEGIN
    SELECT *
    INTO m
    FROM "pbs"."migration"
    WHERE "migration_id" = p_migration
    FOR UPDATE;
    UPDATE "pbs"."holder_link"
    SET
        "unlinked_at" = NOW()
        , "unlink_reason" = 'migrated'
    WHERE
        "holder_id" = m."holder_id"
        AND "unlinked_at" IS NULL;
    INSERT INTO "pbs"."holder_link"
    (
        "holder_id"
        , "rider_id"
        , "link_method"
    )
    VALUES
    (
        m."holder_id"
        , m."to_rider"
        , p_method
    );
    UPDATE "pbs"."migration"
    SET
        "status" = 'completed'
        , "decided_by" = p_decider
        , "closed_at" = NOW()
    WHERE "migration_id" = p_migration;
    PERFORM "pbs"."fn_notify"(m."from_rider", 'pbs_migration_completed',
        JSONB_BUILD_OBJECT('migration_id', m."migration_id", 'direction', 'moved_away'));
    PERFORM "pbs"."fn_notify"(m."to_rider", 'pbs_migration_completed',
        JSONB_BUILD_OBJECT('migration_id', m."migration_id", 'direction', 'moved_here'));
END $$;
REVOKE ALL ON FUNCTION "pbs"."fn_complete_migration"(UUID, TEXT, UUID) FROM PUBLIC;

-- =============================================================================
-- PUBLIC API — holders and linking
-- =============================================================================

-- Rider makes their own PBS profile (if they don't already have one linked).
CREATE OR REPLACE FUNCTION "public"."fn_pbs_create_my_holder"
(
    p_display_name TEXT
)
RETURNS TABLE
(
    "holder_id" UUID
    , "public_code" TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me UUID := "fn_require_me"();
    h  "pbs"."holder";
BEGIN
    IF "pbs"."fn_holder_of"(me) IS NOT NULL THEN
        RAISE EXCEPTION 'You already have a Proper BoltStack profile linked';
    END IF;
    INSERT INTO "pbs"."holder"
    (
        "public_code"
        , "display_name"
        , "created_via"
        , "created_by"
    )
    VALUES
    (
        "pbs"."fn_new_code"('PB-', 8)
        , p_display_name
        , 'self'
        , me
    )
    RETURNING *
    INTO h;
    INSERT INTO "pbs"."holder_link"
    (
        "holder_id"
        , "rider_id"
        , "link_method"
    )
    VALUES
    (
        h."holder_id"
        , me
        , 'self_created'
    );
    RETURN QUERY
    SELECT
        h."holder_id"
        , h."public_code";
END $$;

-- Staff create a profile for someone at a lot day who isn't on the app.
-- The claim code is shown ONCE (write it on the card); only its hash is stored.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_staff_create_holder"
(
    p_display_name TEXT
)
RETURNS TABLE
(
    "holder_id" UUID
    , "public_code" TEXT
    , "claim_code" TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me      UUID := "fn_require_me"();
    h       "pbs"."holder";
    v_claim TEXT := "pbs"."fn_new_code"('', 10);
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'stamper') THEN
        RAISE EXCEPTION 'PBS staff only' USING ERRCODE = '42501';
    END IF;
    INSERT INTO "pbs"."holder"
    (
        "public_code"
        , "display_name"
        , "claim_code_hash"
        , "created_via"
        , "created_by"
    )
    VALUES
    (
        "pbs"."fn_new_code"('PB-', 8)
        , p_display_name
        , "pbs"."fn_hash_claim"(v_claim)
        , 'staff'
        , me
    )
    RETURNING *
    INTO h;
    RETURN QUERY
    SELECT
        h."holder_id"
        , h."public_code"
        , v_claim;
END $$;

-- Rider claims a staff-created profile with its code.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_claim_holder"
(
    p_public_code TEXT
    , p_claim_code TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me UUID := "fn_require_me"();
    h  "pbs"."holder";
BEGIN
    IF "pbs"."fn_holder_of"(me) IS NOT NULL THEN
        RAISE EXCEPTION 'You already have a Proper BoltStack profile linked';
    END IF;
    SELECT *
    INTO h
    FROM "pbs"."holder"
    WHERE "public_code" = UPPER(BTRIM(p_public_code))
    FOR UPDATE;
    IF NOT FOUND
        OR h."claim_code_hash" IS NULL
        OR h."claim_code_hash" <> "pbs"."fn_hash_claim"(p_claim_code)
        OR "pbs"."fn_rider_of"(h."holder_id") IS NOT NULL
    THEN
        RAISE EXCEPTION 'Code not valid';                      -- one message for every failure
    END IF;
    INSERT INTO "pbs"."holder_link"
    (
        "holder_id"
        , "rider_id"
        , "link_method"
    )
    VALUES
    (
        h."holder_id"
        , me
        , 'claim_code'
    );
    UPDATE "pbs"."holder"
    SET "claim_code_hash" = NULL
    WHERE "holder_id" = h."holder_id";   -- single use
    RETURN h."holder_id";
END $$;

-- =============================================================================
-- PUBLIC API — accomplishments
-- =============================================================================

-- Log an accomplishment. For yourself, or for a friend you saw do it — in that
-- case you're automatically the first witness. Staff can log for anyone.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_log_award"
(
    p_accomplishment_code   TEXT
    , p_performed_at        TIMESTAMPTZ
    , p_evidence_kind       TEXT DEFAULT 'eyewitness'
    , p_evidence_url        TEXT DEFAULT NULL
    , p_for_holder_code     TEXT DEFAULT NULL      -- NULL = me
    , p_event_id            UUID DEFAULT NULL
    , p_area                TEXT DEFAULT NULL
    , p_note                TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me        UUID := "fn_require_me"();
    my_holder UUID := "pbs"."fn_holder_of"(me);
    v_holder  UUID;
    ac        "pbs"."accomplishment";
    v_award   UUID;
BEGIN
    IF p_for_holder_code IS NULL THEN
        IF my_holder IS NULL THEN
            RAISE EXCEPTION 'Create your Proper BoltStack profile first';
        END IF;
        v_holder := my_holder;
    ELSE
        SELECT "holder_id"
        INTO v_holder
        FROM "pbs"."holder"
        WHERE
            "public_code" = UPPER(BTRIM(p_for_holder_code))
            AND "status" = 'active';
        IF v_holder IS NULL THEN
            RAISE EXCEPTION 'Holder not found';
        END IF;
        -- Logging for someone else: you need your own profile (you become a witness), or be staff.
        IF my_holder IS NULL
            AND NOT "pbs"."fn_has_role"(me, 'stamper')
        THEN
            RAISE EXCEPTION 'Create your Proper BoltStack profile to log for a friend';
        END IF;
    END IF;

    SELECT *
    INTO ac
    FROM "pbs"."accomplishment"
    WHERE "code" = UPPER(BTRIM(p_accomplishment_code));
    IF NOT FOUND
        OR ac."status" <> 'active'
    THEN
        RAISE EXCEPTION 'Unknown accomplishment';
    END IF;
    IF p_performed_at > NOW() + INTERVAL '1 hour' THEN
        RAISE EXCEPTION 'That is in the future';
    END IF;
    IF
    (
        ac."available_from" IS NOT NULL
        AND CAST ( p_performed_at AS DATE ) < ac."available_from"
    )
    OR
    (
        ac."available_until" IS NOT NULL
        AND CAST ( p_performed_at AS DATE ) > ac."available_until"
    )
    THEN
        RAISE EXCEPTION '% was only available % to %', ac."name", ac."available_from", ac."available_until";
    END IF;
    IF EXISTS
    (
        SELECT 1
        FROM "pbs"."vw_award_status"
        WHERE
            "holder_id" = v_holder
            AND "accomplishment_code" = ac."code"
            AND "stage" <> 'voided'
    )
    THEN
        RAISE EXCEPTION 'Already logged for this holder';
    END IF;

    INSERT INTO "pbs"."award"
    (
        "holder_id"
        , "accomplishment_id"
        , "performed_at"
        , "event_id"
        , "area"
        , "evidence_kind"
        , "evidence_url"
        , "note"
        , "logged_by"
    )
    VALUES
    (
        v_holder
        , ac."accomplishment_id"
        , p_performed_at
        , p_event_id
        , p_area
        , p_evidence_kind
        , p_evidence_url
        , p_note
        , me
    )
    RETURNING "award_id"
    INTO v_award;

    -- Logged it for someone else with your own profile -> you're a witness.
    IF my_holder IS NOT NULL
        AND my_holder <> v_holder
    THEN
        INSERT INTO "pbs"."award_witness"
        (
            "award_id"
            , "witness_holder_id"
            , "entered_via"
            , "recorded_by"
        )
        VALUES
        (
            v_award
            , my_holder
            , 'app'
            , me
        );
    END IF;
    RETURN v_award;
END $$;

-- "I saw it." Witnesses need their own PBS profile and can't witness their own.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_witness"
(
    p_award UUID
    , p_statement TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me        UUID := "fn_require_me"();
    my_holder UUID := "pbs"."fn_holder_of"(me);
    s         RECORD;
BEGIN
    IF my_holder IS NULL THEN
        RAISE EXCEPTION 'Create your Proper BoltStack profile to witness';
    END IF;
    SELECT *
    INTO s
    FROM "pbs"."vw_award_status"
    WHERE "award_id" = p_award;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    IF s."holder_id" = my_holder THEN
        RAISE EXCEPTION 'You cannot witness your own accomplishment';
    END IF;
    IF s."stage" = 'voided' THEN
        RAISE EXCEPTION 'This award was voided';
    END IF;
    INSERT INTO "pbs"."award_witness"
    (
        "award_id"
        , "witness_holder_id"
        , "statement"
        , "entered_via"
        , "recorded_by"
    )
    VALUES
    (
        p_award
        , my_holder
        , p_statement
        , 'app'
        , me
    )
    ON CONFLICT DO NOTHING;
END $$;

-- Staff record a witness who told them in person (e.g. at the stamping table).
CREATE OR REPLACE FUNCTION "public"."fn_pbs_staff_record_witness"
(
    p_award UUID
    , p_witness_code TEXT
    , p_statement TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me        UUID := "fn_require_me"();
    v_witness UUID;
    s         RECORD;
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'stamper') THEN
        RAISE EXCEPTION 'PBS staff only' USING ERRCODE = '42501';
    END IF;
    SELECT "holder_id"
    INTO v_witness
    FROM "pbs"."holder"
    WHERE "public_code" = UPPER(BTRIM(p_witness_code));
    IF v_witness IS NULL THEN
        RAISE EXCEPTION 'Witness holder not found';
    END IF;
    SELECT *
    INTO s
    FROM "pbs"."vw_award_status"
    WHERE "award_id" = p_award;
    IF NOT FOUND
        OR s."stage" = 'voided'
    THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    IF s."holder_id" = v_witness THEN
        RAISE EXCEPTION 'A holder cannot witness their own accomplishment';
    END IF;
    IF NULLIF ( BTRIM(p_statement), '' ) IS NULL THEN
        RAISE EXCEPTION 'Record what the witness said';
    END IF;
    INSERT INTO "pbs"."award_witness"
    (
        "award_id"
        , "witness_holder_id"
        , "statement"
        , "entered_via"
        , "recorded_by"
    )
    VALUES
    (
        p_award
        , v_witness
        , p_statement
        , 'staff_entry'
        , me
    )
    ON CONFLICT DO NOTHING;
END $$;

-- Stamper issues the proper (the engraved washer). Makes the award fully valid.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_stamp"
(
    p_award UUID
    , p_serial TEXT
    , p_material TEXT DEFAULT 'steel'
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me UUID := "fn_require_me"();
    s  RECORD;
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'stamper') THEN
        RAISE EXCEPTION 'Stampers only' USING ERRCODE = '42501';
    END IF;
    SELECT *
    INTO s
    FROM "pbs"."vw_award_status"
    WHERE "award_id" = p_award;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    IF s."holder_id" = "pbs"."fn_holder_of"(me) THEN
        RAISE EXCEPTION 'You cannot stamp your own proper';
    END IF;
    IF s."stage" = 'proper' THEN
        RAISE EXCEPTION 'Already stamped (serial %)', s."serial";
    END IF;
    IF s."stage" = 'voided' THEN
        RAISE EXCEPTION 'This award was voided';
    END IF;
    IF s."stage" = 'logged' THEN
        RAISE EXCEPTION 'Needs % witness(es) before stamping; has %', s."witnesses_required", s."witness_count";
    END IF;
    INSERT INTO "pbs"."proper"
    (
        "award_id"
        , "serial"
        , "stamper_id"
        , "material"
    )
    VALUES
    (
        p_award
        , UPPER(BTRIM(p_serial))
        , me
        , p_material
    );
    RETURN UPPER(BTRIM(p_serial));
END $$;

-- =============================================================================
-- PUBLIC API — challenges
-- =============================================================================
CREATE OR REPLACE FUNCTION "public"."fn_pbs_challenge"
(
    p_award UUID
    , p_reason TEXT
    , p_evidence_url TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me   UUID := "fn_require_me"();
    v_id UUID;
BEGIN
    IF NOT EXISTS
    (
        SELECT 1
        FROM "pbs"."award"
        WHERE "award_id" = p_award
    )
    THEN
        RAISE EXCEPTION 'Award not found';
    END IF;
    INSERT INTO "pbs"."challenge"
    (
        "award_id"
        , "raised_by"
        , "reason"
        , "evidence_url"
    )
    VALUES
    (
        p_award
        , me
        , p_reason
        , p_evidence_url
    )
    RETURNING "challenge_id"
    INTO v_id;
    RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_rule_challenge"
(
    p_challenge UUID
    , p_uphold BOOLEAN
    , p_ruling TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me UUID := "fn_require_me"();
    c  "pbs"."challenge";
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    SELECT *
    INTO c
    FROM "pbs"."challenge"
    WHERE "challenge_id" = p_challenge
    FOR UPDATE;
    IF NOT FOUND
        OR c."status" <> 'open'
    THEN
        RAISE EXCEPTION 'No open challenge with that id';
    END IF;
    IF NULLIF ( BTRIM(p_ruling), '' ) IS NULL THEN
        RAISE EXCEPTION 'Write the ruling';
    END IF;
    UPDATE "pbs"."challenge"
    SET
        "status" =
            CASE
                WHEN p_uphold THEN 'upheld'
                ELSE 'dismissed'
            END
        , "ruling" = p_ruling
        , "ruled_by" = me
        , "ruled_at" = NOW()
    WHERE "challenge_id" = p_challenge;
    IF p_uphold THEN
        INSERT INTO "pbs"."void"
        (
            "award_id"
            , "challenge_id"
            , "voided_by"
        )
        VALUES
        (
            c."award_id"
            , c."challenge_id"
            , me
        )
        ON CONFLICT DO NOTHING;
    END IF;
END $$;

-- =============================================================================
-- PUBLIC API — migration to a new account
--   old_account_confirm: the old account confirms -> done immediately
--   admin_review:        old account unreachable; needs a witness statement and
--                        approval by pbs.setting 'migration_admin_role' after
--                        'migration_admin_wait_days'
-- =============================================================================
CREATE OR REPLACE FUNCTION "public"."fn_pbs_request_migration"
(
    p_holder_code           TEXT
    , p_method              TEXT
    , p_witness_code        TEXT DEFAULT NULL
    , p_witness_statement   TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me        UUID := "fn_require_me"();
    v_holder  UUID;
    v_from    UUID;
    v_witness UUID;
    v_id      UUID;
BEGIN
    IF "pbs"."fn_holder_of"(me) IS NOT NULL THEN
        RAISE EXCEPTION 'This account already has a Proper BoltStack profile linked';
    END IF;
    SELECT "holder_id"
    INTO v_holder
    FROM "pbs"."holder"
    WHERE "public_code" = UPPER(BTRIM(p_holder_code));
    v_from := "pbs"."fn_rider_of"(v_holder);
    IF v_holder IS NULL
        OR v_from IS NULL
    THEN
        RAISE EXCEPTION 'Holder not found or not linked to an account (use its claim code instead)';
    END IF;
    IF p_method = 'admin_review' THEN
        SELECT "holder_id"
        INTO v_witness
        FROM "pbs"."holder"
        WHERE "public_code" = UPPER(BTRIM(p_witness_code));
        IF v_witness IS NULL
            OR v_witness = v_holder
            OR NULLIF ( BTRIM(p_witness_statement), '' ) IS NULL
        THEN
            RAISE EXCEPTION 'Admin review needs another holder as a witness, and their statement';
        END IF;
    ELSIF p_method <> 'old_account_confirm' THEN
        RAISE EXCEPTION 'Unknown method';
    END IF;

    INSERT INTO "pbs"."migration"
    (
        "holder_id"
        , "from_rider"
        , "to_rider"
        , "method"
        , "witness_holder_id"
        , "witness_statement"
        , "eligible_at"
    )
    VALUES
    (
        v_holder
        , v_from
        , me
        , p_method
        , v_witness
        , p_witness_statement
        , CASE
            WHEN p_method = 'admin_review'
                THEN NOW() + MAKE_INTERVAL(days => CAST ( "pbs"."fn_setting"('migration_admin_wait_days') #>> '{}' AS INT ))
          END
    )
    RETURNING "migration_id"
    INTO v_id;

    PERFORM "pbs"."fn_notify"(v_from, 'pbs_migration_requested',
        JSONB_BUILD_OBJECT('migration_id', v_id, 'method', p_method));
    RETURN v_id;
END $$;

-- The old account says yes (or no).
CREATE OR REPLACE FUNCTION "public"."fn_pbs_answer_migration"
(
    p_migration UUID
    , p_confirm BOOLEAN
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me UUID := "fn_require_me"();
    m  "pbs"."migration";
BEGIN
    SELECT *
    INTO m
    FROM "pbs"."migration"
    WHERE "migration_id" = p_migration
    FOR UPDATE;
    IF NOT FOUND
        OR m."status" <> 'pending'
        OR m."from_rider" <> me
    THEN
        RAISE EXCEPTION 'No pending migration for your profile';
    END IF;
    IF p_confirm THEN
        PERFORM "pbs"."fn_complete_migration"(p_migration, 'migration_confirmed', me);
    ELSE
        UPDATE "pbs"."migration"
        SET
            "status" = 'rejected'
            , "decided_by" = me
            , "closed_at" = NOW()
            , "decision_note" = 'declined by current account'
        WHERE "migration_id" = p_migration;
        PERFORM "pbs"."fn_notify"(m."to_rider", 'pbs_migration_rejected', JSONB_BUILD_OBJECT('migration_id', p_migration));
    END IF;
END $$;

-- Admin decision when the old account can't answer. Role and wait come from pbs.setting.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_decide_migration"
(
    p_migration UUID
    , p_approve BOOLEAN
    , p_note TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me UUID := "fn_require_me"();
    m  "pbs"."migration";
BEGIN
    IF NOT "pbs"."fn_has_role"(me, CAST ( "pbs"."fn_setting"('migration_admin_role') #>> '{}' AS "pbs"."staff_role" )) THEN
        RAISE EXCEPTION 'Not allowed to decide migrations' USING ERRCODE = '42501';
    END IF;
    SELECT *
    INTO m
    FROM "pbs"."migration"
    WHERE "migration_id" = p_migration
    FOR UPDATE;
    IF NOT FOUND
        OR m."status" <> 'pending'
        OR m."method" <> 'admin_review'
    THEN
        RAISE EXCEPTION 'No pending admin-review migration with that id';
    END IF;
    IF me IN (m."from_rider", m."to_rider") THEN
        RAISE EXCEPTION 'You cannot decide your own migration';
    END IF;
    IF p_approve THEN
        IF NOW() < m."eligible_at" THEN
            RAISE EXCEPTION 'Waiting period runs until %', m."eligible_at";
        END IF;
        UPDATE "pbs"."migration"
        SET "decision_note" = p_note
        WHERE "migration_id" = p_migration;
        PERFORM "pbs"."fn_complete_migration"(p_migration, 'migration_admin', me);
    ELSE
        UPDATE "pbs"."migration"
        SET
            "status" = 'rejected'
            , "decided_by" = me
            , "decision_note" = p_note
            , "closed_at" = NOW()
        WHERE "migration_id" = p_migration;
        PERFORM "pbs"."fn_notify"(m."to_rider", 'pbs_migration_rejected', JSONB_BUILD_OBJECT('migration_id', p_migration));
    END IF;
END $$;

-- =============================================================================
-- PUBLIC API — reading
-- =============================================================================

-- My own awards at every stage (partials included).
CREATE OR REPLACE FUNCTION "public"."fn_pbs_my_awards"()
RETURNS TABLE
(
    "award_id" UUID
    , "accomplishment_code" TEXT
    , "accomplishment" TEXT
    , "vibe" TEXT
    , "stage" TEXT
    , "witness_count" BIGINT
    , "witnesses_required" SMALLINT
    , "serial" TEXT
    , "performed_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs
AS $$
    SELECT
        "award_id"
        , "accomplishment_code"
        , "accomplishment"
        , "vibe"
        , "stage"
        , "witness_count"
        , "witnesses_required"
        , "serial"
        , "performed_at"
    FROM "pbs"."vw_award_status"
    WHERE "holder_id" = "pbs"."fn_holder_of"("fn_require_me"())
    ORDER BY
        "performed_at" DESC;
$$;

-- Propers on a LotDaze profile (only stamped, non-voided ones; respects blocks).
CREATE OR REPLACE FUNCTION "public"."fn_rider_propers"
(
    p_rider UUID
)
RETURNS TABLE
(
    "holder_code" TEXT
    , "accomplishment_code" TEXT
    , "accomplishment" TEXT
    , "vibe" TEXT
    , "kind" TEXT
    , "season_label" TEXT
    , "serial" TEXT
    , "stamped_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs
AS $$
    SELECT
        "vw_award_status"."holder_code"
        , "vw_award_status"."accomplishment_code"
        , "vw_award_status"."accomplishment"
        , "vw_award_status"."vibe"
        , "vw_award_status"."kind"
        , "vw_award_status"."season_label"
        , "vw_award_status"."serial"
        , "vw_award_status"."stamped_at"
    FROM "pbs"."vw_award_status"
    WHERE
        "vw_award_status"."holder_id" = "pbs"."fn_holder_of"(p_rider)
        AND "vw_award_status"."stage" = 'proper'
        AND "fn_me"() IS NOT NULL
        AND NOT "fn_is_blocked"(p_rider, "fn_me"())
    ORDER BY
        "vw_award_status"."stamped_at";
$$;

-- Anyone (no login) can verify a washer.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_verify_washer"
(
    p_serial TEXT
)
RETURNS TABLE
(
    "serial" TEXT
    , "status" TEXT
    , "accomplishment_code" TEXT
    , "accomplishment" TEXT
    , "vibe" TEXT
    , "holder_code" TEXT
    , "holder_name" TEXT
    , "performed_at" TIMESTAMPTZ
    , "area" TEXT
    , "witness_count" BIGINT
    , "stamped_at" TIMESTAMPTZ
    , "voided_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs
AS $$
    SELECT
        "serial"
        , CASE
            WHEN "stage" = 'voided' THEN 'voided'
            ELSE 'valid'
          END
        , "accomplishment_code"
        , "accomplishment"
        , "vibe"
        , "holder_code"
        , "holder_name"
        , "performed_at"
        , "area"
        , "witness_count"
        , "stamped_at"
        , "voided_at"
    FROM "pbs"."vw_award_status"
    WHERE "serial" = UPPER(BTRIM(p_serial));
$$;

-- Anyone can look up a holder's stack (propers only, until we decide on partials).
CREATE OR REPLACE FUNCTION "public"."fn_pbs_holder_stack"
(
    p_holder_code TEXT
)
RETURNS TABLE
(
    "holder_name" TEXT
    , "accomplishment_code" TEXT
    , "accomplishment" TEXT
    , "vibe" TEXT
    , "serial" TEXT
    , "stamped_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs
AS $$
    SELECT
        "holder_name"
        , "accomplishment_code"
        , "accomplishment"
        , "vibe"
        , "serial"
        , "stamped_at"
    FROM "pbs"."vw_award_status"
    WHERE
        "holder_code" = UPPER(BTRIM(p_holder_code))
        AND "stage" = 'proper'
    ORDER BY
        "stamped_at";
$$;

-- The public catalog.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_catalog"()
RETURNS TABLE
(
    "vibe_code" TEXT
    , "vibe" TEXT
    , "code" TEXT
    , "name" TEXT
    , "description" TEXT
    , "kind" TEXT
    , "season_label" TEXT
    , "available_from" DATE
    , "available_until" DATE
    , "evidence_guidance" TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs
AS $$
    SELECT
        "vibe"."code"
        , "vibe"."name"
        , "accomplishment"."code"
        , "accomplishment"."name"
        , "accomplishment"."description"
        , "accomplishment"."kind"
        , "accomplishment"."season_label"
        , "accomplishment"."available_from"
        , "accomplishment"."available_until"
        , "accomplishment"."evidence_guidance"
    FROM
        "pbs"."accomplishment"
        INNER JOIN "pbs"."vibe" ON "vibe"."vibe_id" = "accomplishment"."vibe_id"
    WHERE "accomplishment"."status" = 'active'
    ORDER BY
        "vibe"."sort_order"
        , "accomplishment"."sort_order"
        , "accomplishment"."code";
$$;

-- Latest ledger hash: publish this somewhere outside the database (e.g. the
-- Proper BoltStack site) now and then, so even a database admin can't quietly
-- rewrite history without the published hash stopping matching.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_ledger_head"()
RETURNS TABLE
(
    "seq" BIGINT
    , "entry_hash" TEXT
    , "recorded_at" TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs
AS $$
    SELECT
        "seq"
        , "entry_hash"
        , "recorded_at"
    FROM "pbs"."ledger"
    ORDER BY
        "seq" DESC
    LIMIT 1;
$$;

-- Recompute the whole chain. ok = false points at the first entry that doesn't match.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_verify_ledger"()
RETURNS TABLE
(
    "ok" BOOLEAN
    , "entries" BIGINT
    , "first_bad_seq" BIGINT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    r      "pbs"."ledger";
    v_prev TEXT := 'GENESIS:properboltstack';
    v_n    BIGINT := 0;
BEGIN
    FOR r IN
        SELECT *
        FROM "pbs"."ledger"
        ORDER BY
            "seq"
    LOOP
        v_n := v_n + 1;
        IF r."prev_hash" <> v_prev
            OR r."entry_hash" <> "pbs"."fn_entry_hash"(r."prev_hash", r."seq", r."recorded_at", r."table_name",
                                                       r."operation", r."row_key", r."payload")
        THEN
            RETURN QUERY
            SELECT
                FALSE
                , v_n
                , r."seq";
            RETURN;
        END IF;
        v_prev := r."entry_hash";
    END LOOP;
    RETURN QUERY
    SELECT
        TRUE
        , v_n
        , CAST ( NULL AS BIGINT );
END $$;

-- Public (no login) functions. Everything else needs a signed-in rider.
GRANT EXECUTE ON FUNCTION
    "public"."fn_pbs_verify_washer"(TEXT)
    , "public"."fn_pbs_holder_stack"(TEXT)
    , "public"."fn_pbs_catalog"()
    , "public"."fn_pbs_ledger_head"()
    , "public"."fn_pbs_verify_ledger"()
TO "anon", "authenticated";

-- =============================================================================
-- PUBLIC API — catalog management (PBS admins)
-- =============================================================================
CREATE OR REPLACE FUNCTION "public"."fn_pbs_upsert_vibe"
(
    p_code TEXT
    , p_name TEXT
    , p_description TEXT DEFAULT NULL
    , p_sort SMALLINT DEFAULT 100
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
BEGIN
    IF NOT "pbs"."fn_has_role"("fn_require_me"(), 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    INSERT INTO "pbs"."vibe"
    (
        "code"
        , "name"
        , "description"
        , "sort_order"
    )
    VALUES
    (
        UPPER(p_code)
        , p_name
        , p_description
        , p_sort
    )
    ON CONFLICT ("code") DO UPDATE
    SET
        "name" = EXCLUDED."name"
        , "description" = EXCLUDED."description"
        , "sort_order" = EXCLUDED."sort_order";
END $$;

CREATE OR REPLACE FUNCTION "public"."fn_pbs_upsert_accomplishment"
(
    p_code                  TEXT
    , p_vibe_code           TEXT
    , p_name                TEXT
    , p_description         TEXT DEFAULT NULL
    , p_kind                TEXT DEFAULT 'core'
    , p_season_label        TEXT DEFAULT NULL
    , p_available_from      DATE DEFAULT NULL
    , p_available_until     DATE DEFAULT NULL
    , p_min_witnesses       SMALLINT DEFAULT NULL
    , p_evidence_guidance   TEXT DEFAULT 'Eye witness or video'
    , p_sort                SMALLINT DEFAULT 100
    , p_status              TEXT DEFAULT 'active'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    v_vibe SMALLINT;
BEGIN
    IF NOT "pbs"."fn_has_role"("fn_require_me"(), 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    SELECT "vibe_id"
    INTO v_vibe
    FROM "pbs"."vibe"
    WHERE "code" = UPPER(p_vibe_code);
    IF v_vibe IS NULL THEN
        RAISE EXCEPTION 'Unknown vibe %', p_vibe_code;
    END IF;
    INSERT INTO "pbs"."accomplishment"
    (
        "code"
        , "vibe_id"
        , "name"
        , "description"
        , "kind"
        , "season_label"
        , "available_from"
        , "available_until"
        , "min_witnesses"
        , "evidence_guidance"
        , "sort_order"
        , "status"
    )
    VALUES
    (
        UPPER(p_code)
        , v_vibe
        , p_name
        , p_description
        , p_kind
        , p_season_label
        , p_available_from
        , p_available_until
        , p_min_witnesses
        , p_evidence_guidance
        , p_sort
        , p_status
    )
    ON CONFLICT ("code") DO UPDATE
    SET
        "vibe_id" = EXCLUDED."vibe_id"
        , "name" = EXCLUDED."name"
        , "description" = EXCLUDED."description"
        , "kind" = EXCLUDED."kind"
        , "season_label" = EXCLUDED."season_label"
        , "available_from" = EXCLUDED."available_from"
        , "available_until" = EXCLUDED."available_until"
        , "min_witnesses" = EXCLUDED."min_witnesses"
        , "evidence_guidance" = EXCLUDED."evidence_guidance"
        , "sort_order" = EXCLUDED."sort_order"
        , "status" = EXCLUDED."status"
        , "updated_at" = NOW();
END $$;

-- First PBS admin is granted by hand once (see README "Granting staff").
-- After that, admins grant roles with fn_pbs_grant_role.
CREATE OR REPLACE FUNCTION "public"."fn_pbs_grant_role"
(
    p_rider UUID
    , p_role TEXT
    , p_grant BOOLEAN DEFAULT TRUE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs
AS $$
DECLARE
    me UUID := "fn_require_me"();
BEGIN
    IF NOT "pbs"."fn_has_role"(me, 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    IF p_grant THEN
        INSERT INTO "pbs"."staff"
        (
            "rider_id"
            , "role"
            , "granted_by"
        )
        VALUES
        (
            p_rider
            , CAST ( p_role AS "pbs"."staff_role" )
            , me
        )
        ON CONFLICT ("rider_id", "role") DO UPDATE
        SET
            "revoked_at" = NULL
            , "granted_by" = me
            , "granted_at" = NOW();
    ELSE
        UPDATE "pbs"."staff"
        SET "revoked_at" = NOW()
        WHERE
            "rider_id" = p_rider
            AND "role" = CAST ( p_role AS "pbs"."staff_role" );
    END IF;
END $$;
