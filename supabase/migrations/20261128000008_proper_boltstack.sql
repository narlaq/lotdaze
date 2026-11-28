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

CREATE SCHEMA pbs;
REVOKE ALL ON SCHEMA pbs FROM PUBLIC;

-- -----------------------------------------------------------------------------
-- Tunable rules (see docs/concept.md "Tunable rules — where they live")
-- -----------------------------------------------------------------------------
CREATE TABLE pbs.setting (
    key          text PRIMARY KEY,
    value        jsonb NOT NULL,
    description  text NOT NULL
);
INSERT INTO pbs.setting (key, value, description) VALUES
    ('default_min_witnesses',     '1',           'Witnesses needed when an accomplishment does not set its own min_witnesses'),
    ('migration_admin_role',      '"pbs_admin"', 'pbs.staff role allowed to approve a migration when the old account cannot confirm'),
    ('migration_admin_wait_days', '7',           'Waiting period before an admin-reviewed migration can be approved');

CREATE OR REPLACE FUNCTION pbs.fn_setting(p_key text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pbs, public AS $$
    SELECT value FROM pbs.setting WHERE key = p_key
$$;

-- -----------------------------------------------------------------------------
-- Ledger (append-only, hash-chained)
-- -----------------------------------------------------------------------------
CREATE TABLE pbs.ledger (
    seq          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    recorded_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
    table_name   text NOT NULL,
    operation    text NOT NULL,
    row_key      text NOT NULL,
    actor        uuid,                        -- auth.uid() of whoever caused it
    payload      jsonb NOT NULL,
    prev_hash    text NOT NULL,
    entry_hash   text NOT NULL UNIQUE
);

CREATE OR REPLACE FUNCTION pbs.fn_entry_hash(p_prev text, p_seq bigint, p_at timestamptz, p_table text,
                                             p_op text, p_key text, p_payload jsonb)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
    SELECT encode(sha256(convert_to(
        p_prev || '|' || p_seq || '|' || to_char(p_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') || '|' ||
        p_table || '|' || p_op || '|' || p_key || '|' || p_payload::text, 'UTF8')), 'hex')
$$;

-- Trigger: append the changed row to the ledger. TG_ARGV[0] = key column.
CREATE OR REPLACE FUNCTION pbs.fn_ledger_append()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pbs, public AS $$
DECLARE
    v_prev    text;
    v_seq     bigint;
    v_at      timestamptz := clock_timestamp();
    v_payload jsonb := to_jsonb(NEW) - 'claim_code_hash';     -- never ledger secrets
    v_key     text  := to_jsonb(NEW) ->> TG_ARGV[0];
BEGIN
    PERFORM pg_advisory_xact_lock(hashtext('pbs.ledger'));    -- one writer at a time keeps the chain linear
    SELECT entry_hash INTO v_prev FROM pbs.ledger ORDER BY seq DESC LIMIT 1;
    v_prev := COALESCE(v_prev, 'GENESIS:properboltstack');
    v_seq  := nextval(pg_get_serial_sequence('pbs.ledger', 'seq'));
    INSERT INTO pbs.ledger
        (seq, recorded_at, table_name, operation, row_key, actor, payload, prev_hash, entry_hash)
    OVERRIDING SYSTEM VALUE
    VALUES (v_seq, v_at, TG_TABLE_NAME, TG_OP, v_key, auth.uid(), v_payload, v_prev,
            pbs.fn_entry_hash(v_prev, v_seq, v_at, TG_TABLE_NAME, TG_OP, v_key, v_payload));
    RETURN NEW;
END $$;

-- Trigger: refuse UPDATE/DELETE on append-only tables.
CREATE OR REPLACE FUNCTION pbs.fn_append_only()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'pbs.% is append-only (% refused)', TG_TABLE_NAME, TG_OP;
END $$;
CREATE TRIGGER tr_ledger_append_only BEFORE UPDATE OR DELETE ON pbs.ledger
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();

-- -----------------------------------------------------------------------------
-- Staff: PBS-specific roles, separate from LotDaze platform_staff.
--   pbs_admin — rules on challenges and migrations, manages catalog, can stamp
--   stamper   — issues propers (stamped washers) for witnessed accomplishments
-- -----------------------------------------------------------------------------
CREATE TYPE pbs.staff_role AS ENUM ('pbs_admin', 'stamper');
CREATE TABLE pbs.staff (
    rider_id     uuid NOT NULL REFERENCES public.rider,
    role         pbs.staff_role NOT NULL,
    granted_by   uuid REFERENCES public.rider,
    granted_at   timestamptz NOT NULL DEFAULT now(),
    revoked_at   timestamptz,
    PRIMARY KEY (rider_id, role)
);

CREATE OR REPLACE FUNCTION pbs.fn_has_role(p_rider uuid, p_role pbs.staff_role)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pbs, public AS $$
    SELECT EXISTS (SELECT 1 FROM pbs.staff
                   WHERE rider_id = p_rider AND revoked_at IS NULL
                     AND (role = p_role OR role = 'pbs_admin'))           -- admin can do anything a stamper can
$$;

-- -----------------------------------------------------------------------------
-- Catalog
-- -----------------------------------------------------------------------------
CREATE TABLE pbs.vibe (
    vibe_id      smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code         text NOT NULL UNIQUE CHECK (code ~ '^[A-Z0-9_]{2,30}$'),
    name         text NOT NULL,
    description  text,
    sort_order   smallint NOT NULL DEFAULT 100,
    status       text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'retired'))
);

