-- =============================================================================
-- 007_messaging.sql
-- Conversations that serve the meetup:
--   event chat  — auto per event; RSVP going/maybe = member; read-only after the
--                 event; hidden after 1-7 days; purged at 30 days
--   crew chat   — auto per org; synced to active membership
--   DM          — friends open; non-friends = message request (1 message, then accept/decline)
-- Plus reports (any message, rider, event, org) and a logged admin review path.
-- Realtime: subscribe to `message`; RLS decides what each rider receives.
-- =============================================================================

CREATE TYPE conversation_kind AS ENUM ('event', 'crew', 'dm');

-- Per-event choice for how long the chat stays visible after the event (1-7 days).
ALTER TABLE event ADD COLUMN chat_hide_after_days smallint NOT NULL
    DEFAULT 1 CHECK (chat_hide_after_days BETWEEN 1 AND 7);
GRANT UPDATE (chat_hide_after_days) ON event TO authenticated;

CREATE TABLE conversation (
    conversation_id  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    kind             conversation_kind NOT NULL,
    event_id         uuid UNIQUE REFERENCES event ON DELETE CASCADE,
    org_id           uuid UNIQUE REFERENCES org   ON DELETE CASCADE,
    dm_low_id        uuid REFERENCES rider ON DELETE CASCADE,
    dm_high_id       uuid REFERENCES rider ON DELETE CASCADE,
    dm_status        text CHECK (dm_status IN ('active', 'requested', 'declined')),
    requested_by     uuid REFERENCES rider,
    locked_at        timestamptz,                 -- read-only from here (event end / cancel)
    hidden_at        timestamptz,                 -- members stop seeing it from here
    purge_at         timestamptz,                 -- messages permanently deleted from here
    purged_at        timestamptz,
    created_at       timestamptz NOT NULL DEFAULT now(),
    CHECK (kind <> 'event' OR (event_id IS NOT NULL AND org_id IS NULL AND dm_low_id IS NULL)),
    CHECK (kind <> 'crew'  OR (org_id IS NOT NULL AND event_id IS NULL AND dm_low_id IS NULL)),
    CHECK (kind <> 'dm'    OR (dm_low_id IS NOT NULL AND dm_high_id IS NOT NULL AND dm_low_id < dm_high_id
                               AND dm_status IS NOT NULL AND event_id IS NULL AND org_id IS NULL))
);
CREATE UNIQUE INDEX ux_conversation_dm ON conversation (dm_low_id, dm_high_id) WHERE kind = 'dm';
CREATE INDEX ix_conversation_purge ON conversation (purge_at) WHERE purge_at IS NOT NULL AND purged_at IS NULL;

CREATE TABLE conversation_member (
    conversation_id  uuid NOT NULL REFERENCES conversation ON DELETE CASCADE,
    rider_id         uuid NOT NULL REFERENCES rider ON DELETE CASCADE,
    role             text NOT NULL DEFAULT 'member' CHECK (role IN ('member', 'admin')),
    joined_at        timestamptz NOT NULL DEFAULT now(),
    left_at          timestamptz,
    last_read_at     timestamptz,
    muted            boolean NOT NULL DEFAULT false,
    PRIMARY KEY (conversation_id, rider_id)
);
CREATE INDEX ix_conversation_member_rider ON conversation_member (rider_id) WHERE left_at IS NULL;

CREATE TABLE message (
    message_id       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    conversation_id  uuid NOT NULL REFERENCES conversation ON DELETE CASCADE,
    sender_id        uuid REFERENCES rider ON DELETE SET NULL,   -- NULL = system message
    kind             text NOT NULL DEFAULT 'text' CHECK (kind IN ('text', 'location', 'system')),
    body             text NOT NULL CHECK (length(body) BETWEEN 1 AND 4000),
    reply_to_id      uuid REFERENCES message ON DELETE SET NULL,
    created_at       timestamptz NOT NULL DEFAULT now(),
    edited_at        timestamptz,
    deleted_at       timestamptz                  -- sender deleted it; row kept until purge for review
);
CREATE INDEX ix_message_conversation ON message (conversation_id, created_at);

