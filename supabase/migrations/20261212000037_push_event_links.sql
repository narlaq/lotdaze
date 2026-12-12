-- =============================================================================
-- 037_push_event_links.sql — lock-screen previews spell out linked events.
-- A message that links an event carries a {{event:<id>}} token (the app shows it as the event's card).
-- With previews on, 036 put that token on the lock screen as-is. Now it reads "#event".
-- Only private.fn_tr_message_push changes; everything else is as 036 left it.
-- =============================================================================
SET search_path = public, private, extensions;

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
    -- Linked events travel as {{event:<id>}} tokens; on a lock screen they read as "#event" (the event's
    -- name isn't shown: not every reader of a lock screen should learn it).
    v_text := REGEXP_REPLACE(NEW.body, '\{\{event:[0-9a-f-]{36}\}\}', '#event', 'g');
    v_text :=
        CASE
            WHEN NEW.kind = 'location' THEN 'Shared a location'
            WHEN LENGTH(v_text) > 140 THEN LEFT(v_text, 139) || '…'
            ELSE v_text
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