CREATE TABLE pbs.accomplishment (
    accomplishment_id smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code             text NOT NULL UNIQUE CHECK (code ~ '^[A-Z0-9_]{2,40}$'),
    vibe_id          smallint NOT NULL REFERENCES pbs.vibe,
    name             text NOT NULL,
    description      text,
    kind             text NOT NULL DEFAULT 'core' CHECK (kind IN ('core', 'season', 'limited')),
    season_label     text,                      -- 'Fall 2026 drop', 'Kzoo Lot Day #1'
    available_from   date,                      -- season/limited windows; NULL = always
    available_until  date,
    min_witnesses    smallint CHECK (min_witnesses BETWEEN 1 AND 10),   -- NULL = pbs.setting default
    evidence_guidance text,                     -- 'eye witness or video'
    sort_order       smallint NOT NULL DEFAULT 100,
    status           text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'retired')),
    updated_at       timestamptz NOT NULL DEFAULT now(),
    CHECK (kind = 'core' OR season_label IS NOT NULL),
    CHECK (available_until IS NULL OR available_from IS NULL OR available_until >= available_from)
);

-- -----------------------------------------------------------------------------
-- Holders (accomplishment profiles) and links to LotDaze riders
-- -----------------------------------------------------------------------------
CREATE TABLE pbs.holder (
    holder_id        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    public_code      text NOT NULL UNIQUE,        -- 'PB-3F9A1C07' — printed/shared, used for lookup
    display_name     text NOT NULL CHECK (length(display_name) BETWEEN 2 AND 40),
    claim_code_hash  text,                        -- set when staff create a holder for someone not on the app
    created_via      text NOT NULL CHECK (created_via IN ('self', 'staff')),
    created_by       uuid REFERENCES public.rider,
    status           text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended')),
    created_at       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE pbs.holder_link (
    link_id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    holder_id        uuid NOT NULL REFERENCES pbs.holder,
    rider_id         uuid NOT NULL REFERENCES public.rider,
    link_method      text NOT NULL CHECK (link_method IN
                     ('self_created', 'claim_code', 'migration_confirmed', 'migration_admin', 'admin')),
    linked_at        timestamptz NOT NULL DEFAULT now(),
    unlinked_at      timestamptz,
    unlink_reason    text
);
-- One account per profile, one profile per account — enforced here.
CREATE UNIQUE INDEX ux_holder_link_holder ON pbs.holder_link (holder_id) WHERE unlinked_at IS NULL;
CREATE UNIQUE INDEX ux_holder_link_rider  ON pbs.holder_link (rider_id)  WHERE unlinked_at IS NULL;

CREATE OR REPLACE FUNCTION pbs.fn_holder_of(p_rider uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pbs, public AS $$
    SELECT holder_id FROM pbs.holder_link WHERE rider_id = p_rider AND unlinked_at IS NULL
$$;
CREATE OR REPLACE FUNCTION pbs.fn_rider_of(p_holder uuid)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pbs, public AS $$
    SELECT rider_id FROM pbs.holder_link WHERE holder_id = p_holder AND unlinked_at IS NULL
$$;

-- -----------------------------------------------------------------------------
-- Awards: logged -> witnessed -> proper (stamped) ; voided via challenge
-- -----------------------------------------------------------------------------
CREATE TABLE pbs.award (
    award_id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    holder_id        uuid NOT NULL REFERENCES pbs.holder,
    accomplishment_id smallint NOT NULL REFERENCES pbs.accomplishment,
    performed_at     timestamptz NOT NULL,
    event_id         uuid REFERENCES public.event ON DELETE SET NULL,
    area             text,                        -- city-level only: 'Portage, MI'
    evidence_kind    text NOT NULL CHECK (evidence_kind IN ('eyewitness', 'video', 'both')),
    evidence_url     text,
    note             text CHECK (length(note) <= 500),
    logged_by        uuid NOT NULL REFERENCES public.rider,
    logged_at        timestamptz NOT NULL DEFAULT now(),
    CHECK (evidence_kind = 'eyewitness' OR evidence_url IS NOT NULL)
);
CREATE INDEX ix_award_holder ON pbs.award (holder_id);

CREATE TABLE pbs.award_witness (
    award_id          uuid NOT NULL REFERENCES pbs.award,
    witness_holder_id uuid NOT NULL REFERENCES pbs.holder,
    statement         text CHECK (length(statement) <= 500),
    entered_via       text NOT NULL CHECK (entered_via IN ('app', 'staff_entry')),
    recorded_by       uuid NOT NULL REFERENCES public.rider,
    attested_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (award_id, witness_holder_id)
);

-- The proper: the stamped washer. One per award; serial is what's engraved.
CREATE TABLE pbs.proper (
    award_id         uuid PRIMARY KEY REFERENCES pbs.award,
    serial           text NOT NULL UNIQUE CHECK (serial ~ '^[A-Z0-9-]{4,24}$'),
    stamper_id       uuid NOT NULL REFERENCES public.rider,
    material         text NOT NULL DEFAULT 'steel' CHECK (material IN ('steel', 'printed', 'other')),
    stamped_at       timestamptz NOT NULL DEFAULT now(),
    notes            text
);

CREATE TABLE pbs.challenge (
    challenge_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    award_id         uuid NOT NULL REFERENCES pbs.award,
    raised_by        uuid NOT NULL REFERENCES public.rider,
    reason           text NOT NULL CHECK (length(reason) BETWEEN 10 AND 2000),
    evidence_url     text,
    status           text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'upheld', 'dismissed')),
    ruling           text,
    ruled_by         uuid REFERENCES public.rider,
    ruled_at         timestamptz,
    created_at       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE pbs.void (
    award_id         uuid PRIMARY KEY REFERENCES pbs.award,
    challenge_id     uuid NOT NULL REFERENCES pbs.challenge,
    voided_by        uuid NOT NULL REFERENCES public.rider,
    voided_at        timestamptz NOT NULL DEFAULT now()
);

-- -----------------------------------------------------------------------------
-- Migrations (moving a holder to a different LotDaze account)
-- -----------------------------------------------------------------------------
CREATE TABLE pbs.migration (
    migration_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    holder_id        uuid NOT NULL REFERENCES pbs.holder,
    from_rider       uuid NOT NULL REFERENCES public.rider,
    to_rider         uuid NOT NULL REFERENCES public.rider,
    method           text NOT NULL CHECK (method IN ('old_account_confirm', 'admin_review')),
    status           text NOT NULL DEFAULT 'pending'
                     CHECK (status IN ('pending', 'completed', 'rejected', 'canceled')),
    witness_holder_id uuid REFERENCES pbs.holder,  -- someone who knows them, for admin_review
    witness_statement text,
    eligible_at      timestamptz,                 -- admin_review: earliest approval time
    decided_by       uuid REFERENCES public.rider,
    decision_note    text,
    requested_at     timestamptz NOT NULL DEFAULT now(),
    closed_at        timestamptz,
    CHECK (from_rider <> to_rider),
    CHECK (method <> 'admin_review' OR (witness_holder_id IS NOT NULL AND witness_statement IS NOT NULL
                                        AND eligible_at IS NOT NULL))
);
CREATE UNIQUE INDEX ux_migration_one_open ON pbs.migration (holder_id) WHERE status = 'pending';

-- -----------------------------------------------------------------------------
-- Wire every table to the ledger; lock the append-only ones.
-- -----------------------------------------------------------------------------
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.setting        FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('key');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.staff          FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('rider_id');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.vibe           FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('code');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.accomplishment FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('code');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.holder         FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('holder_id');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.holder_link    FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('link_id');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.award          FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('award_id');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.award_witness  FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('award_id');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.proper         FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('award_id');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.challenge      FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('challenge_id');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.void           FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('award_id');
CREATE TRIGGER tr_ledger AFTER INSERT OR UPDATE ON pbs.migration      FOR EACH ROW EXECUTE FUNCTION pbs.fn_ledger_append('migration_id');

CREATE TRIGGER tr_append_only BEFORE UPDATE OR DELETE ON pbs.award         FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_append_only BEFORE UPDATE OR DELETE ON pbs.award_witness FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_append_only BEFORE UPDATE OR DELETE ON pbs.proper        FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_append_only BEFORE UPDATE OR DELETE ON pbs.void          FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_no_delete   BEFORE DELETE ON pbs.holder      FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_no_delete   BEFORE DELETE ON pbs.holder_link FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_no_delete   BEFORE DELETE ON pbs.challenge   FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_no_delete   BEFORE DELETE ON pbs.migration   FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();

-- Lock the schema down: nothing in pbs is reachable by API roles directly.
DO $$
DECLARE t text;
BEGIN
    FOR t IN SELECT tablename FROM pg_tables WHERE schemaname = 'pbs' LOOP
        EXECUTE format('ALTER TABLE pbs.%I ENABLE ROW LEVEL SECURITY', t);
        EXECUTE format('REVOKE ALL ON pbs.%I FROM PUBLIC, anon, authenticated', t);
    END LOOP;
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA pbs FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- Status view (internal): every award with its stage.
-- -----------------------------------------------------------------------------
CREATE VIEW pbs.vw_award_status AS
SELECT
    a.award_id,
    a.holder_id,
    h.public_code                 AS holder_code,
    h.display_name                AS holder_name,
    ac.code                       AS accomplishment_code,
    ac.name                       AS accomplishment,
    v.code                        AS vibe_code,
    v.name                        AS vibe,
    ac.kind,
    ac.season_label,
    a.performed_at,
    a.event_id,
    a.area,
    a.evidence_kind,
    (SELECT count(*) FROM pbs.award_witness w WHERE w.award_id = a.award_id) AS witness_count,
    COALESCE(ac.min_witnesses, (pbs.fn_setting('default_min_witnesses') #>> '{}')::smallint) AS witnesses_required,
    p.serial,
    p.stamped_at,
    p.stamper_id,
    vd.voided_at,
    CASE
        WHEN vd.award_id IS NOT NULL THEN 'voided'
        WHEN p.award_id  IS NOT NULL THEN 'proper'
        WHEN (SELECT count(*) FROM pbs.award_witness w WHERE w.award_id = a.award_id)
             >= COALESCE(ac.min_witnesses, (pbs.fn_setting('default_min_witnesses') #>> '{}')::smallint)
             THEN 'witnessed'
        ELSE 'logged'
    END AS stage
FROM pbs.award a
JOIN pbs.holder h          ON h.holder_id = a.holder_id
JOIN pbs.accomplishment ac ON ac.accomplishment_id = a.accomplishment_id
JOIN pbs.vibe v            ON v.vibe_id = ac.vibe_id
LEFT JOIN pbs.proper p     ON p.award_id = a.award_id
LEFT JOIN pbs.void vd      ON vd.award_id = a.award_id;
REVOKE ALL ON pbs.vw_award_status FROM PUBLIC, anon, authenticated;

-- =============================================================================
-- Notifications (minimal; used by PBS migrations now, events/chat later)
-- =============================================================================
CREATE TABLE public.notification (
    notification_id  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    rider_id         uuid NOT NULL REFERENCES public.rider ON DELETE CASCADE,
    kind             text NOT NULL,
    payload          jsonb NOT NULL DEFAULT '{}',
    created_at       timestamptz NOT NULL DEFAULT now(),
    read_at          timestamptz
);
CREATE INDEX ix_notification_rider ON public.notification (rider_id, created_at DESC);
ALTER TABLE public.notification ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_notification_own ON public.notification FOR SELECT TO authenticated
    USING (rider_id = fn_me());
CREATE POLICY p_notification_mark_read ON public.notification FOR UPDATE TO authenticated
    USING (rider_id = fn_me()) WITH CHECK (rider_id = fn_me());
REVOKE UPDATE ON public.notification FROM authenticated;
GRANT UPDATE (read_at) ON public.notification TO authenticated;

CREATE OR REPLACE FUNCTION pbs.fn_notify(p_rider uuid, p_kind text, p_payload jsonb)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = pbs, public AS $$
    INSERT INTO public.notification (rider_id, kind, payload) VALUES (p_rider, p_kind, p_payload)
$$;

-- =============================================================================
-- Internal helpers
-- =============================================================================
CREATE OR REPLACE FUNCTION pbs.fn_new_code(p_prefix text, p_len int)
RETURNS text LANGUAGE sql VOLATILE AS $$
    SELECT p_prefix || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, p_len))
$$;

CREATE OR REPLACE FUNCTION pbs.fn_hash_claim(p_code text)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
    SELECT encode(sha256(convert_to('pbs-claim|' || upper(btrim(p_code)), 'UTF8')), 'hex')
$$;

-- Complete a migration: archive the old link, create the new one, tell both sides.
CREATE OR REPLACE FUNCTION pbs.fn_complete_migration(p_migration uuid, p_method text, p_decider uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pbs, public AS $$
DECLARE m pbs.migration;
BEGIN
    SELECT * INTO m FROM pbs.migration WHERE migration_id = p_migration FOR UPDATE;
    UPDATE pbs.holder_link SET unlinked_at = now(), unlink_reason = 'migrated'
    WHERE holder_id = m.holder_id AND unlinked_at IS NULL;
    INSERT INTO pbs.holder_link (holder_id, rider_id, link_method) VALUES (m.holder_id, m.to_rider, p_method);
    UPDATE pbs.migration SET status = 'completed', decided_by = p_decider, closed_at = now()
    WHERE migration_id = p_migration;
    PERFORM pbs.fn_notify(m.from_rider, 'pbs_migration_completed',
        jsonb_build_object('migration_id', m.migration_id, 'direction', 'moved_away'));
    PERFORM pbs.fn_notify(m.to_rider, 'pbs_migration_completed',
        jsonb_build_object('migration_id', m.migration_id, 'direction', 'moved_here'));
END $$;
REVOKE ALL ON FUNCTION pbs.fn_complete_migration(uuid, text, uuid) FROM PUBLIC;

-- =============================================================================
-- PUBLIC API — holders and linking
-- =============================================================================

-- Rider makes their own PBS profile (if they don't already have one linked).
CREATE OR REPLACE FUNCTION public.fn_pbs_create_my_holder(p_display_name text)
RETURNS TABLE (holder_id uuid, public_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me(); h pbs.holder;
BEGIN
    IF pbs.fn_holder_of(me) IS NOT NULL THEN
        RAISE EXCEPTION 'You already have a Proper BoltStack profile linked';
    END IF;
    INSERT INTO pbs.holder (public_code, display_name, created_via, created_by)
    VALUES (pbs.fn_new_code('PB-', 8), p_display_name, 'self', me) RETURNING * INTO h;
    INSERT INTO pbs.holder_link (holder_id, rider_id, link_method) VALUES (h.holder_id, me, 'self_created');
    RETURN QUERY SELECT h.holder_id, h.public_code;
END $$;

-- Staff create a profile for someone at a lot day who isn't on the app.
-- The claim code is shown ONCE (write it on the card); only its hash is stored.
CREATE OR REPLACE FUNCTION public.fn_pbs_staff_create_holder(p_display_name text)
RETURNS TABLE (holder_id uuid, public_code text, claim_code text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me(); h pbs.holder; v_claim text := pbs.fn_new_code('', 10);
BEGIN
    IF NOT pbs.fn_has_role(me, 'stamper') THEN
        RAISE EXCEPTION 'PBS staff only' USING ERRCODE = '42501';
    END IF;
    INSERT INTO pbs.holder (public_code, display_name, claim_code_hash, created_via, created_by)
    VALUES (pbs.fn_new_code('PB-', 8), p_display_name, pbs.fn_hash_claim(v_claim), 'staff', me)
    RETURNING * INTO h;
    RETURN QUERY SELECT h.holder_id, h.public_code, v_claim;
END $$;

-- Rider claims a staff-created profile with its code.
CREATE OR REPLACE FUNCTION public.fn_pbs_claim_holder(p_public_code text, p_claim_code text)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me(); h pbs.holder;
BEGIN
    IF pbs.fn_holder_of(me) IS NOT NULL THEN
        RAISE EXCEPTION 'You already have a Proper BoltStack profile linked';
    END IF;
    SELECT * INTO h FROM pbs.holder WHERE public_code = upper(btrim(p_public_code)) FOR UPDATE;
    IF NOT FOUND OR h.claim_code_hash IS NULL OR h.claim_code_hash <> pbs.fn_hash_claim(p_claim_code)
       OR pbs.fn_rider_of(h.holder_id) IS NOT NULL THEN
        RAISE EXCEPTION 'Code not valid';                      -- one message for every failure
    END IF;
    INSERT INTO pbs.holder_link (holder_id, rider_id, link_method) VALUES (h.holder_id, me, 'claim_code');
    UPDATE pbs.holder SET claim_code_hash = NULL WHERE holder_id = h.holder_id;   -- single use
    RETURN h.holder_id;
END $$;

-- =============================================================================
-- PUBLIC API — accomplishments
-- =============================================================================

-- Log an accomplishment. For yourself, or for a friend you saw do it — in that
-- case you're automatically the first witness. Staff can log for anyone.
CREATE OR REPLACE FUNCTION public.fn_pbs_log_award(
    p_accomplishment_code text,
    p_performed_at        timestamptz,
    p_evidence_kind       text DEFAULT 'eyewitness',
    p_evidence_url        text DEFAULT NULL,
    p_for_holder_code     text DEFAULT NULL,      -- NULL = me
    p_event_id            uuid DEFAULT NULL,
    p_area                text DEFAULT NULL,
    p_note                text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE
    me        uuid := fn_require_me();
    my_holder uuid := pbs.fn_holder_of(me);
    v_holder  uuid;
    ac        pbs.accomplishment;
    v_award   uuid;
BEGIN
    IF p_for_holder_code IS NULL THEN
        IF my_holder IS NULL THEN RAISE EXCEPTION 'Create your Proper BoltStack profile first'; END IF;
        v_holder := my_holder;
    ELSE
        SELECT holder_id INTO v_holder FROM pbs.holder
        WHERE public_code = upper(btrim(p_for_holder_code)) AND status = 'active';
        IF v_holder IS NULL THEN RAISE EXCEPTION 'Holder not found'; END IF;
        -- Logging for someone else: you need your own profile (you become a witness), or be staff.
        IF my_holder IS NULL AND NOT pbs.fn_has_role(me, 'stamper') THEN
            RAISE EXCEPTION 'Create your Proper BoltStack profile to log for a friend';
        END IF;
    END IF;

    SELECT * INTO ac FROM pbs.accomplishment WHERE code = upper(btrim(p_accomplishment_code));
    IF NOT FOUND OR ac.status <> 'active' THEN RAISE EXCEPTION 'Unknown accomplishment'; END IF;
    IF p_performed_at > now() + interval '1 hour' THEN RAISE EXCEPTION 'That is in the future'; END IF;
    IF (ac.available_from  IS NOT NULL AND p_performed_at::date < ac.available_from)
    OR (ac.available_until IS NOT NULL AND p_performed_at::date > ac.available_until) THEN
        RAISE EXCEPTION '% was only available % to %', ac.name, ac.available_from, ac.available_until;
    END IF;
    IF EXISTS (SELECT 1 FROM pbs.vw_award_status
               WHERE holder_id = v_holder AND accomplishment_code = ac.code AND stage <> 'voided') THEN
        RAISE EXCEPTION 'Already logged for this holder';
    END IF;

    INSERT INTO pbs.award (holder_id, accomplishment_id, performed_at, event_id, area,
                           evidence_kind, evidence_url, note, logged_by)
    VALUES (v_holder, ac.accomplishment_id, p_performed_at, p_event_id, p_area,
            p_evidence_kind, p_evidence_url, p_note, me)
    RETURNING award_id INTO v_award;

    -- Logged it for someone else with your own profile -> you're a witness.
    IF my_holder IS NOT NULL AND my_holder <> v_holder THEN
        INSERT INTO pbs.award_witness (award_id, witness_holder_id, entered_via, recorded_by)
        VALUES (v_award, my_holder, 'app', me);
    END IF;
    RETURN v_award;
END $$;

-- "I saw it." Witnesses need their own PBS profile and can't witness their own.
CREATE OR REPLACE FUNCTION public.fn_pbs_witness(p_award uuid, p_statement text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE
    me        uuid := fn_require_me();
    my_holder uuid := pbs.fn_holder_of(me);
    s         record;
BEGIN
    IF my_holder IS NULL THEN RAISE EXCEPTION 'Create your Proper BoltStack profile to witness'; END IF;
    SELECT * INTO s FROM pbs.vw_award_status WHERE award_id = p_award;
    IF NOT FOUND THEN RAISE EXCEPTION 'Award not found'; END IF;
    IF s.holder_id = my_holder THEN RAISE EXCEPTION 'You cannot witness your own accomplishment'; END IF;
    IF s.stage = 'voided' THEN RAISE EXCEPTION 'This award was voided'; END IF;
    INSERT INTO pbs.award_witness (award_id, witness_holder_id, statement, entered_via, recorded_by)
    VALUES (p_award, my_holder, p_statement, 'app', me)
    ON CONFLICT DO NOTHING;
END $$;

-- Staff record a witness who told them in person (e.g. at the stamping table).
CREATE OR REPLACE FUNCTION public.fn_pbs_staff_record_witness(p_award uuid, p_witness_code text, p_statement text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me(); v_witness uuid; s record;
BEGIN
    IF NOT pbs.fn_has_role(me, 'stamper') THEN RAISE EXCEPTION 'PBS staff only' USING ERRCODE = '42501'; END IF;
    SELECT holder_id INTO v_witness FROM pbs.holder WHERE public_code = upper(btrim(p_witness_code));
    IF v_witness IS NULL THEN RAISE EXCEPTION 'Witness holder not found'; END IF;
    SELECT * INTO s FROM pbs.vw_award_status WHERE award_id = p_award;
    IF NOT FOUND OR s.stage = 'voided' THEN RAISE EXCEPTION 'Award not found'; END IF;
    IF s.holder_id = v_witness THEN RAISE EXCEPTION 'A holder cannot witness their own accomplishment'; END IF;
    IF NULLIF(btrim(p_statement), '') IS NULL THEN RAISE EXCEPTION 'Record what the witness said'; END IF;
    INSERT INTO pbs.award_witness (award_id, witness_holder_id, statement, entered_via, recorded_by)
    VALUES (p_award, v_witness, p_statement, 'staff_entry', me)
    ON CONFLICT DO NOTHING;
END $$;

-- Stamper issues the proper (the engraved washer). Makes the award fully valid.
CREATE OR REPLACE FUNCTION public.fn_pbs_stamp(p_award uuid, p_serial text, p_material text DEFAULT 'steel')
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me(); s record;
BEGIN
    IF NOT pbs.fn_has_role(me, 'stamper') THEN RAISE EXCEPTION 'Stampers only' USING ERRCODE = '42501'; END IF;
    SELECT * INTO s FROM pbs.vw_award_status WHERE award_id = p_award;
    IF NOT FOUND THEN RAISE EXCEPTION 'Award not found'; END IF;
    IF s.holder_id = pbs.fn_holder_of(me) THEN RAISE EXCEPTION 'You cannot stamp your own proper'; END IF;
    IF s.stage = 'proper' THEN RAISE EXCEPTION 'Already stamped (serial %)', s.serial; END IF;
    IF s.stage = 'voided' THEN RAISE EXCEPTION 'This award was voided'; END IF;
    IF s.stage = 'logged' THEN
        RAISE EXCEPTION 'Needs % witness(es) before stamping; has %', s.witnesses_required, s.witness_count;
    END IF;
    INSERT INTO pbs.proper (award_id, serial, stamper_id, material)
    VALUES (p_award, upper(btrim(p_serial)), me, p_material);
    RETURN upper(btrim(p_serial));
END $$;

-- =============================================================================
-- PUBLIC API — challenges
-- =============================================================================
CREATE OR REPLACE FUNCTION public.fn_pbs_challenge(p_award uuid, p_reason text, p_evidence_url text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me(); v_id uuid;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pbs.award WHERE award_id = p_award) THEN RAISE EXCEPTION 'Award not found'; END IF;
    INSERT INTO pbs.challenge (award_id, raised_by, reason, evidence_url)
    VALUES (p_award, me, p_reason, p_evidence_url) RETURNING challenge_id INTO v_id;
    RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION public.fn_pbs_rule_challenge(p_challenge uuid, p_uphold boolean, p_ruling text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me(); c pbs.challenge;
BEGIN
    IF NOT pbs.fn_has_role(me, 'pbs_admin') THEN RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501'; END IF;
    SELECT * INTO c FROM pbs.challenge WHERE challenge_id = p_challenge FOR UPDATE;
    IF NOT FOUND OR c.status <> 'open' THEN RAISE EXCEPTION 'No open challenge with that id'; END IF;
    IF NULLIF(btrim(p_ruling), '') IS NULL THEN RAISE EXCEPTION 'Write the ruling'; END IF;
    UPDATE pbs.challenge SET status = CASE WHEN p_uphold THEN 'upheld' ELSE 'dismissed' END,
                             ruling = p_ruling, ruled_by = me, ruled_at = now()
    WHERE challenge_id = p_challenge;
    IF p_uphold THEN
        INSERT INTO pbs.void (award_id, challenge_id, voided_by) VALUES (c.award_id, c.challenge_id, me)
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
CREATE OR REPLACE FUNCTION public.fn_pbs_request_migration(
    p_holder_code      text,
    p_method           text,
    p_witness_code     text DEFAULT NULL,
    p_witness_statement text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE
    me        uuid := fn_require_me();
    v_holder  uuid;
    v_from    uuid;
    v_witness uuid;
    v_id      uuid;
BEGIN
    IF pbs.fn_holder_of(me) IS NOT NULL THEN
        RAISE EXCEPTION 'This account already has a Proper BoltStack profile linked';
    END IF;
    SELECT holder_id INTO v_holder FROM pbs.holder WHERE public_code = upper(btrim(p_holder_code));
    v_from := pbs.fn_rider_of(v_holder);
    IF v_holder IS NULL OR v_from IS NULL THEN
        RAISE EXCEPTION 'Holder not found or not linked to an account (use its claim code instead)';
    END IF;
    IF p_method = 'admin_review' THEN
        SELECT holder_id INTO v_witness FROM pbs.holder WHERE public_code = upper(btrim(p_witness_code));
        IF v_witness IS NULL OR v_witness = v_holder OR NULLIF(btrim(p_witness_statement), '') IS NULL THEN
            RAISE EXCEPTION 'Admin review needs another holder as a witness, and their statement';
        END IF;
    ELSIF p_method <> 'old_account_confirm' THEN
        RAISE EXCEPTION 'Unknown method';
    END IF;

    INSERT INTO pbs.migration (holder_id, from_rider, to_rider, method, witness_holder_id, witness_statement, eligible_at)
    VALUES (v_holder, v_from, me, p_method, v_witness, p_witness_statement,
            CASE WHEN p_method = 'admin_review'
                 THEN now() + make_interval(days => (pbs.fn_setting('migration_admin_wait_days') #>> '{}')::int) END)
    RETURNING migration_id INTO v_id;

    PERFORM pbs.fn_notify(v_from, 'pbs_migration_requested',
        jsonb_build_object('migration_id', v_id, 'method', p_method));
    RETURN v_id;
END $$;

-- The old account says yes (or no).
CREATE OR REPLACE FUNCTION public.fn_pbs_answer_migration(p_migration uuid, p_confirm boolean)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me(); m pbs.migration;
BEGIN
    SELECT * INTO m FROM pbs.migration WHERE migration_id = p_migration FOR UPDATE;
    IF NOT FOUND OR m.status <> 'pending' OR m.from_rider <> me THEN
        RAISE EXCEPTION 'No pending migration for your profile';
    END IF;
    IF p_confirm THEN
        PERFORM pbs.fn_complete_migration(p_migration, 'migration_confirmed', me);
    ELSE
        UPDATE pbs.migration SET status = 'rejected', decided_by = me, closed_at = now(),
                                 decision_note = 'declined by current account'
        WHERE migration_id = p_migration;
        PERFORM pbs.fn_notify(m.to_rider, 'pbs_migration_rejected', jsonb_build_object('migration_id', p_migration));
    END IF;
END $$;

-- Admin decision when the old account can't answer. Role and wait come from pbs.setting.
CREATE OR REPLACE FUNCTION public.fn_pbs_decide_migration(p_migration uuid, p_approve boolean, p_note text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me(); m pbs.migration;
BEGIN
    IF NOT pbs.fn_has_role(me, (pbs.fn_setting('migration_admin_role') #>> '{}')::pbs.staff_role) THEN
        RAISE EXCEPTION 'Not allowed to decide migrations' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO m FROM pbs.migration WHERE migration_id = p_migration FOR UPDATE;
    IF NOT FOUND OR m.status <> 'pending' OR m.method <> 'admin_review' THEN
        RAISE EXCEPTION 'No pending admin-review migration with that id';
    END IF;
    IF me IN (m.from_rider, m.to_rider) THEN RAISE EXCEPTION 'You cannot decide your own migration'; END IF;
    IF p_approve THEN
        IF now() < m.eligible_at THEN
            RAISE EXCEPTION 'Waiting period runs until %', m.eligible_at;
        END IF;
        UPDATE pbs.migration SET decision_note = p_note WHERE migration_id = p_migration;
        PERFORM pbs.fn_complete_migration(p_migration, 'migration_admin', me);
    ELSE
        UPDATE pbs.migration SET status = 'rejected', decided_by = me, decision_note = p_note, closed_at = now()
        WHERE migration_id = p_migration;
        PERFORM pbs.fn_notify(m.to_rider, 'pbs_migration_rejected', jsonb_build_object('migration_id', p_migration));
    END IF;
END $$;

-- =============================================================================
-- PUBLIC API — reading
-- =============================================================================

-- My own awards at every stage (partials included).
CREATE OR REPLACE FUNCTION public.fn_pbs_my_awards()
RETURNS TABLE (award_id uuid, accomplishment_code text, accomplishment text, vibe text, stage text,
               witness_count bigint, witnesses_required smallint, serial text, performed_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pbs AS $$
    SELECT award_id, accomplishment_code, accomplishment, vibe, stage,
           witness_count, witnesses_required, serial, performed_at
    FROM pbs.vw_award_status
    WHERE holder_id = pbs.fn_holder_of(fn_require_me())
    ORDER BY performed_at DESC
$$;

-- Propers on a LotDaze profile (only stamped, non-voided ones; respects blocks).
CREATE OR REPLACE FUNCTION public.fn_rider_propers(p_rider uuid)
RETURNS TABLE (holder_code text, accomplishment_code text, accomplishment text, vibe text,
               kind text, season_label text, serial text, stamped_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pbs AS $$
    SELECT s.holder_code, s.accomplishment_code, s.accomplishment, s.vibe, s.kind, s.season_label,
           s.serial, s.stamped_at
    FROM pbs.vw_award_status s
    WHERE s.holder_id = pbs.fn_holder_of(p_rider)
      AND s.stage = 'proper'
      AND fn_me() IS NOT NULL
      AND NOT fn_is_blocked(p_rider, fn_me())
    ORDER BY s.stamped_at
$$;

-- Anyone (no login) can verify a washer.
CREATE OR REPLACE FUNCTION public.fn_pbs_verify_washer(p_serial text)
RETURNS TABLE (serial text, status text, accomplishment_code text, accomplishment text, vibe text,
               holder_code text, holder_name text, performed_at timestamptz, area text,
               witness_count bigint, stamped_at timestamptz, voided_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pbs AS $$
    SELECT serial, CASE WHEN stage = 'voided' THEN 'voided' ELSE 'valid' END,
           accomplishment_code, accomplishment, vibe, holder_code, holder_name,
           performed_at, area, witness_count, stamped_at, voided_at
    FROM pbs.vw_award_status
    WHERE serial = upper(btrim(p_serial))
$$;

-- Anyone can look up a holder's stack (propers only, until we decide on partials).
CREATE OR REPLACE FUNCTION public.fn_pbs_holder_stack(p_holder_code text)
RETURNS TABLE (holder_name text, accomplishment_code text, accomplishment text, vibe text,
               serial text, stamped_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pbs AS $$
    SELECT holder_name, accomplishment_code, accomplishment, vibe, serial, stamped_at
    FROM pbs.vw_award_status
    WHERE holder_code = upper(btrim(p_holder_code)) AND stage = 'proper'
    ORDER BY stamped_at
$$;

-- The public catalog.
CREATE OR REPLACE FUNCTION public.fn_pbs_catalog()
RETURNS TABLE (vibe_code text, vibe text, code text, name text, description text, kind text,
               season_label text, available_from date, available_until date, evidence_guidance text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pbs AS $$
    SELECT v.code, v.name, a.code, a.name, a.description, a.kind, a.season_label,
           a.available_from, a.available_until, a.evidence_guidance
    FROM pbs.accomplishment a JOIN pbs.vibe v ON v.vibe_id = a.vibe_id
    WHERE a.status = 'active'
    ORDER BY v.sort_order, a.sort_order, a.code
$$;

-- Latest ledger hash: publish this somewhere outside the database (e.g. the
-- Proper BoltStack site) now and then, so even a database admin can't quietly
-- rewrite history without the published hash stopping matching.
CREATE OR REPLACE FUNCTION public.fn_pbs_ledger_head()
RETURNS TABLE (seq bigint, entry_hash text, recorded_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pbs AS $$
    SELECT seq, entry_hash, recorded_at FROM pbs.ledger ORDER BY seq DESC LIMIT 1
$$;

-- Recompute the whole chain. ok = false points at the first entry that doesn't match.
CREATE OR REPLACE FUNCTION public.fn_pbs_verify_ledger()
RETURNS TABLE (ok boolean, entries bigint, first_bad_seq bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE
    r      pbs.ledger;
    v_prev text := 'GENESIS:properboltstack';
    v_n    bigint := 0;
BEGIN
    FOR r IN SELECT * FROM pbs.ledger ORDER BY seq LOOP
        v_n := v_n + 1;
        IF r.prev_hash <> v_prev
           OR r.entry_hash <> pbs.fn_entry_hash(r.prev_hash, r.seq, r.recorded_at, r.table_name,
                                               r.operation, r.row_key, r.payload) THEN
            RETURN QUERY SELECT false, v_n, r.seq;
            RETURN;
        END IF;
        v_prev := r.entry_hash;
    END LOOP;
    RETURN QUERY SELECT true, v_n, NULL::bigint;
END $$;

-- Public (no login) functions. Everything else needs a signed-in rider.
GRANT EXECUTE ON FUNCTION public.fn_pbs_verify_washer(text), public.fn_pbs_holder_stack(text),
                          public.fn_pbs_catalog(), public.fn_pbs_ledger_head(), public.fn_pbs_verify_ledger()
    TO anon, authenticated;

-- =============================================================================
-- PUBLIC API — catalog management (PBS admins)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.fn_pbs_upsert_vibe(p_code text, p_name text, p_description text DEFAULT NULL,
                                                     p_sort smallint DEFAULT 100)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
BEGIN
    IF NOT pbs.fn_has_role(fn_require_me(), 'pbs_admin') THEN RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501'; END IF;
    INSERT INTO pbs.vibe (code, name, description, sort_order) VALUES (upper(p_code), p_name, p_description, p_sort)
    ON CONFLICT (code) DO UPDATE SET name = EXCLUDED.name, description = EXCLUDED.description,
                                     sort_order = EXCLUDED.sort_order;
END $$;

CREATE OR REPLACE FUNCTION public.fn_pbs_upsert_accomplishment(
    p_code text, p_vibe_code text, p_name text, p_description text DEFAULT NULL,
    p_kind text DEFAULT 'core', p_season_label text DEFAULT NULL,
    p_available_from date DEFAULT NULL, p_available_until date DEFAULT NULL,
    p_min_witnesses smallint DEFAULT NULL, p_evidence_guidance text DEFAULT 'Eye witness or video',
    p_sort smallint DEFAULT 100, p_status text DEFAULT 'active'
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE v_vibe smallint;
BEGIN
    IF NOT pbs.fn_has_role(fn_require_me(), 'pbs_admin') THEN RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501'; END IF;
    SELECT vibe_id INTO v_vibe FROM pbs.vibe WHERE code = upper(p_vibe_code);
    IF v_vibe IS NULL THEN RAISE EXCEPTION 'Unknown vibe %', p_vibe_code; END IF;
    INSERT INTO pbs.accomplishment (code, vibe_id, name, description, kind, season_label, available_from,
                                    available_until, min_witnesses, evidence_guidance, sort_order, status)
    VALUES (upper(p_code), v_vibe, p_name, p_description, p_kind, p_season_label, p_available_from,
            p_available_until, p_min_witnesses, p_evidence_guidance, p_sort, p_status)
    ON CONFLICT (code) DO UPDATE SET
        vibe_id = EXCLUDED.vibe_id, name = EXCLUDED.name, description = EXCLUDED.description,
        kind = EXCLUDED.kind, season_label = EXCLUDED.season_label, available_from = EXCLUDED.available_from,
        available_until = EXCLUDED.available_until, min_witnesses = EXCLUDED.min_witnesses,
        evidence_guidance = EXCLUDED.evidence_guidance, sort_order = EXCLUDED.sort_order,
        status = EXCLUDED.status, updated_at = now();
END $$;

-- First PBS admin is granted by hand once (see docs/concept.md), e.g.:
--   INSERT INTO pbs.staff (rider_id, role) SELECT rider_id, 'pbs_admin' FROM rider WHERE handle = '<you>';
-- After that, admins grant roles with fn_pbs_grant_role.
CREATE OR REPLACE FUNCTION public.fn_pbs_grant_role(p_rider uuid, p_role text, p_grant boolean DEFAULT true)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pbs AS $$
DECLARE me uuid := fn_require_me();
BEGIN
    IF NOT pbs.fn_has_role(me, 'pbs_admin') THEN RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501'; END IF;
    IF p_grant THEN
        INSERT INTO pbs.staff (rider_id, role, granted_by) VALUES (p_rider, p_role::pbs.staff_role, me)
        ON CONFLICT (rider_id, role) DO UPDATE SET revoked_at = NULL, granted_by = me, granted_at = now();
    ELSE
        UPDATE pbs.staff SET revoked_at = now() WHERE rider_id = p_rider AND role = p_role::pbs.staff_role;
    END IF;
END $$;
