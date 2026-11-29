-- Stand-in for the pieces Supabase provides (roles + auth.uid()), so the
-- migrations and scenario test can run on plain Postgres in CI.
DO $$ BEGIN CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
GRANT USAGE ON SCHEMA auth TO anon, authenticated;
GRANT USAGE ON SCHEMA public TO anon, authenticated;
-- Mirror Supabase's 2026 default ("Automatically expose new tables and functions" OFF):
-- new tables/functions in public get NO privileges for anon/authenticated. Every grant the app needs
-- must be written explicitly in a migration (see 012_api_grants.sql), and the tests prove it.
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
