-- =============================================================================
-- 036_push_notifications.sql — phone / computer notifications for new messages (Web Push).
--
-- How a notification travels (docs/notifications.md has the picture and the setup steps):
--   1. A rider turns notifications on in the app (Me → Notifications). The browser gives us a
--      push address (endpoint + keys) for that device; fn_push_subscribe stores it in push_subscription.
--   2. Someone sends a message. The trigger on message works out who should hear about it and, in one
--      call, hands the list to our Cloudflare Worker over HTTPS (pg_net: queued, never slows the send).
--   3. The Worker encrypts each notification for its device and posts it to the device's push service
--      (Apple / Google / Mozilla / Microsoft run these; free). Only the device can read it.
--   4. Every 5 minutes fn_push_collect reads the Worker's replies: devices that have gone away are removed.
--
-- Who hears about a message: everyone in the chat except the sender — still a member, chat not muted,
-- account active, not blocked either way, chat not closed or declined — who has that kind of chat
-- (DMs / event chats / crew chats) switched on and at least one device. System notes never notify.
-- What the lock screen shows (notification_setting.show_preview):
--   off (the default)  "New message from @bree"  /  "Message request from @bree" — no chat name, no text
--   on                 the chat's name and the message (first 140 characters); a shared location only
--                      ever says "Shared a location", never the coordinates.
--
-- Needs, on the hosted project (README "Push notifications" — none of these are in the repo):
--   * the pg_net extension (created below where available),
--   * a Vault secret named push_hook_secret, the same value as the Worker's PUSH_HOOK_SECRET,
--   * app_setting push_hook_url pointing at the Worker (set below for UAT).
-- Without the secret nothing is sent and nothing breaks: messages go through as before.
-- =============================================================================
SET search_path = public, private, extensions;

DO $$
BEGIN
    IF EXISTS
    (
        SELECT 1
        FROM pg_available_extensions
        WHERE pg_available_extensions.name = 'pg_net'
    )
    THEN
        CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions; -- its functions live in schema net
    ELSE
        RAISE NOTICE 'pg_net not available here; push notifications will not be sent from this database';
    END IF;
END $$;

INSERT INTO public.app_setting
(
    key
    , value
    , description
)
VALUES
(
    'push_hook_url'
    , CAST ( '"https://lotdaze.recd-it.app/api/push/send"' AS JSONB )
    , 'Where the database sends notifications to be delivered (the Cloudflare Worker''s /api/push/send).'
)
ON CONFLICT (key) DO NOTHING;

-- -----------------------------------------------------------------------------
-- Tables (no grants: everything goes through the functions below)
-- -----------------------------------------------------------------------------
CREATE TABLE public.push_subscription
(
    push_subscription_id UUID PRIMARY KEY DEFAULT gen_random_uuid()
    , rider_id UUID NOT NULL REFERENCES public.rider (rider_id) ON DELETE CASCADE
    , endpoint TEXT NOT NULL UNIQUE CHECK (LENGTH(endpoint) BETWEEN 20 AND 1000)
    , p256dh TEXT NOT NULL CHECK (p256dh ~ '^[A-Za-z0-9_-]{80,100}={0,2}$')
    , auth TEXT NOT NULL CHECK (auth ~ '^[A-Za-z0-9_-]{16,30}={0,2}$')
    , device TEXT CHECK (LENGTH(device) <= 80)
    , created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , last_success_at TIMESTAMPTZ
    , fail_count INT NOT NULL DEFAULT 0
);
CREATE INDEX ix_push_subscription_rider ON public.push_subscription (rider_id);
ALTER TABLE public.push_subscription ENABLE ROW LEVEL SECURITY;
COMMENT ON TABLE public.push_subscription IS 'Devices a rider turned notifications on for: the browser''s push address and keys.';

