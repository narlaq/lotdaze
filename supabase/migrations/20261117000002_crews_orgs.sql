-- =============================================================================
-- 002_crews_orgs.sql
-- Groups at every size: a 5-rider crew, a club, a regional org that crews
-- roll up under. One table, self-referencing, so the hierarchy can be as deep
-- as the scene actually is.
-- =============================================================================

CREATE TABLE "public"."org"
(
    "org_id"            UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "parent_org_id"   UUID REFERENCES "public"."org"      -- crew under a bigger org; NULL = top level
    , "name"            TEXT NOT NULL
    , "slug"            CITEXT NOT NULL UNIQUE CHECK ("slug" ~ '^[a-z0-9-]{3,40}$')
    , "org_type"        TEXT NOT NULL DEFAULT 'crew'
                        CHECK ("org_type" IN ('crew', 'club', 'org', 'shop', 'promoter'))
    , "bio"             TEXT CHECK (LENGTH("bio") <= 1000)
    , "avatar_url"      TEXT
    , "home_area"       TEXT
    , "instagram"       TEXT
    , "join_policy"     "public"."join_policy" NOT NULL DEFAULT 'request'
    , "is_listed"       BOOLEAN NOT NULL DEFAULT TRUE   -- false = can't be found in search
    , "status"          "public"."record_status" NOT NULL DEFAULT 'active'
    , "created_by"      UUID NOT NULL REFERENCES "public"."rider"
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "updated_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK ("parent_org_id" IS NULL OR "parent_org_id" <> "org_id")
);
CREATE INDEX "ix_org_parent"    ON "public"."org" ("parent_org_id") WHERE "parent_org_id" IS NOT NULL;
CREATE INDEX "ix_org_name_trgm" ON "public"."org" USING GIN ("name" gin_trgm_ops);
CREATE TRIGGER "tr_org_touch" BEFORE UPDATE ON "public"."org"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_touch_updated_at"();
CREATE TRIGGER "tr_org_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."org"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('org_id');

-- Prevent hierarchy loops (A under B under A).
CREATE OR REPLACE FUNCTION "public"."fn_org_no_cycle"()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW."parent_org_id" IS NOT NULL
        AND EXISTS
        (
            WITH RECURSIVE "Ancestors" AS
            (
                SELECT
                    "org_id"
                    , "parent_org_id"
                FROM "org"
                WHERE "org_id" = NEW."parent_org_id"
                UNION ALL
                SELECT
                    "Parent"."org_id"
                    , "Parent"."parent_org_id"
                FROM
                    "org" "Parent"
                    INNER JOIN "Ancestors" ON "Parent"."org_id" = "Ancestors"."parent_org_id"
            )
            SELECT 1
            FROM "Ancestors"
            WHERE "org_id" = NEW."org_id"
        )
    THEN
        RAISE EXCEPTION 'Org hierarchy cycle: % cannot sit under %', NEW."org_id", NEW."parent_org_id";
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER "tr_org_no_cycle" BEFORE INSERT OR UPDATE OF "parent_org_id" ON "public"."org"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_org_no_cycle"();

-- Membership. One row per rider per org; status carries the whole lifecycle
-- (requested → active, invited → active, active → left/removed/banned).
CREATE TABLE "public"."org_member"
(
    "org_member_id"     UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , "org_id"          UUID NOT NULL REFERENCES "public"."org" ON DELETE CASCADE
    , "rider_id"        UUID NOT NULL REFERENCES "public"."rider" ON DELETE CASCADE
    , "role"            "public"."org_role" NOT NULL DEFAULT 'member'
    , "status"          "public"."member_status" NOT NULL
    , "title"           TEXT                        -- 'Road Captain', 'Founder' — flavor, not permissions
    , "invited_by"      UUID REFERENCES "public"."rider"
    , "joined_at"       TIMESTAMPTZ
    , "created_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , "updated_at"      TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , UNIQUE ("org_id", "rider_id")
);
CREATE INDEX "ix_org_member_rider" ON "public"."org_member" ("rider_id") WHERE "status" = 'active';
-- Every org keeps exactly one owner.
CREATE UNIQUE INDEX "ux_org_one_owner" ON "public"."org_member" ("org_id")
    WHERE "role" = 'owner'
    AND "status" = 'active';
CREATE TRIGGER "tr_org_member_touch" BEFORE UPDATE ON "public"."org_member"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_touch_updated_at"();
CREATE TRIGGER "tr_org_member_audit" AFTER INSERT OR UPDATE OR DELETE ON "public"."org_member"
    FOR EACH ROW EXECUTE FUNCTION "public"."fn_audit_row"('org_member_id');
