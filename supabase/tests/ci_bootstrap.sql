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

-- Stand-in for Supabase Storage's tables (the real ones are created by the storage service).
-- Only what our migrations and tests touch: buckets, objects, foldername(), RLS on objects.
CREATE SCHEMA storage;
CREATE TABLE storage.buckets (
    id text PRIMARY KEY, name text NOT NULL, owner uuid, public boolean DEFAULT false,
    file_size_limit bigint, allowed_mime_types text[],
    created_at timestamptz DEFAULT now(), updated_at timestamptz DEFAULT now());
CREATE TABLE storage.objects (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(), bucket_id text REFERENCES storage.buckets,
    name text, owner uuid, metadata jsonb,
    created_at timestamptz DEFAULT now(), updated_at timestamptz DEFAULT now());
CREATE FUNCTION storage.foldername(name text) RETURNS text[] LANGUAGE sql IMMUTABLE AS
$$ SELECT (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1] $$;
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
GRANT USAGE ON SCHEMA storage TO anon, authenticated;
GRANT ALL ON storage.objects TO authenticated;
GRANT SELECT ON storage.buckets TO anon, authenticated;

-- Stand-in for pg_net (Supabase's async HTTP extension, 036 push notifications). The real http_post
-- queues the request and a background worker sends it; here it only records the request, so the tests
-- can read what would have gone to the Worker. _http_response is where the real one leaves replies.
CREATE SCHEMA net;
CREATE TABLE net.http_request_queue
(
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY
    , method TEXT NOT NULL
    , url TEXT NOT NULL
    , headers JSONB
    , body JSONB
    , timeout_milliseconds INT
);
CREATE TABLE net._http_response
(
    id BIGINT
    , status_code INT
    , content_type TEXT
    , headers JSONB
    , content TEXT
    , timed_out BOOLEAN
    , error_msg TEXT
    , created TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE FUNCTION net.http_post
(
    url TEXT
    , body JSONB DEFAULT '{}'
    , params JSONB DEFAULT '{}'
    , headers JSONB DEFAULT '{"Content-Type": "application/json"}'
    , timeout_milliseconds INT DEFAULT 5000
)
RETURNS BIGINT
LANGUAGE sql
AS $$
    INSERT INTO net.http_request_queue
    (
        method
        , url
        , headers
        , body
        , timeout_milliseconds
    )
    VALUES
    (
        'POST'
        , url
        , headers
        , body
        , timeout_milliseconds
    )
    RETURNING id;
$$;

-- Stand-in for Supabase Vault's decrypted view (the real one decrypts vault.secrets on read).
CREATE SCHEMA vault;
CREATE TABLE vault.decrypted_secrets
(
    name TEXT PRIMARY KEY
    , decrypted_secret TEXT
);