CREATE TABLE public.notification_setting
(
    rider_id UUID PRIMARY KEY REFERENCES public.rider (rider_id) ON DELETE CASCADE
    , show_preview BOOLEAN NOT NULL DEFAULT FALSE
    , dm BOOLEAN NOT NULL DEFAULT TRUE
    , event_chat BOOLEAN NOT NULL DEFAULT TRUE
    , crew_chat BOOLEAN NOT NULL DEFAULT TRUE
    , updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE public.notification_setting ENABLE ROW LEVEL SECURITY;
COMMENT ON TABLE public.notification_setting IS 'What a rider wants notifications for, and whether the lock screen may show the message. No row = the defaults.';

-- One row per call to the Worker. Never holds message text — only counts and the outcome.
CREATE TABLE public.push_send
(
    push_send_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY
    , kind TEXT NOT NULL CHECK (kind IN ('message', 'test'))
    , message_id UUID REFERENCES public.message (message_id) ON DELETE SET NULL
    , rider_id UUID REFERENCES public.rider (rider_id) ON DELETE SET NULL
    , request_id BIGINT
    , recipients INT NOT NULL
    , devices INT NOT NULL
    , created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , processed_at TIMESTAMPTZ
    , ok_count INT
    , gone_count INT
    , fail_count INT
);
CREATE INDEX ix_push_send_open ON public.push_send (created_at) WHERE processed_at IS NULL;
ALTER TABLE public.push_send ENABLE ROW LEVEL SECURITY;
COMMENT ON TABLE public.push_send IS 'Each hand-off to the Worker and what came back (no message text).';

-- -----------------------------------------------------------------------------
-- Helpers
-- -----------------------------------------------------------------------------
-- The shared secret the Worker checks. NULL when it isn't set up (then nothing is sent).
CREATE OR REPLACE FUNCTION private.fn_push_secret()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_secret TEXT;
BEGIN
    SELECT NULLIF ( BTRIM(decrypted_secrets.decrypted_secret), '' )
    INTO v_secret
    FROM vault.decrypted_secrets
    WHERE decrypted_secrets.name = 'push_hook_secret';
    RETURN v_secret;
EXCEPTION
    WHEN undefined_table OR invalid_schema_name THEN
        RETURN NULL;
END $$;

-- Push addresses come from the browser's own push service. Only those hosts are accepted, so nobody can
-- point our Worker at some other site.
CREATE OR REPLACE FUNCTION private.fn_push_endpoint_ok
(
    p_endpoint TEXT
)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT COALESCE ( p_endpoint, '' ) ~ '^https://(fcm\.googleapis\.com|([a-z0-9-]+\.)*push\.services\.mozilla\.com|web\.push\.apple\.com|([a-z0-9-]+\.)*notify\.windows\.com)/';
$$;

-- Unread messages across a rider's chats (muted chats don't count) — the number on the app icon.
CREATE OR REPLACE FUNCTION private.fn_unread_total
(
    p_rider UUID
)
RETURNS INT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT CAST ( COUNT(*) AS INT )
    FROM
        conversation_member
        INNER JOIN message unread ON unread.conversation_id = conversation_member.conversation_id
    WHERE
        conversation_member.rider_id = p_rider
        AND conversation_member.left_at IS NULL
        AND NOT conversation_member.muted
        AND unread.deleted_at IS NULL
        AND unread.created_at > COALESCE ( conversation_member.last_read_at, '-infinity' )
        AND unread.sender_id IS DISTINCT FROM p_rider;
$$;