CREATE TABLE report (
    report_id        uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    reporter_id      uuid NOT NULL REFERENCES rider,
    target_kind      text NOT NULL CHECK (target_kind IN ('message', 'rider', 'event', 'org', 'conversation')),
    target_id        uuid NOT NULL,
    reason           text NOT NULL CHECK (reason IN ('harassment', 'spam', 'location_leak', 'unsafe_conduct',
                                                     'illegal_activity', 'impersonation', 'underage', 'other')),
    details          text CHECK (length(details) <= 2000),
    status           text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'actioned', 'dismissed')),
    resolution       text,
    reviewed_by      uuid REFERENCES rider,
    reviewed_at      timestamptz,
    created_at       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ix_report_open ON report (created_at) WHERE status = 'open';
CREATE TRIGGER tr_report_audit AFTER INSERT OR UPDATE OR DELETE ON report
    FOR EACH ROW EXECUTE FUNCTION fn_audit_row('report_id');

-- =============================================================================
-- Lifecycle plumbing
-- =============================================================================

-- When an event's chat locks / hides / purges. Settings come from app_setting.
CREATE OR REPLACE FUNCTION fn_event_chat_times(e event,
    OUT o_locked timestamptz, OUT o_hidden timestamptz, OUT o_purge timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE v_end timestamptz := COALESCE(e.ends_at, e.starts_at + interval '12 hours');
BEGIN
    IF e.status = 'canceled' THEN v_end := LEAST(v_end, now()); END IF;
    o_locked := v_end;
    o_hidden := v_end + make_interval(days => e.chat_hide_after_days);
    o_purge  := v_end + make_interval(days => (fn_setting('event_chat_purge_days') #>> '{}')::int);
END $$;

-- Event created -> its chat, with the creator as admin.
CREATE OR REPLACE FUNCTION fn_tr_event_chat()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE t record; v_conv uuid;
BEGIN
    SELECT * INTO t FROM fn_event_chat_times(NEW);
    IF TG_OP = 'INSERT' THEN
        INSERT INTO conversation (kind, event_id, locked_at, hidden_at, purge_at)
        VALUES ('event', NEW.event_id, t.o_locked, t.o_hidden, t.o_purge)
        RETURNING conversation_id INTO v_conv;
        INSERT INTO conversation_member (conversation_id, rider_id, role)
        VALUES (v_conv, NEW.created_by, 'admin');
    ELSE
        UPDATE conversation
        SET locked_at = t.o_locked, hidden_at = t.o_hidden, purge_at = t.o_purge
        WHERE event_id = NEW.event_id AND purged_at IS NULL;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER tr_event_chat AFTER INSERT OR UPDATE OF starts_at, ends_at, status, chat_hide_after_days
    ON event FOR EACH ROW EXECUTE FUNCTION fn_tr_event_chat();

-- RSVP going/maybe -> in the chat. Anything else -> out (hosts stay).
CREATE OR REPLACE FUNCTION fn_tr_rsvp_chat()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_conv uuid;
BEGIN
    SELECT conversation_id INTO v_conv FROM conversation WHERE event_id = NEW.event_id;
    IF v_conv IS NULL THEN RETURN NEW; END IF;
    IF NEW.response IN ('going', 'maybe') THEN
        INSERT INTO conversation_member (conversation_id, rider_id, role)
        VALUES (v_conv, NEW.rider_id,
                CASE WHEN fn_can_manage_event(NEW.event_id, NEW.rider_id) THEN 'admin' ELSE 'member' END)
        ON CONFLICT (conversation_id, rider_id) DO UPDATE SET left_at = NULL;
    ELSIF NOT fn_can_manage_event(NEW.event_id, NEW.rider_id) THEN
        UPDATE conversation_member SET left_at = now()
        WHERE conversation_id = v_conv AND rider_id = NEW.rider_id AND left_at IS NULL;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER tr_rsvp_chat AFTER INSERT OR UPDATE OF response ON event_rsvp
    FOR EACH ROW EXECUTE FUNCTION fn_tr_rsvp_chat();

-- Org created -> crew chat. Membership changes -> chat membership.
CREATE OR REPLACE FUNCTION fn_tr_org_chat()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
    INSERT INTO conversation (kind, org_id) VALUES ('crew', NEW.org_id);
    RETURN NEW;
END $$;
CREATE TRIGGER tr_org_chat AFTER INSERT ON org FOR EACH ROW EXECUTE FUNCTION fn_tr_org_chat();

CREATE OR REPLACE FUNCTION fn_tr_org_member_chat()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_conv uuid;
BEGIN
    SELECT conversation_id INTO v_conv FROM conversation WHERE org_id = NEW.org_id;
    IF v_conv IS NULL THEN RETURN NEW; END IF;
    IF NEW.status = 'active' THEN
        INSERT INTO conversation_member (conversation_id, rider_id, role)
        VALUES (v_conv, NEW.rider_id, CASE WHEN NEW.role IN ('owner', 'admin') THEN 'admin' ELSE 'member' END)
        ON CONFLICT (conversation_id, rider_id) DO UPDATE
            SET left_at = NULL, role = EXCLUDED.role;
    ELSE
        UPDATE conversation_member SET left_at = now()
        WHERE conversation_id = v_conv AND rider_id = NEW.rider_id AND left_at IS NULL;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER tr_org_member_chat AFTER INSERT OR UPDATE OF status, role ON org_member
    FOR EACH ROW EXECUTE FUNCTION fn_tr_org_member_chat();

-- =============================================================================
-- Visibility helpers
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_is_conv_member(p_conv uuid, p_rider uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
    SELECT EXISTS (SELECT 1 FROM conversation_member
                   WHERE conversation_id = p_conv AND rider_id = p_rider AND left_at IS NULL)
$$;

-- Can this rider see this conversation right now (as a member, not as a reviewer)?
CREATE OR REPLACE FUNCTION fn_can_see_conversation(p_conv uuid, p_rider uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE c conversation;
BEGIN
    IF p_rider IS NULL THEN RETURN false; END IF;
    SELECT * INTO c FROM conversation WHERE conversation_id = p_conv;
    IF NOT FOUND OR c.purged_at IS NOT NULL THEN RETURN false; END IF;
    IF c.hidden_at IS NOT NULL AND now() >= c.hidden_at THEN RETURN false; END IF;
    IF NOT fn_is_conv_member(p_conv, p_rider) THEN RETURN false; END IF;
    IF c.kind = 'dm' THEN
        IF fn_is_blocked(c.dm_low_id, c.dm_high_id) THEN RETURN false; END IF;
        IF c.dm_status = 'declined' AND c.requested_by = p_rider THEN RETURN true; END IF;  -- sender still sees their own
    END IF;
    RETURN true;
END $$;

-- =============================================================================
-- Workflow functions
-- =============================================================================

-- Open (or find) a DM. Friends: active. Everyone else: a message request.
CREATE OR REPLACE FUNCTION fn_start_dm(p_other uuid)
RETURNS conversation
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
    me uuid := fn_require_me();
    c  conversation;
BEGIN
    IF p_other = me THEN RAISE EXCEPTION 'Cannot message yourself'; END IF;
    IF fn_is_blocked(me, p_other)
       OR NOT EXISTS (SELECT 1 FROM rider WHERE rider_id = p_other AND status = 'active') THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;
    SELECT * INTO c FROM conversation
    WHERE kind = 'dm' AND dm_low_id = LEAST(me, p_other) AND dm_high_id = GREATEST(me, p_other);
    IF FOUND THEN
        -- A declined request can be re-sent by the same person later; friendship makes it active.
        IF c.dm_status <> 'active' AND fn_are_friends(me, p_other) THEN
            UPDATE conversation SET dm_status = 'active' WHERE conversation_id = c.conversation_id
            RETURNING * INTO c;
        END IF;
        RETURN c;
    END IF;

    INSERT INTO conversation (kind, dm_low_id, dm_high_id, dm_status, requested_by)
    VALUES ('dm', LEAST(me, p_other), GREATEST(me, p_other),
            CASE WHEN fn_are_friends(me, p_other) THEN 'active' ELSE 'requested' END,
            me)
    RETURNING * INTO c;
    INSERT INTO conversation_member (conversation_id, rider_id) VALUES (c.conversation_id, me), (c.conversation_id, p_other);
    RETURN c;
END $$;

CREATE OR REPLACE FUNCTION fn_respond_dm_request(p_conv uuid, p_accept boolean)
RETURNS conversation
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
    me uuid := fn_require_me();
    c  conversation;
BEGIN
    UPDATE conversation SET dm_status = CASE WHEN p_accept THEN 'active' ELSE 'declined' END
    WHERE conversation_id = p_conv AND kind = 'dm' AND dm_status = 'requested'
      AND requested_by <> me AND me IN (dm_low_id, dm_high_id)
    RETURNING * INTO c;
    IF NOT FOUND THEN RAISE EXCEPTION 'No pending message request'; END IF;
    RETURN c;
END $$;

CREATE OR REPLACE FUNCTION fn_send_message(
    p_conv      uuid,
    p_body      text,
    p_kind      text DEFAULT 'text',
    p_reply_to  uuid DEFAULT NULL
) RETURNS message
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
    me uuid := fn_require_me();
    c  conversation;
    m  message;
BEGIN
    SELECT * INTO c FROM conversation WHERE conversation_id = p_conv;
    IF NOT FOUND OR NOT fn_can_see_conversation(p_conv, me) THEN
        RAISE EXCEPTION 'Conversation not found';
    END IF;
    IF c.locked_at IS NOT NULL AND now() >= c.locked_at THEN
        RAISE EXCEPTION 'This chat is read-only now that the event is over';
    END IF;
    IF p_kind NOT IN ('text', 'location') THEN RAISE EXCEPTION 'Unknown message kind'; END IF;

    IF c.kind = 'dm' THEN
        IF c.dm_status = 'declined' THEN RAISE EXCEPTION 'They declined the message request'; END IF;
        IF c.dm_status = 'requested' THEN
            IF c.requested_by <> me THEN RAISE EXCEPTION 'Accept the message request first'; END IF;
            IF EXISTS (SELECT 1 FROM message WHERE conversation_id = p_conv AND sender_id = me) THEN
                RAISE EXCEPTION 'Wait for them to accept your message request';
            END IF;
        END IF;
    END IF;

    -- Spot drops are a host thing, and only in the event's own chat.
    IF p_kind = 'location' AND NOT (c.kind = 'event' AND fn_can_manage_event(c.event_id, me)) THEN
        RAISE EXCEPTION 'Only hosts can post the spot, in the event chat' USING ERRCODE = '42501';
    END IF;
    IF p_reply_to IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM message WHERE message_id = p_reply_to AND conversation_id = p_conv) THEN
        RAISE EXCEPTION 'Reply target not in this conversation';
    END IF;

    INSERT INTO message (conversation_id, sender_id, kind, body, reply_to_id)
    VALUES (p_conv, me, p_kind, p_body, p_reply_to)
    RETURNING * INTO m;
    UPDATE conversation_member SET last_read_at = now() WHERE conversation_id = p_conv AND rider_id = me;
    RETURN m;
END $$;

-- Sender removes their own message. Kept (hidden) until the purge so a moderator can still review it.
CREATE OR REPLACE FUNCTION fn_delete_message(p_message uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE me uuid := fn_require_me();
BEGIN
    UPDATE message SET deleted_at = now()
    WHERE message_id = p_message AND sender_id = me AND deleted_at IS NULL;
    IF NOT FOUND THEN RAISE EXCEPTION 'Message not found'; END IF;
END $$;

CREATE OR REPLACE FUNCTION fn_mark_read(p_conv uuid)
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
    UPDATE conversation_member SET last_read_at = now()
    WHERE conversation_id = p_conv AND rider_id = fn_require_me();
$$;

CREATE OR REPLACE FUNCTION fn_set_muted(p_conv uuid, p_muted boolean)
RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$
    UPDATE conversation_member SET muted = p_muted
    WHERE conversation_id = p_conv AND rider_id = fn_require_me();
$$;

-- =============================================================================
-- Reports + moderation
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_report(p_target_kind text, p_target_id uuid, p_reason text, p_details text DEFAULT NULL)
RETURNS report
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE r report;
BEGIN
    INSERT INTO report (reporter_id, target_kind, target_id, reason, details)
    VALUES (fn_require_me(), p_target_kind, p_target_id, p_reason, p_details)
    RETURNING * INTO r;
    RETURN r;
END $$;

CREATE OR REPLACE FUNCTION fn_review_report(p_report uuid, p_status text, p_resolution text)
RETURNS report
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE me uuid := fn_require_me(); r report;
BEGIN
    IF NOT fn_is_staff(me, 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    UPDATE report SET status = p_status, resolution = p_resolution, reviewed_by = me, reviewed_at = now()
    WHERE report_id = p_report RETURNING * INTO r;
    IF NOT FOUND THEN RAISE EXCEPTION 'Report not found'; END IF;
    RETURN r;
END $$;

-- Moderator reads a conversation — including hidden chats and deleted messages,
-- any time before the purge. Every read is written to audit_log.
CREATE OR REPLACE FUNCTION fn_admin_review_conversation(p_conv uuid, p_reason text)
RETURNS SETOF message
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE me uuid := fn_require_me();
BEGIN
    IF NOT fn_is_staff(me, 'moderator') THEN
        RAISE EXCEPTION 'Moderators only' USING ERRCODE = '42501';
    END IF;
    IF NULLIF(btrim(p_reason), '') IS NULL THEN
        RAISE EXCEPTION 'Give a reason for the review (e.g. the report id)';
    END IF;
    INSERT INTO audit_log (table_name, row_pk, operation, changed_by, new_row)
    VALUES ('conversation', p_conv, 'UPDATE', auth.uid(),
            jsonb_build_object('action', 'admin_review', 'reviewer', me, 'reason', p_reason));
    RETURN QUERY SELECT * FROM message WHERE conversation_id = p_conv ORDER BY created_at;
END $$;

-- =============================================================================
-- Staged deletion job. Runs hourly via pg_cron where available (Supabase);
-- safe to run by hand any time.
-- =============================================================================
CREATE OR REPLACE FUNCTION fn_run_chat_lifecycle()
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_count integer;
BEGIN
    WITH due AS (
        SELECT conversation_id FROM conversation
        WHERE purge_at IS NOT NULL AND purge_at <= now() AND purged_at IS NULL
    ), gone AS (
        DELETE FROM message m USING due WHERE m.conversation_id = due.conversation_id RETURNING 1
    )
    SELECT count(*) INTO v_count FROM gone;
    UPDATE conversation SET purged_at = now()
    WHERE purge_at IS NOT NULL AND purge_at <= now() AND purged_at IS NULL;
    RETURN v_count;
END $$;
REVOKE EXECUTE ON FUNCTION fn_run_chat_lifecycle() FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_cron') THEN
        CREATE EXTENSION IF NOT EXISTS pg_cron;
        PERFORM cron.schedule('lotdaze-chat-lifecycle', '7 * * * *', 'SELECT public.fn_run_chat_lifecycle()');
    ELSE
        RAISE NOTICE 'pg_cron not available here; schedule fn_run_chat_lifecycle() another way';
    END IF;
END $$;

-- =============================================================================
-- Inbox view
-- =============================================================================
CREATE VIEW vw_my_conversations WITH (security_invoker = true) AS
SELECT
    c.conversation_id,
    c.kind,
    CASE c.kind
        WHEN 'event' THEN (SELECT title FROM event WHERE event_id = c.event_id)
        WHEN 'crew'  THEN (SELECT name FROM org WHERE org_id = c.org_id)
        ELSE (SELECT handle::text FROM rider
              WHERE rider_id = CASE WHEN c.dm_low_id = fn_me() THEN c.dm_high_id ELSE c.dm_low_id END)
    END AS title,
    c.event_id,
    c.org_id,
    c.dm_status,
    (c.kind = 'dm' AND c.dm_status = 'requested' AND c.requested_by <> fn_me()) AS is_incoming_request,
    (c.locked_at IS NOT NULL AND now() >= c.locked_at) AS is_read_only,
    c.hidden_at AS disappears_at,
    cm.muted,
    (SELECT max(created_at) FROM message WHERE conversation_id = c.conversation_id) AS last_message_at,
    (SELECT count(*) FROM message m
      WHERE m.conversation_id = c.conversation_id AND m.deleted_at IS NULL
        AND m.created_at > COALESCE(cm.last_read_at, '-infinity')
        AND m.sender_id IS DISTINCT FROM fn_me()) AS unread_count
FROM conversation c
JOIN conversation_member cm ON cm.conversation_id = c.conversation_id AND cm.rider_id = fn_me();

-- =============================================================================
-- Access rules
-- =============================================================================
ALTER TABLE conversation        ENABLE ROW LEVEL SECURITY;
ALTER TABLE conversation_member ENABLE ROW LEVEL SECURITY;
ALTER TABLE message             ENABLE ROW LEVEL SECURITY;
ALTER TABLE report              ENABLE ROW LEVEL SECURITY;

CREATE POLICY p_conversation_read ON conversation FOR SELECT TO authenticated
    USING (fn_can_see_conversation(conversation_id, fn_me()));

CREATE POLICY p_conversation_member_read ON conversation_member FOR SELECT TO authenticated
    USING (fn_can_see_conversation(conversation_id, fn_me()) AND NOT fn_is_blocked(rider_id, fn_me()));

-- Members see messages while the chat is visible, minus: deleted ones, anyone
-- blocked, and spot drops before the event's location is revealed to them.
CREATE POLICY p_message_read ON message FOR SELECT TO authenticated
    USING (fn_can_see_conversation(conversation_id, fn_me())
       AND deleted_at IS NULL
       AND (sender_id IS NULL OR NOT fn_is_blocked(sender_id, fn_me()))
       AND (kind <> 'location'
            OR sender_id = fn_me()
            OR fn_can_see_location((SELECT event_id FROM conversation c
                                    WHERE c.conversation_id = message.conversation_id), fn_me())));

-- Reporters see their own reports; moderators see all.
CREATE POLICY p_report_read ON report FOR SELECT TO authenticated
    USING (reporter_id = fn_me() OR fn_is_staff(fn_me(), 'moderator'));

-- Realtime: broadcast message inserts to subscribed clients (RLS still applies).
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE message, event_update;
    END IF;
END $$;

-- =============================================================================
-- Backfill chats for events/orgs that existed before this migration.
-- =============================================================================
INSERT INTO conversation (kind, org_id)
SELECT 'crew', o.org_id FROM org o
WHERE NOT EXISTS (SELECT 1 FROM conversation c WHERE c.org_id = o.org_id);
INSERT INTO conversation_member (conversation_id, rider_id, role)
SELECT c.conversation_id, m.rider_id, CASE WHEN m.role IN ('owner', 'admin') THEN 'admin' ELSE 'member' END
FROM org_member m JOIN conversation c ON c.org_id = m.org_id
WHERE m.status = 'active'
ON CONFLICT DO NOTHING;

INSERT INTO conversation (kind, event_id, locked_at, hidden_at, purge_at)
SELECT 'event', e.event_id, t.o_locked, t.o_hidden, t.o_purge
FROM event e CROSS JOIN LATERAL fn_event_chat_times(e) t
WHERE NOT EXISTS (SELECT 1 FROM conversation c WHERE c.event_id = e.event_id);
INSERT INTO conversation_member (conversation_id, rider_id, role)
SELECT c.conversation_id, r.rider_id,
       CASE WHEN fn_can_manage_event(r.event_id, r.rider_id) THEN 'admin' ELSE 'member' END
FROM event_rsvp r JOIN conversation c ON c.event_id = r.event_id
WHERE r.response IN ('going', 'maybe')
ON CONFLICT DO NOTHING;
