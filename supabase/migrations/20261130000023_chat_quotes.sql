-- =============================================================================
-- 023_chat_quotes.sql — quoting a message inside the same chat.
--
-- message.reply_to_id and fn_send_message(p_reply_to) exist since 007. The app now uses them.
-- This tightens the rule: the quoted message must be in the same chat (as before), still there
-- (not deleted) and not a system note. Nothing about the quoted message is copied into the reply:
-- the app shows the quote from the original, so readers who can't see the original (deleted,
-- hidden spot drop, blocked sender) see "Original message unavailable" instead.
-- =============================================================================
SET search_path = public, private, extensions;

CREATE OR REPLACE FUNCTION public.fn_send_message
(
    p_conv UUID
    , p_body TEXT
    , p_kind TEXT DEFAULT 'text'
    , p_reply_to UUID DEFAULT NULL
)
RETURNS public.message
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
    c  conversation;
    m  message;
BEGIN
    SELECT *
    INTO c
    FROM conversation
    WHERE conversation_id = p_conv;
    IF NOT FOUND
        OR NOT fn_can_see_conversation(p_conv, me)
    THEN
        RAISE EXCEPTION 'Conversation not found';
    END IF;
    IF c.locked_at IS NOT NULL
        AND NOW() >= c.locked_at
    THEN
        RAISE EXCEPTION 'This chat is read-only now that the event is over';
    END IF;
    IF p_kind NOT IN ('text', 'location') THEN
        RAISE EXCEPTION 'Unknown message kind';
    END IF;

    IF c.kind = 'dm' THEN
        IF c.dm_status = 'declined' THEN
            RAISE EXCEPTION 'They declined the message request';
        END IF;
        IF c.dm_status = 'requested' THEN
            IF c.requested_by <> me THEN
                RAISE EXCEPTION 'Accept the message request first';
            END IF;
            IF EXISTS
            (
                SELECT 1
                FROM message
                WHERE
                    conversation_id = p_conv
                    AND sender_id = me
            )
            THEN
                RAISE EXCEPTION 'Wait for them to accept your message request';
            END IF;
        END IF;
    END IF;

    -- Spot drops are a host thing, and only in the event's own chat.
    IF p_kind = 'location'
        AND NOT
        (
            c.kind = 'event'
            AND fn_can_manage_event(c.event_id, me)
        )
    THEN
        RAISE EXCEPTION 'Only hosts can post the spot, in the event chat' USING ERRCODE = '42501';
    END IF;
    -- Quotes stay inside this chat, and only of a message that's still there (007 allowed deleted ones too).
    IF p_reply_to IS NOT NULL
        AND NOT EXISTS
        (
            SELECT 1
            FROM message
            WHERE
                message_id = p_reply_to
                AND conversation_id = p_conv
                AND deleted_at IS NULL
                AND kind <> 'system'
        )
    THEN
        RAISE EXCEPTION 'You can only quote a message from this chat';
    END IF;

    INSERT INTO message
    (
        conversation_id
        , sender_id
        , kind
        , body
        , reply_to_id
    )
    VALUES
    (
        p_conv
        , me
        , p_kind
        , p_body
        , p_reply_to
    )
    RETURNING *
    INTO m;
    UPDATE conversation_member
    SET last_read_at = NOW()
    WHERE
        conversation_id = p_conv
        AND rider_id = me;
    RETURN m;
END $$;