-- Hand a batch to the Worker and log it. Does nothing when push isn't set up here.
CREATE OR REPLACE FUNCTION private.fn_push_post
(
    p_kind TEXT
    , p_notifications JSONB
    , p_recipients INT
    , p_message UUID DEFAULT NULL
    , p_rider UUID DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_secret  TEXT := private.fn_push_secret();
    v_url     TEXT;
    v_request BIGINT;
BEGIN
    SELECT app_setting.value ->> 0
    INTO v_url
    FROM app_setting
    WHERE app_setting.key = 'push_hook_url';
    IF v_secret IS NULL
        OR v_url IS NULL
        OR JSONB_ARRAY_LENGTH(p_notifications) = 0
    THEN
        RETURN NULL;
    END IF;
    v_request := net.http_post
    (
        url => v_url
        , body => JSONB_BUILD_OBJECT('notifications', p_notifications)
        , headers => JSONB_BUILD_OBJECT('Content-Type', 'application/json', 'x-push-secret', v_secret)
        , timeout_milliseconds => 10000
    );
    INSERT INTO push_send
    (
        kind
        , message_id
        , rider_id
        , request_id
        , recipients
        , devices
    )
    VALUES
    (
        p_kind
        , p_message
        , p_rider
        , v_request
        , p_recipients
        , JSONB_ARRAY_LENGTH(p_notifications)
    );
    RETURN v_request;
END $$;

-- -----------------------------------------------------------------------------
-- The trigger: a new message → notifications for everyone who should hear about it.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fn_tr_message_push()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_conversation  conversation;
    v_sender_handle TEXT;
    v_chat_name     TEXT;
    v_text          TEXT;
    v_notifications JSONB;
    v_recipients    INT;
BEGIN
    IF NEW.kind = 'system'
        OR NEW.deleted_at IS NOT NULL
        OR NEW.sender_id IS NULL
    THEN
        RETURN NULL;
    END IF;
    SELECT *
    INTO v_conversation
    FROM conversation
    WHERE conversation.conversation_id = NEW.conversation_id;
    IF v_conversation.purged_at IS NOT NULL
        OR COALESCE ( v_conversation.dm_status, 'active' ) = 'declined'
        OR
        (
            v_conversation.hidden_at IS NOT NULL
            AND v_conversation.hidden_at <= NOW()
        )
    THEN
        RETURN NULL;
    END IF;

    SELECT CAST ( rider.handle AS TEXT )
    INTO v_sender_handle
    FROM rider
    WHERE rider.rider_id = NEW.sender_id;
    v_chat_name :=
        CASE v_conversation.kind
            WHEN 'event' THEN (SELECT event.title FROM event WHERE event.event_id = v_conversation.event_id)
            WHEN 'crew' THEN (SELECT org.name FROM org WHERE org.org_id = v_conversation.org_id)
            ELSE NULL
        END;
    v_text :=
        CASE
            WHEN NEW.kind = 'location' THEN 'Shared a location'
            WHEN LENGTH(NEW.body) > 140 THEN LEFT(NEW.body, 139) || '…'
            ELSE NEW.body
        END;

    WITH recipient AS
    (
        SELECT
            conversation_member.rider_id
            , COALESCE ( notification_setting.show_preview, FALSE ) AS show_preview
            ,
            (
                v_conversation.kind = 'dm'
                AND v_conversation.dm_status = 'requested'
                AND v_conversation.requested_by <> conversation_member.rider_id
            ) AS is_request
        FROM
            conversation_member
            INNER JOIN rider ON rider.rider_id = conversation_member.rider_id
            LEFT JOIN notification_setting ON notification_setting.rider_id = conversation_member.rider_id
        WHERE
            conversation_member.conversation_id = NEW.conversation_id
            AND conversation_member.rider_id <> NEW.sender_id
            AND conversation_member.left_at IS NULL
            AND NOT conversation_member.muted
            AND rider.status = 'active'
            AND NOT fn_is_blocked(conversation_member.rider_id, NEW.sender_id)
            AND
            (
                (
                    v_conversation.kind = 'dm'
                    AND COALESCE ( notification_setting.dm, TRUE )
                )
                OR
                (
                    v_conversation.kind = 'event'
                    AND COALESCE ( notification_setting.event_chat, TRUE )
                )
                OR
                (
                    v_conversation.kind = 'crew'
                    AND COALESCE ( notification_setting.crew_chat, TRUE )
                )
            )
            AND EXISTS
            (
                SELECT 1
                FROM push_subscription
                WHERE push_subscription.rider_id = conversation_member.rider_id
            )
    )
    , notice AS
    (
        SELECT
            recipient.rider_id
            , JSONB_BUILD_OBJECT
              (
                  'title', CASE
                      WHEN NOT recipient.show_preview THEN 'LotDaze'
                      WHEN recipient.is_request THEN '@' || v_sender_handle || ' · message request'
                      WHEN v_conversation.kind = 'dm' THEN '@' || v_sender_handle
                      ELSE COALESCE ( v_chat_name, 'LotDaze' )
                  END
                  , 'body', CASE
                      WHEN NOT recipient.show_preview AND recipient.is_request THEN 'Message request from @' || v_sender_handle
                      WHEN NOT recipient.show_preview THEN 'New message from @' || v_sender_handle
                      WHEN v_conversation.kind = 'dm' THEN v_text
                      ELSE '@' || v_sender_handle || ': ' || v_text
                  END
                  , 'url', '/messages/' || CAST ( NEW.conversation_id AS TEXT )
                  , 'tag', 'chat-' || CAST ( NEW.conversation_id AS TEXT )
                  , 'conversation_id', NEW.conversation_id
                  , 'badge', private.fn_unread_total(recipient.rider_id)
              ) AS payload
        FROM recipient
    )
    SELECT
        COALESCE
        (
            JSONB_AGG
            (
                JSONB_BUILD_OBJECT
                (
                    'endpoint', push_subscription.endpoint
                    , 'p256dh', push_subscription.p256dh
                    , 'auth', push_subscription.auth
                    , 'topic', REPLACE(CAST ( NEW.conversation_id AS TEXT ), '-', '')
                    , 'urgency', 'high'
                    , 'ttl', 86400
                    , 'payload', notice.payload
                )
                ORDER BY push_subscription.endpoint
            )
            , CAST ( '[]' AS JSONB )
        )
        , COUNT(DISTINCT notice.rider_id)
    INTO
        v_notifications
        , v_recipients
    FROM
        notice
        INNER JOIN push_subscription ON push_subscription.rider_id = notice.rider_id;

    PERFORM private.fn_push_post('message', v_notifications, v_recipients, NEW.message_id);
    RETURN NULL;
EXCEPTION
    -- A notification problem must never stop a message from being sent.
    WHEN OTHERS THEN
        RAISE WARNING 'push notification skipped for message %: %', NEW.message_id, SQLERRM;
        RETURN NULL;
END $$;

CREATE TRIGGER tr_message_push
AFTER INSERT ON public.message
FOR EACH ROW
EXECUTE FUNCTION private.fn_tr_message_push();

-- -----------------------------------------------------------------------------
-- What the app calls
-- -----------------------------------------------------------------------------
-- Turn notifications on for this device (or refresh it: the app calls this each time it opens).
CREATE OR REPLACE FUNCTION public.fn_push_subscribe
(
    p_endpoint TEXT
    , p_p256dh TEXT
    , p_auth TEXT
    , p_device TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me UUID := fn_require_me();
    v_id UUID;
BEGIN
    IF NOT private.fn_push_endpoint_ok(p_endpoint) THEN
        RAISE EXCEPTION 'That isn''t a push address this app accepts';
    END IF;
    -- The same device signed in as someone else last: it now notifies whoever is signed in.
    INSERT INTO push_subscription
    (
        rider_id
        , endpoint
        , p256dh
        , auth
        , device
    )
    VALUES
    (
        v_me
        , p_endpoint
        , p_p256dh
        , p_auth
        , LEFT(NULLIF ( BTRIM(p_device), '' ), 80)
    )
    ON CONFLICT (endpoint) DO UPDATE
    SET
        rider_id = EXCLUDED.rider_id
        , p256dh = EXCLUDED.p256dh
        , auth = EXCLUDED.auth
        , device = COALESCE ( EXCLUDED.device, push_subscription.device )
        , last_seen_at = NOW()
        , fail_count = 0
    RETURNING push_subscription.push_subscription_id
    INTO v_id;
    -- At most 10 devices per rider: the ones not seen longest go first.
    DELETE FROM push_subscription
    WHERE push_subscription.push_subscription_id IN
    (
        SELECT older.push_subscription_id
        FROM push_subscription older
        WHERE older.rider_id = v_me
        ORDER BY
            older.last_seen_at DESC
        OFFSET 10
    );
    RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION public.fn_push_unsubscribe
(
    p_endpoint TEXT
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, private
AS $$
    DELETE FROM push_subscription
    WHERE
        push_subscription.endpoint = p_endpoint
        AND push_subscription.rider_id = fn_require_me();
$$;

CREATE OR REPLACE FUNCTION public.fn_push_remove_device
(
    p_device UUID
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, private
AS $$
    DELETE FROM push_subscription
    WHERE
        push_subscription.push_subscription_id = p_device
        AND push_subscription.rider_id = fn_require_me();
$$;

CREATE OR REPLACE FUNCTION public.fn_push_devices()
RETURNS TABLE
(
    push_subscription_id UUID
    , device TEXT
    , endpoint TEXT
    , created_at TIMESTAMPTZ
    , last_success_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        push_subscription.push_subscription_id
        , push_subscription.device
        , push_subscription.endpoint
        , push_subscription.created_at
        , push_subscription.last_success_at
    FROM push_subscription
    WHERE push_subscription.rider_id = fn_require_me()
    ORDER BY
        push_subscription.last_seen_at DESC;
$$;

CREATE OR REPLACE FUNCTION public.fn_notification_settings()
RETURNS TABLE
(
    show_preview BOOLEAN
    , dm BOOLEAN
    , event_chat BOOLEAN
    , crew_chat BOOLEAN
    , push_ready BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        COALESCE ( notification_setting.show_preview, FALSE ) AS show_preview
        , COALESCE ( notification_setting.dm, TRUE ) AS dm
        , COALESCE ( notification_setting.event_chat, TRUE ) AS event_chat
        , COALESCE ( notification_setting.crew_chat, TRUE ) AS crew_chat
        , private.fn_push_secret() IS NOT NULL AS push_ready
    FROM
        (
            SELECT fn_require_me() AS rider_id
        ) me
        LEFT JOIN notification_setting ON notification_setting.rider_id = me.rider_id;
$$;

-- Change any of the settings; anything left NULL stays as it is.
CREATE OR REPLACE FUNCTION public.fn_set_notification_settings
(
    p_show_preview BOOLEAN DEFAULT NULL
    , p_dm BOOLEAN DEFAULT NULL
    , p_event_chat BOOLEAN DEFAULT NULL
    , p_crew_chat BOOLEAN DEFAULT NULL
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, private
AS $$
    INSERT INTO notification_setting
    (
        rider_id
        , show_preview
        , dm
        , event_chat
        , crew_chat
    )
    VALUES
    (
        fn_require_me()
        , COALESCE ( p_show_preview, FALSE )
        , COALESCE ( p_dm, TRUE )
        , COALESCE ( p_event_chat, TRUE )
        , COALESCE ( p_crew_chat, TRUE )
    )
    ON CONFLICT (rider_id) DO UPDATE
    SET
        show_preview = COALESCE ( p_show_preview, notification_setting.show_preview )
        , dm = COALESCE ( p_dm, notification_setting.dm )
        , event_chat = COALESCE ( p_event_chat, notification_setting.event_chat )
        , crew_chat = COALESCE ( p_crew_chat, notification_setting.crew_chat )
        , updated_at = NOW();
$$;

-- "Send me a test": one notification to each of my devices. Five an hour.
CREATE OR REPLACE FUNCTION public.fn_push_test()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_me            UUID := fn_require_me();
    v_notifications JSONB;
BEGIN
    IF private.fn_push_secret() IS NULL THEN
        RAISE EXCEPTION 'Notifications aren''t set up on the server yet';
    END IF;
    IF
    (
        SELECT COUNT(*)
        FROM push_send
        WHERE
            push_send.kind = 'test'
            AND push_send.rider_id = v_me
            AND push_send.created_at > NOW() - INTERVAL '1 hour'
    ) >= 5
    THEN
        RAISE EXCEPTION 'That''s enough tests for now — try again in an hour';
    END IF;
    SELECT JSONB_AGG
    (
        JSONB_BUILD_OBJECT
        (
            'endpoint', push_subscription.endpoint
            , 'p256dh', push_subscription.p256dh
            , 'auth', push_subscription.auth
            , 'urgency', 'high'
            , 'ttl', 600
            , 'payload', JSONB_BUILD_OBJECT
              (
                  'title', 'LotDaze'
                  , 'body', 'Notifications work on this device ✓'
                  , 'url', '/me/notifications'
                  , 'tag', 'test'
                  , 'badge', private.fn_unread_total(v_me)
              )
        )
    )
    INTO v_notifications
    FROM push_subscription
    WHERE push_subscription.rider_id = v_me;
    IF v_notifications IS NULL THEN
        RAISE EXCEPTION 'Turn notifications on for this device first';
    END IF;
    PERFORM private.fn_push_post('test', v_notifications, 1, NULL, v_me);
    RETURN JSONB_ARRAY_LENGTH(v_notifications);
END $$;

-- -----------------------------------------------------------------------------
-- Reading the Worker's replies (every 5 minutes): forget devices that have gone away.
-- The Worker answers {"results": [{"endpoint": "...", "status": 201}, ...]}; 404/410 = gone for good.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fn_push_collect()
RETURNS INT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_send   RECORD;
    v_done   INT := 0;
BEGIN
    FOR v_send IN
        SELECT
            push_send.push_send_id
            , http_response.content
            , http_response.status_code
        FROM
            push_send
            INNER JOIN net._http_response http_response ON http_response.id = push_send.request_id
        WHERE push_send.processed_at IS NULL
    LOOP
        IF v_send.status_code = 200 THEN
            WITH result AS
            (
                SELECT
                    delivery.value ->> 'endpoint' AS endpoint
                    , CAST ( delivery.value ->> 'status' AS INT ) AS status
                FROM JSONB_ARRAY_ELEMENTS(CAST ( v_send.content AS JSONB ) -> 'results') delivery
            )
            , gone AS
            (
                DELETE FROM push_subscription
                USING result
                WHERE
                    push_subscription.endpoint = result.endpoint
                    AND result.status IN (404, 410)
                RETURNING push_subscription.endpoint
            )
            , delivered AS
            (
                UPDATE push_subscription
                SET
                    last_success_at = NOW()
                    , fail_count = 0
                FROM result
                WHERE
                    push_subscription.endpoint = result.endpoint
                    AND result.status BETWEEN 200 AND 299
                RETURNING push_subscription.endpoint
            )
            , failed AS
            (
                UPDATE push_subscription
                SET fail_count = push_subscription.fail_count + 1
                FROM result
                WHERE
                    push_subscription.endpoint = result.endpoint
                    AND result.status NOT BETWEEN 200 AND 299
                    AND result.status NOT IN (404, 410)
                RETURNING push_subscription.endpoint
            )
            UPDATE push_send
            SET
                processed_at = NOW()
                , ok_count = (SELECT COUNT(*) FROM delivered)
                , gone_count = (SELECT COUNT(*) FROM gone)
                , fail_count = (SELECT COUNT(*) FROM failed)
            WHERE push_send.push_send_id = v_send.push_send_id;
        ELSE
            UPDATE push_send
            SET
                processed_at = NOW()
                , ok_count = 0
                , gone_count = 0
                , fail_count = push_send.devices
            WHERE push_send.push_send_id = v_send.push_send_id;
        END IF;
        v_done := v_done + 1;
    END LOOP;

    -- Devices that keep failing (10 in a row) are dropped; the app adds them back when it next opens.
    DELETE FROM push_subscription
    WHERE push_subscription.fail_count >= 10;
    -- pg_net keeps replies for a few hours; anything older than a day without one is closed as unknown.
    UPDATE push_send
    SET processed_at = NOW()
    WHERE
        push_send.processed_at IS NULL
        AND push_send.created_at < NOW() - INTERVAL '1 day';
    DELETE FROM push_send
    WHERE push_send.created_at < NOW() - INTERVAL '30 days';
    RETURN v_done;
END $$;

DO $$
BEGIN
    IF EXISTS
    (
        SELECT 1
        FROM pg_extension
        WHERE pg_extension.extname = 'pg_cron'
    )
    THEN
        PERFORM cron.schedule('lotdaze-push-collect', '*/5 * * * *', 'SELECT private.fn_push_collect()');
    ELSE
        RAISE NOTICE 'pg_cron not available here; run private.fn_push_collect() another way';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- Grants
-- -----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION public.fn_push_subscribe(TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_push_unsubscribe(TEXT) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_push_remove_device(UUID) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_push_devices() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_notification_settings() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_set_notification_settings(BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.fn_push_test() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.fn_push_secret() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.fn_push_post(TEXT, JSONB, INT, UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.fn_push_collect() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION private.fn_unread_total(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_push_subscribe(TEXT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_push_unsubscribe(TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_push_remove_device(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_push_devices() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_notification_settings() TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_set_notification_settings(BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.fn_push_test() TO authenticated;
