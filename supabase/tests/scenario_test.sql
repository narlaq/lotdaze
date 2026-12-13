-- =============================================================================
-- Scenario test: 4 riders, run against a fresh database after all migrations.
-- Simulates each login by setting the JWT subject the way Supabase does.
-- Every check is an assertion: any wrong result stops the run with an error.
--
-- Local / CI:  psql -v ON_ERROR_STOP=1 -f supabase/tests/ci_bootstrap.sql
--              (apply supabase/migrations/*.sql in order)
--              psql -v ON_ERROR_STOP=1 -f supabase/tests/scenario_test.sql
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
\set A '''aaaaaaaa-0000-0000-0000-000000000001'''
\set B '''bbbbbbbb-0000-0000-0000-000000000002'''
\set C '''cccccccc-0000-0000-0000-000000000003'''
\set D '''dddddddd-0000-0000-0000-000000000004'''

CREATE FUNCTION pg_temp.expect(label text, actual anyelement, expected anyelement)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    IF actual IS DISTINCT FROM expected THEN
        RAISE EXCEPTION 'FAIL: % (got %, expected %)', label, actual, expected;
    END IF;
    RAISE NOTICE 'pass: %', label;
END $$;
CREATE FUNCTION pg_temp.expect_error(label text, stmt text, pattern text)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE stmt;
    RAISE EXCEPTION 'FAIL: % (no error raised)', label;
EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE 'FAIL:%' THEN RAISE; END IF;
    IF SQLERRM !~* pattern THEN
        RAISE EXCEPTION 'FAIL: % (wrong error: %)', label, SQLERRM;
    END IF;
    RAISE NOTICE 'pass: %', label;
END $$;
CREATE FUNCTION pg_temp.as_rider(p_sub text) RETURNS void LANGUAGE sql AS
$$ SELECT set_config('request.jwt.claim.sub', p_sub, false) $$;

SET client_min_messages = notice;
SET ROLE authenticated;
-- Tests call internal helpers like fn_me() directly. The app can't: `private` isn't exposed by the API.
SET search_path = public, private, extensions;

SELECT pg_temp.as_rider(:A); SELECT FROM fn_create_profile('ace_wheelies', true, true,  p_display_name => 'Ace', p_home_area =>  'Kalamazoo, MI');
SELECT pg_temp.as_rider(:B); SELECT FROM fn_create_profile('bree636', true, true,       p_display_name => 'Bree', p_home_area => 'Portage, MI');
SELECT pg_temp.as_rider(:C); SELECT FROM fn_create_profile('cole.12oclock', true, true, p_display_name => 'Cole', p_home_area => 'Battle Creek, MI');
SELECT pg_temp.as_rider(:D); SELECT FROM fn_create_profile('dre_stoppies', true, true,  p_display_name => 'Dre', p_home_area =>  'Kalamazoo, MI');
RESET ROLE; CREATE TEMP TABLE ids AS SELECT handle::text, rider_id FROM rider; GRANT SELECT ON ids TO authenticated; SET ROLE authenticated;

-- 1. Friend request + accept --------------------------------------------------
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('request starts pending',
    (fn_request_connection((SELECT rider_id FROM ids WHERE handle = 'bree636'))).status, 'pending'::connection_status);
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('Bree sees incoming request',
    (SELECT relation FROM vw_my_connections WHERE handle = 'ace_wheelies'), 'incoming');
SELECT pg_temp.expect('Bree accepts',
    (fn_respond_connection((SELECT rider_id FROM ids WHERE handle = 'ace_wheelies'), true)).status, 'accepted'::connection_status);

-- 2. Friends-only lot day, spot revealed the day before ----------------------
SELECT pg_temp.as_rider(:A);
INSERT INTO bike (rider_id, make, model, model_year, is_primary) VALUES (fn_me(), 'Kawasaki', 'ZX-6R', 2009, true);
SELECT FROM fn_create_event('LOT_DAY', 'Sunday Lot Day', now() + interval '5 days', 'Portage, MI',
    p_visibility => 'friends', p_location_reveal_at => now() + interval '4 days',
    p_place_name => 'Old Kmart lot', p_meet_notes => 'back by the docks');
SELECT pg_temp.expect('host always sees the spot',
    (SELECT place_name FROM vw_upcoming_events WHERE title = 'Sunday Lot Day'), 'Old Kmart lot');
SELECT pg_temp.expect('host auto-RSVPd going',
    (SELECT going_count FROM vw_upcoming_events WHERE title = 'Sunday Lot Day'), 1::bigint);

-- 3. Friend sees event but not spot; stranger sees nothing -------------------
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('friend sees the event',
    (SELECT count(*) FROM vw_upcoming_events WHERE title = 'Sunday Lot Day'), 1::bigint);
SELECT pg_temp.expect('friend cannot see spot before reveal',
    (SELECT location_visible FROM vw_upcoming_events WHERE title = 'Sunday Lot Day'), false);
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('stranger sees no friends-only event',
    (SELECT count(*) FROM vw_upcoming_events), 0::bigint);

-- 4. Crew with join-by-request ----------------------------------------------
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_org('Kzoo Stunt Crew', 'kzoo-stunt', 'crew', 'request');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('join request is pending',
    (fn_join_org((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'))).status, 'requested'::member_status);
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('admin approves',
    (fn_review_join_request((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'),
                            (SELECT rider_id FROM ids WHERE handle = 'cole.12oclock'), true)).status,
    'active'::member_status);

-- 5. Crew-only ride out, cap 2, spot only after RSVP --------------------------
SELECT FROM fn_create_event('RIDE_OUT', 'Crew Ride Out', now() + interval '3 days', 'Kalamazoo, MI',
    p_visibility => 'org', p_host_org_id => (SELECT org_id FROM org WHERE slug = 'kzoo-stunt'),
    p_capacity => 2::smallint, p_location_requires_rsvp => true, p_place_name => 'Shop on Westnedge');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('member sees crew event, spot hidden until RSVP',
    (SELECT location_visible FROM vw_upcoming_events WHERE title = 'Crew Ride Out'), false);
SELECT FROM fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Crew Ride Out'), 'going');
SELECT pg_temp.expect('spot shows after RSVP',
    (SELECT place_name FROM vw_upcoming_events WHERE title = 'Crew Ride Out'), 'Shop on Westnedge');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('non-member cannot see crew event',
    (SELECT count(*) FROM vw_upcoming_events WHERE title = 'Crew Ride Out'), 0::bigint);

-- 6. Capacity + waitlist + auto-promotion ------------------------------------
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_invite_to_event((SELECT event_id FROM event WHERE title = 'Crew Ride Out'),
                               (SELECT rider_id FROM ids WHERE handle = 'bree636'));
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('invitee over capacity goes to waitlist',
    (fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Crew Ride Out'), 'going')).response,
    'waitlist'::rsvp_response);
SELECT pg_temp.as_rider(:C);
SELECT FROM fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Crew Ride Out'), 'not_going');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('waitlisted rider promoted when a spot opens',
    (SELECT response FROM vw_event_attendees
      WHERE handle = 'bree636' AND event_id = (SELECT event_id FROM event WHERE title = 'Crew Ride Out')),
    'going'::rsvp_response);

-- 7. Blocking hides everything both ways -------------------------------------
SELECT FROM fn_create_event('SHOW', 'Fall Bike Show', now() + interval '10 days', 'Kalamazoo, MI',
    p_visibility => 'public');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('public event visible',
    (SELECT count(*) FROM vw_upcoming_events WHERE title = 'Fall Bike Show'), 1::bigint);
SELECT fn_block_rider((SELECT rider_id FROM ids WHERE handle = 'ace_wheelies'));
SELECT pg_temp.expect('blocker no longer sees host''s public event',
    (SELECT count(*) FROM vw_upcoming_events WHERE title = 'Fall Bike Show'), 0::bigint);
SELECT pg_temp.expect('blocker cannot see blocked profile',
    (SELECT count(*) FROM vw_rider_profile WHERE handle = 'ace_wheelies'), 0::bigint);
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('blocked rider cannot see blocker profile',
    (SELECT count(*) FROM vw_rider_profile WHERE handle = 'dre_stoppies'), 0::bigint);
DO $$ BEGIN
    PERFORM fn_request_connection((SELECT rider_id FROM ids WHERE handle = 'dre_stoppies'));
    RAISE EXCEPTION 'FAIL: blocked rider could send a friend request';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'FAIL%' THEN RAISE; END IF;
    RAISE NOTICE 'pass: blocked rider cannot send a friend request';
END $$;

-- 8. Things that must be refused ---------------------------------------------
SELECT pg_temp.as_rider(:C);
DO $$ BEGIN
    BEGIN
        INSERT INTO event_rsvp (event_id, rider_id, response)
        SELECT event_id, fn_me(), 'going' FROM event LIMIT 1;
        RAISE EXCEPTION 'FAIL: direct RSVP insert allowed';
    EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'pass: direct RSVP insert blocked'; END;
    BEGIN
        UPDATE rider SET status = 'suspended' WHERE rider_id = fn_me();
        RAISE EXCEPTION 'FAIL: rider changed own status';
    EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'pass: rider cannot change own status'; END;
    BEGIN
        PERFORM fn_post_event_update((SELECT event_id FROM event WHERE title = 'Crew Ride Out'), 'hijack');
        RAISE EXCEPTION 'FAIL: non-host posted an update';
    EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'pass: non-host cannot post updates'; END;
END $$;
SELECT pg_temp.expect_error('audit log is not reachable by clients at all', 'SELECT count(*) FROM audit_log', 'permission denied');
SELECT fn_leave_org((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'));
SELECT pg_temp.as_rider(:A);
DO $$ BEGIN
    PERFORM fn_leave_org((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'));
    RAISE EXCEPTION 'FAIL: owner left without handing off';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'FAIL%' THEN RAISE; END IF;
    RAISE NOTICE 'pass: owner must hand off before leaving';
END $$;

-- 9. Cancel via host update --------------------------------------------------
SELECT FROM fn_post_event_update((SELECT event_id FROM event WHERE title = 'Sunday Lot Day'),
                                 'Rain all day, calling it', 'canceled');
SELECT pg_temp.expect('canceled update cancels the event',
    (SELECT status FROM event WHERE title = 'Sunday Lot Day'), 'canceled'::event_status);

-- 10. Turnout view ------------------------------------------------------------
SELECT pg_temp.expect('turnout counts going riders as no-shows before check-in',
    (SELECT no_shows FROM vw_event_turnout WHERE title = 'Crew Ride Out'), 2::bigint);

-- =============================================================================
-- 11. DECORUM (006)
-- =============================================================================
\set E '''eeeeeeee-0000-0000-0000-000000000005'''
\set F '''ffffffff-0000-0000-0000-000000000006'''
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect_error('sign-up without 18+ attestation refused',
    $q$SELECT fn_create_profile('eve.wrench', false, true)$q$, '18 and older');
SELECT pg_temp.expect_error('sign-up without accepting terms refused',
    $q$SELECT fn_create_profile('eve.wrench', true, false)$q$, 'accept the terms');
SELECT FROM fn_create_profile('eve.wrench', true, true, p_display_name => 'Eve');
SELECT pg_temp.as_rider(:F);
SELECT FROM fn_create_profile('bree_newphone', true, true, p_display_name => 'Bree (new phone)');
RESET ROLE; INSERT INTO ids SELECT handle::text, rider_id FROM rider WHERE handle IN ('eve.wrench', 'bree_newphone'); SET ROLE authenticated;
SELECT pg_temp.expect('terms version recorded at sign-up',
    (SELECT terms_version FROM vw_me), '2026-11-28');

SELECT pg_temp.as_rider(:A);
SELECT FROM fn_save_spot('Old Kmart lot', p_address => '123 Westnedge Ave');
SELECT FROM fn_record_spot_permission((SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'), 'owner_written',
    p_granted_on => current_date - 1, p_expires_on => current_date + 365,
    p_granted_by_name => 'Dave (property manager)', p_granted_by_contact => '269-555-0100',
    p_scope_notes => 'Sundays 10-4, gone by dark');
SELECT FROM fn_create_event('LOT_DAY', 'Rules Lot Day', now() + interval '2 days', 'Portage, MI',
    p_visibility => 'public', p_house_rules => 'Respect the lot. No street riding on the way out.',
    p_spot_id => (SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'));

SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('lot permission shows as confirmed',
    (SELECT permission_status FROM vw_event_decorum
      WHERE event_id = (SELECT event_id FROM event WHERE title = 'Rules Lot Day')), 'confirmed');
SELECT pg_temp.expect('owner contact details private to the spot owner',
    (SELECT count(*) FROM spot_permission), 0::bigint);
SELECT pg_temp.expect('no spot on file = unconfirmed (encouraged, not forced)',
    (SELECT permission_status FROM vw_event_decorum
      WHERE event_id = (SELECT event_id FROM event WHERE title = 'Fall Bike Show')), 'unconfirmed');
SELECT pg_temp.expect_error('RSVP going without acknowledging house rules refused',
    $q$SELECT fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Rules Lot Day'), 'going')$q$,
    'acknowledge the house rules');
SELECT FROM fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Rules Lot Day'), 'going', p_ack_rules => true);
SELECT pg_temp.expect('acknowledgment recorded',
    (SELECT i_acknowledged_rules FROM vw_event_decorum
      WHERE event_id = (SELECT event_id FROM event WHERE title = 'Rules Lot Day')), true);

SELECT pg_temp.as_rider(:A);
INSERT INTO event_coordination (event_id, agency_name, agency_kind, contact_name, contact_info, contacted_on,
                                method, recorded_by)
SELECT event_id, 'Portage PD', 'police', 'Sgt. Example', 'front desk', current_date, 'in_person', fn_me()
FROM event WHERE title = 'Crew Ride Out';
INSERT INTO event_role (event_id, rider_id, role, assigned_by)
SELECT event_id, fn_me(), 'road_captain', fn_me() FROM event WHERE title = 'Crew Ride Out';
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('riders see the "officials coordinated" badge',
    (SELECT officials_coordinated FROM vw_event_decorum
      WHERE event_id = (SELECT event_id FROM event WHERE title = 'Crew Ride Out')), true);
SELECT pg_temp.expect('riders cannot see coordination contact details',
    (SELECT count(*) FROM event_coordination), 0::bigint);
SELECT pg_temp.expect('ride out shows its road captain',
    (SELECT roles -> 0 ->> 'role' FROM vw_event_decorum
      WHERE event_id = (SELECT event_id FROM event WHERE title = 'Crew Ride Out')), 'road_captain');

-- =============================================================================
-- 12. MESSAGING (007)
-- =============================================================================
SELECT pg_temp.expect('RSVP going put Bree in the ride-out chat',
    (SELECT count(*) FROM vw_my_conversations WHERE title = 'Crew Ride Out'), 1::bigint);
SELECT FROM fn_send_message((SELECT conversation_id FROM conversation c JOIN event e USING (event_id)
                             WHERE e.title = 'Crew Ride Out'), 'Who''s bringing the cones?');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('RSVP not going = out of the chat',
    (SELECT count(*) FROM vw_my_conversations WHERE title = 'Crew Ride Out'), 0::bigint);
SELECT pg_temp.expect('left the crew = out of the crew chat',
    (SELECT count(*) FROM vw_my_conversations WHERE kind = 'crew'), 0::bigint);

-- Spot drops in chat follow the location reveal rule.
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('LOT_DAY', 'Reveal Lot Day', now() + interval '3 days', 'Portage, MI',
    p_visibility => 'friends', p_location_reveal_at => now() + interval '2 days', p_place_name => 'TBA lot');
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Reveal Lot Day'), 'maybe');
SELECT pg_temp.expect_error('non-host cannot drop the spot',
    $q$SELECT fn_send_message((SELECT conversation_id FROM conversation c JOIN event e USING (event_id)
                               WHERE e.title = 'Reveal Lot Day'), 'it''s at my place', 'location')$q$,
    'Only hosts can post the spot');
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_send_message((SELECT conversation_id FROM conversation c JOIN event e USING (event_id)
                             WHERE e.title = 'Reveal Lot Day'), 'Back lot behind the old Kmart', 'location');
SELECT FROM fn_send_message((SELECT conversation_id FROM conversation c JOIN event e USING (event_id)
                             WHERE e.title = 'Reveal Lot Day'), 'Spot drops Saturday. Bring water.');
SELECT pg_temp.expect('host sees both messages',
    (SELECT count(*) FROM message m JOIN conversation c USING (conversation_id) JOIN event e USING (event_id)
      WHERE e.title = 'Reveal Lot Day'), 2::bigint);
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('member sees the chat but not the spot drop before reveal',
    (SELECT string_agg(m.kind, ',') FROM message m JOIN conversation c USING (conversation_id) JOIN event e USING (event_id)
      WHERE e.title = 'Reveal Lot Day'), 'text');

-- DMs: friends open, strangers = message request (if the rider's DM circle allows strangers).
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect_error('default DM circle: a stranger can''t even send a request',
    $q$SELECT fn_start_dm((SELECT rider_id FROM ids WHERE handle = 'dre_stoppies'))$q$, 'ridden with');
SELECT pg_temp.as_rider(:D);
UPDATE rider_privacy SET dm_circle = 'everyone' WHERE rider_id = fn_me();
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('DM to a non-friend starts as a request',
    (fn_start_dm((SELECT rider_id FROM ids WHERE handle = 'dre_stoppies'))).dm_status, 'requested');
SELECT FROM fn_send_message((SELECT conversation_id FROM vw_my_conversations WHERE kind = 'dm'), 'Saw your stoppies, sick');
SELECT pg_temp.expect_error('only one message until they accept',
    $q$SELECT fn_send_message((SELECT conversation_id FROM vw_my_conversations WHERE kind = 'dm'), 'hello??')$q$,
    'Wait for them to accept');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('recipient sees an incoming request',
    (SELECT is_incoming_request FROM vw_my_conversations WHERE kind = 'dm'), true);
SELECT FROM fn_respond_dm_request((SELECT conversation_id FROM vw_my_conversations WHERE kind = 'dm'), true);
SELECT FROM fn_send_message((SELECT conversation_id FROM vw_my_conversations WHERE kind = 'dm'), 'Appreciate it!');
SELECT pg_temp.expect('accepted DM flows both ways',
    (SELECT count(*) FROM message m JOIN vw_my_conversations v USING (conversation_id) WHERE v.kind = 'dm'), 2::bigint);

-- Quoting stays inside the chat (023).
RESET ROLE;
CREATE TEMP TABLE quote_ids AS
    SELECT
        (SELECT message_id FROM message WHERE body = 'Saw your stoppies, sick') AS dm_msg
        , (SELECT message_id FROM message WHERE body = 'Who''s bringing the cones?') AS other_chat_msg;
GRANT SELECT ON quote_ids TO authenticated;
SET ROLE authenticated;
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('a rider can quote a message in the same chat',
    (fn_send_message((SELECT conversation_id FROM vw_my_conversations WHERE kind = 'dm'), 'Thanks, been practicing',
        p_reply_to => (SELECT dm_msg FROM quote_ids))).reply_to_id = (SELECT dm_msg FROM quote_ids), true);
SELECT pg_temp.expect_error('quoting a message from another chat is refused',
    $q$SELECT fn_send_message((SELECT conversation_id FROM vw_my_conversations WHERE kind = 'dm'), 'look at this',
        p_reply_to => (SELECT other_chat_msg FROM quote_ids))$q$, 'only quote a message from this chat');
SELECT pg_temp.as_rider(:C);
SELECT fn_delete_message((SELECT dm_msg FROM quote_ids));
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('a deleted message can''t be quoted',
    $q$SELECT fn_send_message((SELECT conversation_id FROM vw_my_conversations WHERE kind = 'dm'), 'what was that?',
        p_reply_to => (SELECT dm_msg FROM quote_ids))$q$, 'only quote a message from this chat');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('cannot DM someone who blocked you',
    $q$SELECT fn_start_dm((SELECT rider_id FROM ids WHERE handle = 'dre_stoppies'))$q$, 'Rider not found');
SELECT pg_temp.expect('crew owner is in the crew chat',
    (SELECT count(*) FROM vw_my_conversations WHERE kind = 'crew'), 1::bigint);

-- After the event: read-only.
SELECT FROM fn_create_event('LOT_DAY', 'Past Lot Day', now() - interval '30 minutes', 'Portage, MI',
    p_visibility => 'public', p_ends_at => now() - interval '5 minutes',
    p_spot_id => (SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'));
SELECT pg_temp.expect_error('chat is read-only once the event is over',
    $q$SELECT fn_send_message((SELECT conversation_id FROM conversation c JOIN event e USING (event_id)
                               WHERE e.title = 'Past Lot Day'), 'anyone find a glove?')$q$, 'read-only');

-- Reports.
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_report('rider', (SELECT rider_id FROM ids WHERE handle = 'cole.12oclock'), 'spam', 'test report');
SELECT pg_temp.expect('reporter sees own report', (SELECT count(*) FROM report), 1::bigint);
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('others cannot see reports', (SELECT count(*) FROM report), 0::bigint);

-- Staged deletion: hide -> moderator review window -> purge.
RESET ROLE;
CREATE TEMP TABLE ride_chat AS
    SELECT conversation_id FROM conversation WHERE event_id = (SELECT event_id FROM event WHERE title = 'Crew Ride Out');
GRANT SELECT ON ride_chat TO authenticated;
UPDATE conversation SET hidden_at = now() - interval '1 minute'
WHERE conversation_id = (SELECT conversation_id FROM ride_chat);
INSERT INTO platform_staff (rider_id, role) SELECT rider_id, 'moderator' FROM ids WHERE handle = 'dre_stoppies';
SET ROLE authenticated;
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('hidden chat disappears for members',
    (SELECT count(*) FROM vw_my_conversations WHERE title = 'Crew Ride Out'), 0::bigint);
SELECT pg_temp.expect('hidden chat messages unreadable by members',
    (SELECT count(*) FROM message m JOIN conversation c USING (conversation_id)
      WHERE c.event_id = (SELECT event_id FROM event WHERE title = 'Crew Ride Out')), 0::bigint);
SELECT pg_temp.expect_error('non-moderator cannot use the review path',
    $q$SELECT fn_admin_review_conversation((SELECT conversation_id FROM conversation c JOIN event e USING (event_id)
                                             WHERE e.title = 'Crew Ride Out'), 'curious')$q$, 'Moderators only');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('moderator can review a hidden chat before purge',
    (SELECT count(*) FROM fn_admin_review_conversation((SELECT conversation_id FROM ride_chat), 'report review')),
    1::bigint);
RESET ROLE;
SELECT pg_temp.expect('moderator review is written to the audit log',
    (SELECT count(*) FROM audit_log WHERE new_row ->> 'action' = 'admin_review'), 1::bigint);
UPDATE conversation SET purge_at = now() - interval '1 minute'
WHERE event_id = (SELECT event_id FROM event WHERE title = 'Crew Ride Out');
SELECT pg_temp.expect('purge job deletes messages past 30 days', fn_run_chat_lifecycle() >= 1, true);
SELECT pg_temp.expect('purged chat has no messages left',
    (SELECT count(*) FROM message m JOIN conversation c USING (conversation_id)
      WHERE c.event_id = (SELECT event_id FROM event WHERE title = 'Crew Ride Out')), 0::bigint);
SET ROLE authenticated;

-- =============================================================================
-- 13. PROPER BOLTSTACK (008)
-- =============================================================================
RESET ROLE;
INSERT INTO pbs.staff (rider_id, role) SELECT rider_id, 'pbs_admin' FROM ids WHERE handle = 'ace_wheelies';
SET ROLE authenticated;
SELECT pg_temp.as_rider(:A);
SELECT fn_pbs_upsert_vibe('FIRSTS', 'Firsts');
SELECT fn_pbs_upsert_accomplishment('FIRST_LOT_DAY', 'FIRSTS', 'First lot day');
SELECT fn_pbs_upsert_accomplishment('TWELVE_OCLOCK', 'FIRSTS', '12 o''clock wheelie',
                                    p_min_witnesses => 2::smallint, p_evidence_guidance => 'Video preferred');

RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('catalog is public (the 100 from 026 + 2 test ones)', (SELECT count(*) FROM fn_pbs_catalog()), 102::bigint);
SELECT pg_temp.expect_error('PBS tables are not reachable directly',
    'SELECT count(*) FROM pbs.holder', 'permission denied');
RESET ROLE; SET ROLE authenticated;

SELECT pg_temp.as_rider(:B);
CREATE TEMP TABLE codes AS SELECT 'bree'::text AS who, public_code FROM fn_pbs_create_my_holder('Bree');
GRANT SELECT ON codes TO anon;
SELECT pg_temp.as_rider(:C); INSERT INTO codes SELECT 'cole', public_code FROM fn_pbs_create_my_holder('Cole');
SELECT pg_temp.as_rider(:D); INSERT INTO codes SELECT 'dre',  public_code FROM fn_pbs_create_my_holder('Dre');
SELECT pg_temp.expect_error('one PBS profile per account',
    $q$SELECT fn_pbs_create_my_holder('Dre again')$q$, 'already have');

-- logged -> witnessed -> proper
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_pbs_log_award('first_lot_day', now() - interval '1 hour',
    p_event_id => (SELECT event_id FROM event WHERE title = 'Past Lot Day'), p_area => 'Portage, MI');
SELECT pg_temp.expect('self-logged accomplishment starts as logged',
    (SELECT stage FROM fn_pbs_my_awards() WHERE accomplishment_code = 'FIRST_LOT_DAY'), 'logged');
SELECT pg_temp.expect_error('cannot witness your own',
    $q$SELECT fn_pbs_witness((SELECT award_id FROM fn_pbs_my_awards() WHERE accomplishment_code = 'FIRST_LOT_DAY'))$q$,
    'own accomplishment');
SELECT pg_temp.expect_error('cannot log the same accomplishment twice',
    $q$SELECT fn_pbs_log_award('FIRST_LOT_DAY', now())$q$, 'Already logged');
CREATE TEMP TABLE awards AS SELECT award_id, accomplishment_code FROM fn_pbs_my_awards();
SELECT pg_temp.expect_error('non-stamper cannot stamp',
    $q$SELECT fn_pbs_stamp((SELECT award_id FROM awards WHERE accomplishment_code = 'FIRST_LOT_DAY'), 'PBS-0001')$q$,
    'Stampers only');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('cannot stamp before it is witnessed',
    $q$SELECT fn_pbs_stamp((SELECT award_id FROM awards WHERE accomplishment_code = 'FIRST_LOT_DAY'), 'PBS-0001')$q$,
    'Needs 1 witness');
SELECT pg_temp.as_rider(:C);
SELECT fn_pbs_witness((SELECT award_id FROM awards WHERE accomplishment_code = 'FIRST_LOT_DAY'), 'Was right there');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('one witness (default) = witnessed, proper pending',
    (SELECT stage FROM fn_pbs_my_awards() WHERE accomplishment_code = 'FIRST_LOT_DAY'), 'witnessed');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('stamper issues the proper',
    fn_pbs_stamp((SELECT award_id FROM awards WHERE accomplishment_code = 'FIRST_LOT_DAY'), 'pbs-0001', p_initials => 'aw'), 'PBS-0001');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('stamped = proper (fully valid)',
    (SELECT stage FROM fn_pbs_my_awards() WHERE accomplishment_code = 'FIRST_LOT_DAY'), 'proper');

RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('anyone can verify a washer serial',
    (SELECT status || ':' || holder_name FROM fn_pbs_verify_washer('pbs-0001')), 'valid:Bree');
SELECT pg_temp.expect('public stack shows propers',
    (SELECT count(*) FROM fn_pbs_holder_stack((SELECT public_code FROM codes WHERE who = 'bree'))), 1::bigint);
RESET ROLE; SET ROLE authenticated;

-- A friend logs it for you -> they're the first witness. This one needs 2.
SELECT pg_temp.as_rider(:C);
SELECT FROM fn_pbs_log_award('TWELVE_OCLOCK', now() - interval '2 hours', 'video', 'https://example.com/clip.mp4',
                             p_for_holder_code => (SELECT public_code FROM codes WHERE who = 'bree'));
SELECT pg_temp.as_rider(:B);
INSERT INTO awards SELECT award_id, accomplishment_code FROM fn_pbs_my_awards() WHERE accomplishment_code = 'TWELVE_OCLOCK';
SELECT pg_temp.expect('friend who logged it counts as a witness',
    (SELECT witness_count FROM fn_pbs_my_awards() WHERE accomplishment_code = 'TWELVE_OCLOCK'), 1::bigint);
SELECT pg_temp.expect('needs its own minimum (2) before witnessed',
    (SELECT stage FROM fn_pbs_my_awards() WHERE accomplishment_code = 'TWELVE_OCLOCK'), 'logged');
SELECT pg_temp.as_rider(:D);
SELECT fn_pbs_witness((SELECT award_id FROM awards WHERE accomplishment_code = 'TWELVE_OCLOCK'));
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('partial (witnessed, no proper yet) is kept',
    (SELECT stage FROM fn_pbs_my_awards() WHERE accomplishment_code = 'TWELVE_OCLOCK'), 'witnessed');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('LotDaze profile shows only stamped propers',
    (SELECT count(*) FROM fn_rider_propers((SELECT rider_id FROM ids WHERE handle = 'bree636'))), 1::bigint);

-- Staff-made profile for someone not on the app, claimed later with its one-time code.
SELECT pg_temp.as_rider(:A);
CREATE TEMP TABLE staff_holder AS SELECT * FROM fn_pbs_staff_create_holder('Eve');
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect_error('wrong claim code refused',
    $q$SELECT fn_pbs_claim_holder((SELECT public_code FROM staff_holder), 'NOPE123456')$q$, 'Code not valid');
SELECT pg_temp.expect('right claim code links the profile',
    fn_pbs_claim_holder((SELECT public_code FROM staff_holder), lower((SELECT claim_code FROM staff_holder))),
    (SELECT holder_id FROM staff_holder));
SELECT pg_temp.as_rider(:F);
SELECT pg_temp.expect_error('claim code is single-use',
    $q$SELECT fn_pbs_claim_holder((SELECT public_code FROM staff_holder), (SELECT claim_code FROM staff_holder))$q$,
    'Code not valid');

-- Migration, path 1: old account confirms.
SELECT FROM fn_pbs_request_migration((SELECT public_code FROM codes WHERE who = 'bree'), 'old_account_confirm');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('old account is notified of the request',
    (SELECT count(*) FROM notification WHERE kind = 'pbs_migration_requested'), 1::bigint);
SELECT fn_pbs_answer_migration((SELECT (payload ->> 'migration_id')::uuid FROM notification
                                 WHERE kind = 'pbs_migration_requested'), true);
SELECT pg_temp.expect('old account no longer holds the profile', (SELECT count(*) FROM fn_pbs_my_awards()), 0::bigint);
SELECT pg_temp.as_rider(:F);
SELECT pg_temp.expect('new account has every award, partials included',
    (SELECT count(*) FROM fn_pbs_my_awards()), 2::bigint);
SELECT pg_temp.expect('new account notified', (SELECT count(*) FROM notification
    WHERE kind = 'pbs_migration_completed' AND payload ->> 'direction' = 'moved_here'), 1::bigint);

-- Migration, path 2: old account unreachable -> witness statement + admin + waiting period.
SELECT pg_temp.as_rider(:B);   -- Bree's old account is free again; pretend it's Cole's new account
CREATE TEMP TABLE mig AS SELECT fn_pbs_request_migration((SELECT public_code FROM codes WHERE who = 'cole'),
    'admin_review', (SELECT public_code FROM codes WHERE who = 'dre'), 'This is Cole, he lost his phone') AS id;
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('only the configured admin role decides migrations',
    $q$SELECT fn_pbs_decide_migration((SELECT id FROM mig), true, 'ok')$q$, 'Not allowed');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('admin approval waits out the waiting period',
    $q$SELECT fn_pbs_decide_migration((SELECT id FROM mig), true, 'ok')$q$, 'Waiting period');
RESET ROLE;
UPDATE pbs.migration SET eligible_at = now() - interval '1 minute' WHERE migration_id = (SELECT id FROM mig);
SET ROLE authenticated; SELECT pg_temp.as_rider(:A);
SELECT fn_pbs_decide_migration((SELECT id FROM mig), true, 'Verified with Dre in person');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('old account notified it moved away',
    (SELECT count(*) FROM notification WHERE payload ->> 'direction' = 'moved_away'), 1::bigint);

-- Challenge upheld -> voided, still visible as voided.
SELECT pg_temp.as_rider(:D);
SELECT fn_pbs_challenge((SELECT award_id FROM awards WHERE accomplishment_code = 'FIRST_LOT_DAY'),
                        'Test challenge: claims a lot day that was not attended');
SELECT pg_temp.as_rider(:A);
RESET ROLE;
CREATE TEMP TABLE ch AS SELECT challenge_id FROM pbs.challenge;
GRANT SELECT ON ch TO authenticated;
SET ROLE authenticated; SELECT pg_temp.as_rider(:A);
SELECT fn_pbs_rule_challenge((SELECT challenge_id FROM ch), true, 'Upheld for test');
RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('voided washer verifies as voided',
    (SELECT status FROM fn_pbs_verify_washer('PBS-0001')), 'voided');

-- =============================================================================
-- 14. PROVING GROUND (009)
-- =============================================================================
RESET ROLE; SET ROLE authenticated;
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect_error('only hosts file the after-event report',
    $q$SELECT fn_file_event_report((SELECT event_id FROM event WHERE title = 'Past Lot Day'), 10)$q$, 'Only hosts');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('report waits until the event has started',
    $q$SELECT fn_file_event_report((SELECT event_id FROM event WHERE title = 'Rules Lot Day'), 10)$q$, 'not started');
SELECT pg_temp.expect_error('incidents need a summary',
    $q$SELECT fn_file_event_report((SELECT event_id FROM event WHERE title = 'Past Lot Day'), 40, true, 1::smallint)$q$,
    'event_report_check');
SELECT FROM fn_file_event_report((SELECT event_id FROM event WHERE title = 'Past Lot Day'), 40, true, 0::smallint,
                                 p_police_contact => 'friendly_check', p_notes => 'Officer stopped by, all good');
SELECT pg_temp.expect('report marks the event completed',
    (SELECT status FROM event WHERE title = 'Past Lot Day'), 'completed'::event_status);

RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('small cells suppressed (1 event < 3)', (SELECT count(*) FROM fn_public_stats()), 0::bigint);
RESET ROLE;
UPDATE app_setting SET value = '1' WHERE key = 'stats_min_events_per_cell';
SET ROLE anon;
SELECT pg_temp.expect('public stats: area, headcount, permission rate, police contact outcome',
    (SELECT area || '|' || events || '|' || headcount || '|' || permission_confirmed_pct || '|' ||
            left_clean_pct || '|' || incident_free_events || '|' || police_contacts::text
     FROM fn_public_stats('Portage, MI')),
    'portage, mi|1|40|100.0|100.0|1|{"friendly_check": 1}');
RESET ROLE; SET ROLE authenticated; SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('host track record visible to riders',
    (SELECT events_completed || '/' || incident_free FROM fn_track_record(p_host_rider => (SELECT rider_id FROM ids WHERE handle = 'ace_wheelies'))),
    '1/1');
SELECT pg_temp.as_rider(:A);
SELECT fn_set_my_stats_sharing(false);
RESET ROLE; SET ROLE anon;
SELECT pg_temp.expect('one-toggle opt-out removes the host''s events', (SELECT count(*) FROM fn_public_stats()), 0::bigint);

-- =============================================================================
-- 16. NEAR ME (010/011): home city, chosen city, device point — and no spot leaks
-- =============================================================================
RESET ROLE; SET ROLE authenticated;
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('city search puts the prefix match first',
    (SELECT label FROM fn_search_places('portag', 'MI') LIMIT 1), 'Portage, MI');
SELECT pg_temp.expect('city search tolerates a typo',
    (SELECT count(*) > 0 FROM fn_search_places('Kalamazo')), true);
SELECT pg_temp.expect_error('near-home needs a home city', 'SELECT * FROM fn_events_near_home(25)', 'home city first');
UPDATE rider SET home_place_id = (SELECT place_id FROM fn_search_places('Portage', 'MI') LIMIT 1) WHERE rider_id = fn_me();

SELECT pg_temp.as_rider(:A);
UPDATE rider SET home_place_id = (SELECT place_id FROM fn_search_places('Kalamazoo', 'MI') LIMIT 1) WHERE rider_id = fn_me();
SELECT FROM fn_create_event('LOT_DAY', 'Kzoo Spot A', now() + interval '4 days', 'Kalamazoo, MI', p_visibility => 'public',
    p_location_requires_rsvp => false, p_place_name => 'North lot', p_latitude => 42.3300, p_longitude => -85.5900);
SELECT FROM fn_create_event('LOT_DAY', 'Kzoo Spot B', now() + interval '5 days', 'Kalamazoo, MI', p_visibility => 'public',
    p_place_name => 'South lot', p_latitude => 42.2400, p_longitude => -85.6100, p_location_reveal_at => now() + interval '4 days');
SELECT FROM fn_create_event('HANG_OUT', 'Kzoo Friends Only', now() + interval '6 days', 'Kalamazoo, MI', p_visibility => 'friends');
SELECT FROM fn_create_event('BIKE_NIGHT', 'Detroit Bike Night', now() + interval '7 days', 'Detroit, MI', p_visibility => 'public');
UPDATE event SET area_place_id = (SELECT place_id FROM fn_search_places('Detroit', 'MI') LIMIT 1) WHERE title = 'Detroit Bike Night';
SELECT pg_temp.expect('new events default their area to the host''s home city',
    (SELECT p.name FROM event e JOIN place p ON p.place_id = e.area_place_id WHERE e.title = 'Kzoo Spot A'), 'Kalamazoo');

SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('near home (25 mi) finds the Kalamazoo events, not Detroit',
    (SELECT string_agg(card ->> 'title', ',' ORDER BY card ->> 'title') FROM fn_events_near_home(25)),
    'Kzoo Friends Only,Kzoo Spot A,Kzoo Spot B');
SELECT pg_temp.expect('distance is to the town center, so two different lots read the same',
    (SELECT count(DISTINCT distance_miles) FROM fn_events_near_home(25) WHERE card ->> 'title' LIKE 'Kzoo Spot%'), 1::bigint);
SELECT pg_temp.expect('a hidden spot stays hidden in search results',
    (SELECT card ->> 'place_name' FROM fn_events_near_home(25) WHERE card ->> 'title' = 'Kzoo Spot B'), NULL::text);
SELECT pg_temp.expect('a revealed spot comes back with coordinates for the Navigate button',
    (SELECT card ->> 'latitude' FROM fn_events_near_home(25) WHERE card ->> 'title' = 'Kzoo Spot A'), '42.330000');
SELECT pg_temp.expect('way-out-of-town: search near a chosen city',
    (SELECT string_agg(card ->> 'title', ',') FROM fn_events_near_place(
        (SELECT place_id FROM fn_search_places('Detroit', 'MI') LIMIT 1), 25)), 'Detroit Bike Night');
SELECT pg_temp.expect('device location gives the same answer as the matching home city',
    (SELECT count(*) FROM fn_events_near(42.2012345, -85.5800987, 25)), (SELECT count(*) FROM fn_events_near_home(25)));
SELECT pg_temp.expect('range is capped at 500 mi',
    (SELECT count(*) FROM fn_events_near_home(100000)) = (SELECT count(*) FROM fn_events_near_home(500)), true);
SELECT pg_temp.as_rider(:C);
UPDATE rider SET home_place_id = (SELECT place_id FROM fn_search_places('Kalamazoo', 'MI') LIMIT 1) WHERE rider_id = fn_me();
SELECT pg_temp.expect('access rules still apply: non-friend never sees the friends-only event',
    (SELECT count(*) FROM fn_events_near_home(25) WHERE card ->> 'title' = 'Kzoo Friends Only'), 0::bigint);

-- =============================================================================
-- 17. API PRIVILEGES (012) — Supabase's strict 2026 defaults are mirrored in ci_bootstrap.sql
-- =============================================================================
RESET ROLE;
SELECT pg_temp.expect('logged-out visitors hold no table privileges in public',
    (SELECT count(*) FROM information_schema.role_table_grants WHERE grantee = 'anon' AND table_schema = 'public'), 0::bigint);
SELECT pg_temp.expect('every table in public has row-level security on',
    (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public' AND c.relkind = 'r' AND NOT c.relrowsecurity), 0::bigint);
SELECT pg_temp.expect('internal jobs are not callable by signed-in riders',
    has_function_privilege('authenticated', 'fn_run_chat_lifecycle()', 'EXECUTE'), false);
SELECT pg_temp.expect('stats source view is not reachable directly',
    has_table_privilege('authenticated', 'vw_stats_events', 'SELECT'), false);
SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect_error('logged out: rider table refused', 'SELECT count(*) FROM rider', 'permission denied');
SELECT pg_temp.expect_error('logged out: city search needs a login', 'SELECT count(*) FROM fn_search_places(''Kal'')', 'permission denied');
RESET ROLE; SET ROLE authenticated;
SELECT pg_temp.as_rider(:B);
DO $$
DECLARE r text;
BEGIN
    -- Every read the web app makes (apps/web/src/lib/api.ts) must be allowed for a signed-in rider.
    FOREACH r IN ARRAY ARRAY['rider','place','event','event_type','conversation','message','bike',
        'vw_event_card','vw_upcoming_events','vw_event_decorum','vw_event_attendees','vw_my_conversations',
        'vw_my_connections','vw_my_orgs'] LOOP
        EXECUTE format('SELECT count(*) FROM %I', r);
    END LOOP;
    PERFORM * FROM fn_search_places('Kalamazoo');
    PERFORM * FROM fn_pbs_my_awards();
    RAISE NOTICE 'pass: every read the web app makes is allowed for a signed-in rider';
END $$;

-- =============================================================================
-- 18. PRIVATE BY DEFAULT + RESERVED NAMES + PRIVATE HELPERS (013)
-- =============================================================================
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('LOT_DAY', 'Quiet Lot Day', now() + interval '2 days', 'Kalamazoo, MI',
    p_place_name => 'Behind the old Meijer');
SELECT pg_temp.expect('a new event is invite-only unless the host opens it up',
    (SELECT visibility FROM event WHERE title = 'Quiet Lot Day'), 'invite_only'::event_visibility);
SELECT pg_temp.expect('a new event keeps the spot behind an RSVP by default',
    (SELECT location_requires_rsvp FROM event WHERE title = 'Quiet Lot Day'), true);
SELECT pg_temp.expect_error('crew-only needs a crew host',
    $q$SELECT fn_create_event('LOT_DAY', 'Bad Crew Day', now() + interval '2 days', 'Kalamazoo, MI', p_visibility => 'org')$q$,
    'hosted as a crew');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('a friend does not see an invite-only event they were not invited to',
    (SELECT count(*) FROM vw_upcoming_events WHERE title = 'Quiet Lot Day'), 0::bigint);
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_invite_to_event((SELECT event_id FROM event WHERE title = 'Quiet Lot Day'),
                               p_rider => (SELECT rider_id FROM ids WHERE handle = 'bree636'));
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('invited: sees the event, not the spot',
    (SELECT location_visible FROM vw_upcoming_events WHERE title = 'Quiet Lot Day'), false);
SELECT FROM fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Quiet Lot Day'), 'going', p_ack_rules => true);
SELECT pg_temp.expect('invited + going: spot shows',
    (SELECT place_name FROM vw_upcoming_events WHERE title = 'Quiet Lot Day'), 'Behind the old Meijer');
SELECT pg_temp.expect_error('a guest cannot pass along invites to a private event',
    format('SELECT fn_invite_to_event(%L, p_rider => %L)', (SELECT event_id FROM event WHERE title = 'Quiet Lot Day'),
           (SELECT rider_id FROM ids WHERE handle = 'cole.12oclock')), 'only the host');
SELECT pg_temp.as_rider(:A);
SELECT fn_revoke_event_invite((SELECT event_invite_id FROM event_invite i JOIN event e USING (event_id)
                               WHERE e.title = 'Quiet Lot Day' AND i.invited_rider_id = (SELECT rider_id FROM ids WHERE handle = 'bree636')));
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('revoked invite: the event (and spot) disappear even after an RSVP',
    (SELECT count(*) FROM vw_upcoming_events WHERE title = 'Quiet Lot Day'), 0::bigint);

-- Crew-hosted, invite-only: crew members don't see it until the crew is invited.
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_join_org((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'));
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_review_join_request((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'),
                                   (SELECT rider_id FROM ids WHERE handle = 'bree636'), true);
SELECT FROM fn_create_event('RIDE_OUT', 'Crew Secret Ride', now() + interval '3 days', 'Kalamazoo, MI',
    p_host_org_id => (SELECT org_id FROM org WHERE slug = 'kzoo-stunt'));
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('crew member does not see the crew''s invite-only event',
    (SELECT count(*) FROM vw_upcoming_events WHERE title = 'Crew Secret Ride'), 0::bigint);
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_invite_to_event((SELECT event_id FROM event WHERE title = 'Crew Secret Ride'),
                               p_org => (SELECT org_id FROM org WHERE slug = 'kzoo-stunt'));
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('inviting the whole crew lets members see it',
    (SELECT count(*) FROM vw_upcoming_events WHERE title = 'Crew Secret Ride'), 1::bigint);

-- Public events: guests who are going may bring people.
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('BIKE_NIGHT', 'Open Bike Night', now() + interval '4 days', 'Kalamazoo, MI', p_visibility => 'public');
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Open Bike Night'), 'going', p_ack_rules => true);
SELECT pg_temp.expect('a going guest can invite someone to a public event',
    (fn_invite_to_event((SELECT event_id FROM event WHERE title = 'Open Bike Night'),
                        p_rider => (SELECT rider_id FROM ids WHERE handle = 'cole.12oclock'))).status, 'sent'::invite_status);

-- Reserved names: nobody signs up as staff or as the platform.
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect_error('handle "Platform_Admin" is reserved',
    $q$UPDATE rider SET handle = 'Platform_Admin' WHERE rider_id = fn_me()$q$, 'reserved');
SELECT pg_temp.expect_error('look-alike "L0t.Daze" is reserved',
    $q$UPDATE rider SET handle = 'L0t.Daze' WHERE rider_id = fn_me()$q$, 'reserved');
SELECT pg_temp.expect_error('"adm1n_kzoo" is reserved',
    $q$UPDATE rider SET handle = 'adm1n_kzoo' WHERE rider_id = fn_me()$q$, 'reserved');
SELECT pg_temp.expect_error('crew slug "lotdaze-official" is reserved',
    $q$SELECT fn_create_org('LotDaze Official', 'lotdaze-official', 'crew', 'request')$q$, 'reserved');

-- Internal helpers live in `private` (not exposed by the API).
RESET ROLE;
SELECT pg_temp.expect('ordinary handles are fine',
    private.fn_is_reserved_name('cole.12oclock') OR private.fn_is_reserved_name('dre_stoppies') OR private.fn_is_reserved_name('bree636'), false);
SELECT pg_temp.expect('no internal helpers left in public',
    (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
      WHERE n.nspname = 'public' AND p.proname IN ('fn_me','fn_require_me','fn_are_friends','fn_is_blocked','fn_org_role',
        'fn_is_org_admin','fn_can_see_event','fn_can_see_location','fn_can_manage_event','fn_is_staff','fn_setting',
        'fn_run_chat_lifecycle','fn_miles','fn_audit_row')), 0::bigint);
SELECT pg_temp.expect('riders still cannot run the purge job',
    has_function_privilege('authenticated', 'private.fn_run_chat_lifecycle()', 'EXECUTE'), false);
SET ROLE authenticated;

-- =============================================================================
-- 19. EDITING + VIEW AS (014)
-- =============================================================================
SELECT pg_temp.as_rider(:A);
-- View as: made-up audiences, answered by the same rule RLS uses.
SELECT pg_temp.expect('view as stranger: invite-only event is hidden',
    fn_event_view_as((SELECT event_id FROM event WHERE title = 'Quiet Lot Day'), 'stranger') ->> 'reason',
    'Invite only — they aren''t invited');
SELECT pg_temp.expect('view as a friend: still hidden (invite only)',
    (fn_event_view_as((SELECT event_id FROM event WHERE title = 'Quiet Lot Day'), 'friend') ->> 'sees_event')::boolean, false);
SELECT pg_temp.expect('view as invited: sees the event, not the spot',
    fn_event_view_as((SELECT event_id FROM event WHERE title = 'Quiet Lot Day'), 'invited') - 'at' - 'audience',
    '{"rsvp": null, "reason": "Spot hidden until they RSVP going or maybe", "sees_spot": false, "sees_event": true}'::jsonb);
SELECT pg_temp.expect('view as going: sees the spot',
    (fn_event_view_as((SELECT event_id FROM event WHERE title = 'Quiet Lot Day'), 'going') ->> 'sees_spot')::boolean, true);

SELECT FROM fn_update_event((SELECT event_id FROM event WHERE title = 'Quiet Lot Day'),
    jsonb_build_object('location_reveal_at', now() + interval '1 day'));
SELECT pg_temp.expect('view as going, now: spot waits for the reveal',
    (fn_event_view_as((SELECT event_id FROM event WHERE title = 'Quiet Lot Day'), 'going') ->> 'sees_spot')::boolean, false);
SELECT pg_temp.expect('view as going, after the reveal time: spot shows',
    (fn_event_view_as((SELECT event_id FROM event WHERE title = 'Quiet Lot Day'), 'going', now() + interval '25 hours') ->> 'sees_spot')::boolean, true);
SELECT pg_temp.expect('a host''s list has their events (drafts and all)',
    (SELECT count(*) FROM vw_my_hosted_events WHERE title IN ('Quiet Lot Day', 'Open Bike Night')), 2::bigint);

-- Editing: only through fn_update_event, with the side effects.
SELECT pg_temp.expect_error('hosts can''t edit event rows directly any more',
    $q$UPDATE event SET title = 'Sneaky' WHERE title = 'Open Bike Night'$q$, 'permission denied');
SELECT FROM fn_update_event((SELECT event_id FROM event WHERE title = 'Open Bike Night'),
    jsonb_build_object('starts_at', now() + interval '5 days', 'place_name', 'Back of the Meijer', 'address', '1 Main St'));
SELECT pg_temp.expect('time change posts an update for attendees',
    (SELECT count(*) FROM event_update u JOIN event e USING (event_id)
      WHERE e.title = 'Open Bike Night' AND u.update_kind = 'time_change'), 1::bigint);
SELECT pg_temp.expect('spot change posts an update, without the spot in it',
    (SELECT body NOT LIKE '%Meijer%' FROM event_update u JOIN event e USING (event_id)
      WHERE e.title = 'Open Bike Night' AND u.update_kind = 'location_change'), true);

SELECT FROM fn_update_event((SELECT event_id FROM event WHERE title = 'Open Bike Night'),
    '{"visibility": "invite_only"}'::jsonb);
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('tightening to invite-only keeps riders who were already going',
    (SELECT place_name FROM vw_upcoming_events WHERE title = 'Open Bike Night'), 'Back of the Meijer');
SELECT pg_temp.expect_error('guests can''t edit the event',
    format('SELECT fn_update_event(%L, %L)', (SELECT event_id FROM event WHERE title = 'Open Bike Night'), '{"title":"Mine now"}'),
    'not found');
SELECT pg_temp.expect_error('guests can''t use view-as',
    format('SELECT fn_event_view_as(%L, %L)', (SELECT event_id FROM event WHERE title = 'Open Bike Night'), 'stranger'),
    'not found');
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect('a stranger no longer sees it after it went invite-only',
    (SELECT count(*) FROM vw_upcoming_events WHERE title = 'Open Bike Night'), 0::bigint);
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('crew-only still needs a crew host when editing',
    format('SELECT fn_update_event(%L, %L)', (SELECT event_id FROM event WHERE title = 'Open Bike Night'), '{"visibility":"org"}'),
    'hosted as a crew');

-- =============================================================================
-- 20. PEOPLE (015): who can see whom, circles, search, QR friends, guest lists, rosters
-- =============================================================================
\set G '''99999999-0000-0000-0000-000000000007'''
\set J '''77777777-0000-0000-0000-000000000008'''
SELECT pg_temp.as_rider(:G); SELECT FROM fn_create_profile('gus_new', true, true);
SELECT pg_temp.as_rider(:J); SELECT FROM fn_create_profile('jay_new', true, true);
RESET ROLE; INSERT INTO ids SELECT handle::text, rider_id FROM rider WHERE handle IN ('gus_new', 'jay_new'); SET ROLE authenticated;

SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('the rider list can''t be downloaded: a new rider sees only themself + hosts of public events',
    (SELECT count(*) FROM rider r WHERE r.rider_id <> fn_me()
       AND NOT EXISTS (SELECT 1 FROM vw_event_card c WHERE c.host_rider_id = r.rider_id)), 0::bigint);
SELECT pg_temp.expect('…which is far from everyone',
    (SELECT count(*) FROM rider) < (SELECT count(*) FROM ids), true);
SELECT pg_temp.expect_error('personal columns aren''t readable from the table',
    'SELECT home_area FROM rider', 'permission denied');
SELECT pg_temp.expect('my own details come from vw_me',
    (SELECT handle::text FROM vw_me), 'jay_new');
SELECT pg_temp.expect('new riders are findable in search by default (035)',
    (SELECT findable FROM vw_me), true);
SELECT pg_temp.expect('exact handle always finds a rider',
    (SELECT relation FROM fn_find_rider('@Ace_Wheelies')), 'none');
SELECT pg_temp.as_rider(:A);
UPDATE rider_privacy SET findable = false WHERE rider_id = fn_me();
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('search skips riders who turned it off',
    (SELECT count(*) FROM fn_search_riders('ace')), 0::bigint);
SELECT pg_temp.expect('…but their exact handle still finds them',
    (SELECT handle::text FROM fn_find_rider('ace_wheelies')), 'ace_wheelies');
SELECT pg_temp.expect('a stranger sees a host''s handle but none of their details',
    (SELECT bio IS NULL AND home_area IS NULL AND garage IS NULL AND instagram IS NULL
       FROM vw_rider_profile WHERE handle = 'ace_wheelies'), true);
SELECT pg_temp.expect('a stranger who hosts nothing is invisible',
    (SELECT count(*) FROM vw_rider_profile WHERE handle = 'cole.12oclock'), 0::bigint);
SELECT pg_temp.expect('a stranger''s garage is invisible',
    (SELECT count(*) FROM bike WHERE rider_id = (SELECT rider_id FROM ids WHERE handle = 'ace_wheelies')), 0::bigint);
SELECT pg_temp.expect('a stranger can''t see a crew''s roster (members only by default)',
    (SELECT count(*) FROM org_member m JOIN org o USING (org_id) WHERE o.slug = 'kzoo-stunt'), 0::bigint);

SELECT pg_temp.as_rider(:A);
UPDATE rider_privacy SET findable = true WHERE rider_id = fn_me();
UPDATE org SET roster_public = true WHERE slug = 'kzoo-stunt';
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('turned back on, they show up in search again',
    (SELECT handle FROM fn_search_riders('ace')), 'ace_wheelies');
SELECT pg_temp.expect('a crew that opens its roster shows members',
    (SELECT count(*) > 0 FROM org_member m JOIN org o USING (org_id) WHERE o.slug = 'kzoo-stunt'), true);

-- QR: show your code, they scan it, you're friends.
SELECT pg_temp.as_rider(:A);
CREATE TEMP TABLE qr AS SELECT code FROM fn_my_rider_code();
SELECT pg_temp.expect('asking again within the window gives the same code',
    (SELECT code FROM fn_my_rider_code()) = (SELECT code FROM qr), true);
SELECT pg_temp.expect_error('scanning your own code does nothing',
    format('SELECT fn_redeem_rider_code(%L)', (SELECT code FROM qr)), 'own code');
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('scanning shows who it is first',
    (SELECT handle FROM fn_peek_rider_code((SELECT code FROM qr))), 'ace_wheelies');
SELECT pg_temp.expect('scanning makes you friends right away',
    (fn_redeem_rider_code((SELECT code FROM qr))).status, 'accepted'::connection_status);
SELECT pg_temp.expect('the new friend shows up in my people',
    (SELECT relation FROM vw_my_connections WHERE handle = 'ace_wheelies'), 'accepted');
SELECT pg_temp.expect('friends see the profile, garage and home city',
    (SELECT home_area IS NOT NULL AND jsonb_array_length(garage) > 0 FROM vw_rider_profile WHERE handle = 'ace_wheelies'), true);
RESET ROLE; UPDATE rider_code SET expires_at = now() - interval '1 second'; SET ROLE authenticated;
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect_error('an expired code (an old screenshot) doesn''t work',
    format('SELECT fn_redeem_rider_code(%L)', (SELECT code FROM qr)), 'expired');

-- Circles: friends-only home city hides it from riders you've only ridden with.
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('LOT_DAY', 'Guest List Night', now() + interval '3 days', 'Kalamazoo, MI', p_visibility => 'public');
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Guest List Night'), 'going', p_ack_rules => true);
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('guest list: a non-friend doesn''t see Bree (her default is friends only)',
    (SELECT string_agg(handle, ',' ORDER BY handle) FROM vw_event_attendees a JOIN event e USING (event_id) WHERE e.title = 'Guest List Night'),
    'ace_wheelies');
SELECT pg_temp.expect('…but the headcount still includes her',
    (SELECT going_count FROM vw_event_card WHERE title = 'Guest List Night'), 2::bigint);
SELECT pg_temp.as_rider(:B);
UPDATE rider_privacy SET guest_list = 'everyone' WHERE rider_id = fn_me();
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('guest list: everyone can see Bree once she allows it',
    (SELECT count(*) FROM vw_event_attendees a JOIN event e USING (event_id) WHERE e.title = 'Guest List Night'), 2::bigint);

-- Rode with: Jay went to Ace's lot day → suggestion, and the rode-with circle opens up.
RESET ROLE;
INSERT INTO event_rsvp (event_id, rider_id, response)
SELECT event_id, (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'going' FROM event WHERE title = 'Past Lot Day';
SET ROLE authenticated;
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('"you rode with" suggests riders from a finished event',
    (SELECT event_title FROM fn_rode_with_suggestions() WHERE handle = 'ace_wheelies'), 'Past Lot Day');
SELECT pg_temp.expect('rode-with riders see each other''s profile (default circle)',
    (SELECT instagram IS NULL AND jsonb_array_length(garage) > 0 FROM vw_rider_profile WHERE handle = 'ace_wheelies'), true);
SELECT pg_temp.expect('rode-with riders can send a DM request (default circle)',
    (fn_start_dm((SELECT rider_id FROM ids WHERE handle = 'ace_wheelies'))).dm_status, 'requested');
SELECT pg_temp.as_rider(:A);
UPDATE rider_privacy SET home_circle = 'friends' WHERE rider_id = fn_me();
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('friends-only home city is hidden from a rode-with rider',
    (SELECT home_area FROM vw_rider_profile WHERE handle = 'ace_wheelies'), NULL::text);
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('…and still shown to a friend',
    (SELECT home_area IS NOT NULL FROM vw_rider_profile WHERE handle = 'ace_wheelies'), true);

-- =============================================================================
-- 21. PHOTOS + ROUTES (016)
-- =============================================================================
SELECT pg_temp.as_rider(:A);
CREATE TEMP TABLE pic AS SELECT fn_me()::text || '/' || gen_random_uuid()::text || '.webp' AS path;
INSERT INTO storage.objects (bucket_id, name) SELECT 'garage', path FROM pic;
SELECT pg_temp.expect_error('can''t upload into someone else''s folder',
    format('INSERT INTO storage.objects (bucket_id, name) VALUES (''garage'', %L)',
           (SELECT rider_id FROM ids WHERE handle = 'bree636')::text || '/' || gen_random_uuid()::text || '.webp'),
    'row-level security');
UPDATE bike SET photo_url = (SELECT path FROM pic) WHERE rider_id = fn_me() AND make = 'Kawasaki';
SELECT pg_temp.expect_error('a bike photo must be your own upload',
    format('UPDATE bike SET photo_url = %L WHERE rider_id = fn_me()',
           (SELECT rider_id FROM ids WHERE handle = 'bree636')::text || '/' || gen_random_uuid()::text || '.webp'),
    'your own uploads');
SELECT pg_temp.expect_error('a profile picture path must be your own upload',
    'UPDATE rider SET avatar_url = ''https://example.com/me.jpg'' WHERE rider_id = fn_me()', 'your own uploads');
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('a friend can open the garage photo',
    (SELECT count(*) FROM storage.objects o JOIN pic ON o.name = pic.path), 1::bigint);
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('a rider outside the profile circle can''t',
    (SELECT count(*) FROM storage.objects o JOIN pic ON o.name = pic.path), 0::bigint);

-- Routes follow the spot rule.
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('RIDE_OUT', 'Sunday Loop', now() + interval '4 days', 'Kalamazoo, MI',
    p_visibility => 'public', p_place_name => 'Gas station on Westnedge');
SELECT pg_temp.expect('a 3-point loop is stored with its distance',
    (SELECT distance_m BETWEEN 2000 AND 4000 FROM fn_set_event_route((SELECT event_id FROM event WHERE title = 'Sunday Loop'),
        '{"type":"LineString","coordinates":[[-85.60,42.29],[-85.59,42.30],[-85.60,42.29]]}'::jsonb, 'Quick loop', 'gpx')), true);
SELECT pg_temp.expect_error('a route has to be a line',
    format('SELECT fn_set_event_route(%L, %L)', (SELECT event_id FROM event WHERE title = 'Sunday Loop'),
           '{"type":"Point","coordinates":[-85.6,42.29]}'), 'must be a line');
SELECT pg_temp.expect_error('junk coordinates are refused',
    format('SELECT fn_set_event_route(%L, %L)', (SELECT event_id FROM event WHERE title = 'Sunday Loop'),
           '{"type":"LineString","coordinates":[[-85.6,42.29],[500,42.3]]}'), 'valid coordinates');
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('the route stays hidden with the spot until you RSVP',
    (SELECT count(*) FROM event_route r JOIN event e USING (event_id) WHERE e.title = 'Sunday Loop'), 0::bigint);
SELECT pg_temp.expect_error('only the host can set the route',
    format('SELECT fn_set_event_route(%L, %L)', (SELECT event_id FROM event WHERE title = 'Sunday Loop'),
           '{"type":"LineString","coordinates":[[-85.6,42.29],[-85.5,42.3]]}'), 'not found');
SELECT FROM fn_submit_rsvp((SELECT event_id FROM event WHERE title = 'Sunday Loop'), 'going', p_ack_rules => true);
SELECT pg_temp.expect('…and shows once you''re going',
    (SELECT name FROM event_route r JOIN event e USING (event_id) WHERE e.title = 'Sunday Loop'), 'Quick loop');

-- =============================================================================
-- 22. RIDER PROFILE (017): handle, garage, and crews the rider chose to show
-- =============================================================================
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('crews stay off the profile until the rider opts in',
    (SELECT crews FROM vw_rider_profile WHERE handle = 'ace_wheelies'), NULL::jsonb);
SELECT pg_temp.as_rider(:A);
SELECT fn_show_crew_on_profile((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'), true);
SELECT pg_temp.expect('my crews list remembers the choice',
    (SELECT show_on_profile FROM vw_my_orgs WHERE slug = 'kzoo-stunt'), true);
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('a friend sees the crew on the profile',
    (SELECT crews -> 0 ->> 'name' FROM vw_rider_profile WHERE handle = 'ace_wheelies'), 'Kzoo Stunt Crew');
SELECT pg_temp.expect('…plus the garage',
    (SELECT jsonb_array_length(garage) > 0 FROM vw_rider_profile WHERE handle = 'ace_wheelies'), true);
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('outside the profile circle: no crews, no garage',
    (SELECT crews IS NULL AND garage IS NULL FROM vw_rider_profile WHERE handle = 'ace_wheelies'), true);
SELECT pg_temp.as_rider(:A);
UPDATE org SET is_listed = false WHERE slug = 'kzoo-stunt';
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('an unlisted crew is never revealed through a member''s profile',
    (SELECT crews FROM vw_rider_profile WHERE handle = 'ace_wheelies'), NULL::jsonb);
SELECT pg_temp.as_rider(:A);
UPDATE org SET is_listed = true WHERE slug = 'kzoo-stunt';
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect_error('you can only show crews you''re actually in',
    format('SELECT fn_show_crew_on_profile(%L, true)', (SELECT org_id FROM org WHERE slug = 'kzoo-stunt')), 'not an active member');

-- =============================================================================
-- 23. CREW PAGES + MANAGEMENT (018)
-- =============================================================================
SELECT pg_temp.as_rider(:A);
UPDATE org SET org_type = 'club', bio = 'Sunday regulars' WHERE slug = 'kzoo-stunt';
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('anyone can see a listed crew''s card, including its new type',
    (SELECT org_type || '/' || bio FROM vw_org_card WHERE slug = 'kzoo-stunt'), 'club/Sunday regulars');
SELECT pg_temp.expect('…with a member count but no place for me in it',
    (SELECT member_count > 0 AND my_role IS NULL AND my_status IS NULL FROM vw_org_card WHERE slug = 'kzoo-stunt'), true);
SELECT FROM fn_join_org((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'));
SELECT pg_temp.expect('asking to join shows as requested',
    (SELECT my_status FROM vw_org_card WHERE slug = 'kzoo-stunt'), 'requested'::member_status);
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('admins see join requests on the roster',
    (SELECT r.status FROM vw_org_roster r JOIN org o USING (org_id) WHERE o.slug = 'kzoo-stunt' AND r.handle = 'jay_new'),
    'requested'::member_status);
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('outsiders (open roster) see members but not pending requests',
    (SELECT count(*) FROM vw_org_roster r JOIN org o USING (org_id) WHERE o.slug = 'kzoo-stunt' AND r.status <> 'active'), 0::bigint);
SELECT pg_temp.as_rider(:B);
UPDATE org SET bio = 'hijacked' WHERE slug = 'kzoo-stunt';
SELECT pg_temp.expect('a plain member can''t edit the crew',
    (SELECT bio FROM vw_org_card WHERE slug = 'kzoo-stunt'), 'Sunday regulars');
SELECT pg_temp.expect_error('only the owner can close the crew',
    format('SELECT fn_close_org(%L)', (SELECT org_id FROM org WHERE slug = 'kzoo-stunt')), 'only the owner');
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_review_join_request((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'),
                                   (SELECT rider_id FROM ids WHERE handle = 'jay_new'), true);
SELECT FROM fn_create_org('Temp Crew', 'temp-crew', 'crew', 'request');
SELECT fn_close_org((SELECT org_id FROM org WHERE slug = 'temp-crew'));
SELECT pg_temp.expect('a closed crew disappears',
    (SELECT count(*) FROM vw_org_card WHERE slug = 'temp-crew'), 0::bigint);
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('approved: now a member',
    (SELECT my_role FROM vw_org_card WHERE slug = 'kzoo-stunt'), 'member'::org_role);

-- =============================================================================
-- 24. PROPER BOLTSTACK LINKING FROM THE APP (019)
-- =============================================================================
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('no stack linked yet',
    fn_pbs_me() -> 'holder', 'null'::jsonb);
SELECT FROM fn_pbs_create_my_holder('Jay');
SELECT pg_temp.expect('starting a stack links a new holder to this account',
    (fn_pbs_me() -> 'holder' ->> 'code') LIKE 'PB-%' AND (fn_pbs_me() -> 'holder' ->> 'link_method') = 'self_created', true);
SELECT fn_pbs_rename_my_holder('Jay Wheelies');
SELECT pg_temp.expect('renaming the holder',
    fn_pbs_me() -> 'holder' ->> 'name', 'Jay Wheelies');
CREATE TEMP TABLE jay_code AS SELECT fn_pbs_me() -> 'holder' ->> 'code' AS code;
SELECT pg_temp.as_rider(:G);
SELECT FROM fn_pbs_request_migration((SELECT code FROM jay_code), 'old_account_confirm');
SELECT pg_temp.expect('the asking account sees its pending move',
    fn_pbs_me() -> 'my_request' ->> 'status', 'pending');
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('the current account is asked to confirm it',
    jsonb_array_length(fn_pbs_me() -> 'to_answer'), 1);
SELECT pg_temp.as_rider(:G);
SELECT fn_pbs_cancel_migration((fn_pbs_me() -> 'my_request' ->> 'migration_id')::uuid);
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('a canceled move no longer needs an answer',
    jsonb_array_length(fn_pbs_me() -> 'to_answer'), 0);

-- =============================================================================
-- 25. LOT PERMISSION (022): saved spots, records, sharing, crew hosts, verbal OK, reminders, time zones
-- =============================================================================
-- Ace owns 'Old Kmart lot' (written permission, section 11) and the Kzoo crew (Bree and Jay are members).
RESET ROLE; CREATE TEMP TABLE kmart AS SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'; GRANT SELECT ON kmart TO authenticated; SET ROLE authenticated;
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect_error('spots are written through functions only',
    $q$INSERT INTO spot (owner_rider_id, name) VALUES (fn_me(), 'sneaky')$q$, 'permission denied');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('permission records are written through functions only',
    $q$UPDATE spot_permission SET expires_on = current_date + 999$q$, 'permission denied');
SELECT pg_temp.expect('the owner sees their spot, its status and the record behind it',
    (SELECT i_manage::text || '/' || permission_status || '/' || permission_type FROM vw_my_spots WHERE name = 'Old Kmart lot'),
    'true/confirmed/owner_written');

-- Crew spots: the crew owner manages them and picks who may host there.
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect_error('only the crew owner adds crew spots',
    $q$SELECT fn_save_spot('Crew Yard', p_owner_org => (SELECT org_id FROM org WHERE slug = 'kzoo-stunt'))$q$, 'only the crew owner');
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_save_spot('Crew Yard', 'lot', '1 Shop Rd', 42.29, -85.58, 'gate code 1234',
    p_owner_org => (SELECT org_id FROM org WHERE slug = 'kzoo-stunt'));
CREATE TEMP TABLE crew_yard AS SELECT spot_id FROM spot WHERE name = 'Crew Yard';
SELECT FROM fn_record_spot_permission((SELECT spot_id FROM crew_yard), 'owner_verbal',
    p_expires_on => current_date + 30, p_granted_by_name => 'Shop owner', p_granted_by_contact => '269-555-0199');
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect_error('a crew member can''t use a crew spot until the owner picks them',
    $q$SELECT fn_create_event('LOT_DAY', 'Jay Yard Day', now() + interval '4 days', 'Kalamazoo, MI',
        p_visibility => 'public', p_spot_id => (SELECT spot_id FROM crew_yard))$q$, 'Spot not found');
SELECT pg_temp.expect('…and doesn''t see it yet', (SELECT count(*) FROM vw_my_spots), 0::bigint);
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect_error('a plain member can''t pick hosts',
    format('SELECT fn_set_spot_host(%L, %L)', (SELECT spot_id FROM crew_yard), (SELECT rider_id FROM ids WHERE handle = 'jay_new')),
    'only the crew owner');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('hosts must be active crew members',
    format('SELECT fn_set_spot_host(%L, %L)', (SELECT spot_id FROM crew_yard), (SELECT rider_id FROM ids WHERE handle = 'cole.12oclock')),
    'active crew members');
SELECT fn_set_spot_host((SELECT spot_id FROM crew_yard), (SELECT rider_id FROM ids WHERE handle = 'jay_new'));
SELECT pg_temp.as_rider(:J);
SELECT FROM fn_create_event('LOT_DAY', 'Jay Yard Day', now() + interval '4 days', 'Kalamazoo, MI',
    p_visibility => 'public', p_spot_id => (SELECT spot_id FROM crew_yard));
SELECT pg_temp.expect('a picked host can use the crew spot; it shows as theirs to host, not to manage',
    (SELECT i_manage::text || '/' || i_can_host::text || '/' || owner_org_slug FROM vw_my_spots WHERE name = 'Crew Yard'),
    'false/true/kzoo-stunt');
SELECT pg_temp.expect('the host sees the permission summary but never the owner''s contact details',
    (SELECT count(*) FROM spot_permission), 0::bigint);
SELECT pg_temp.expect('spot notes aren''t copied into the event''s meet notes',
    (SELECT meet_notes FROM event_location JOIN event USING (event_id) WHERE title = 'Jay Yard Day'), NULL::text);
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('verbal permission shows as the weaker Verbal OK',
    (SELECT permission_status FROM vw_event_decorum
      WHERE event_id = (SELECT event_id FROM event WHERE title = 'Jay Yard Day')), 'confirmed_verbal');
RESET ROLE;
SELECT pg_temp.expect('stats count verbal permission as confirmed',
    private.fn_permission_status_internal((SELECT event_id FROM event WHERE title = 'Jay Yard Day')), 'confirmed');
SET ROLE authenticated;

-- Sharing a spot with a rider or a crew.
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('can''t share with someone who blocked you',
    format('SELECT fn_share_spot(%L, %L)', (SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'),
           (SELECT rider_id FROM ids WHERE handle = 'dre_stoppies')), 'Rider not found');
SELECT FROM fn_share_spot((SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'),
    p_rider => (SELECT rider_id FROM ids WHERE handle = 'bree636'), p_note => 'Sundays only');
SELECT pg_temp.as_rider(:G);
SELECT FROM fn_create_org('Gus Crew', 'gus-crew', 'crew', 'request');
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_share_spot((SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'),
    p_org => (SELECT org_id FROM org WHERE slug = 'gus-crew'));
SELECT pg_temp.expect('the manager sees who it''s shared with',
    (SELECT string_agg(COALESCE ( rider_handle, org_slug ), ',' ORDER BY COALESCE ( rider_handle, org_slug )) FROM vw_spot_access
      WHERE spot_id = (SELECT spot_id FROM spot WHERE name = 'Old Kmart lot')), 'bree636,gus-crew');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('sharing sends a notification',
    (SELECT count(*) FROM notification WHERE kind = 'spot_shared'), 1::bigint);
SELECT pg_temp.expect('a shared spot shows up with its status, owner and the note',
    (SELECT permission_status || '/' || owner_handle || '/' || i_can_host::text FROM vw_my_spots WHERE name = 'Old Kmart lot'),
    'confirmed/ace_wheelies/true');
SELECT pg_temp.expect('…but not the permission record itself',
    (SELECT count(*) FROM spot_permission), 0::bigint);
SELECT FROM fn_create_event('LOT_DAY', 'Bree Lot Day', now() + interval '5 days', 'Portage, MI',
    p_visibility => 'public', p_spot_id => (SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'));
SELECT pg_temp.expect('a rider it''s shared with can host there, with the permission',
    (SELECT permission_status FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM event WHERE title = 'Bree Lot Day')),
    'confirmed');
SELECT pg_temp.expect_error('a shared rider can''t edit the record',
    format('SELECT fn_update_spot_permission(%L, %L)',
           (SELECT spot_permission_id FROM spot_permission sp JOIN spot USING (spot_id) WHERE spot.name = 'Old Kmart lot' LIMIT 1),
           '{"expires_on": "2099-01-01"}'),
    'not found');
SELECT pg_temp.expect_error('…or re-share it',
    format('SELECT fn_share_spot(%L, %L)', (SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'),
           (SELECT rider_id FROM ids WHERE handle = 'jay_new')), 'Spot not found');
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect_error('a crew it''s shared with uses it as the crew, not for personal events',
    $q$SELECT fn_create_event('LOT_DAY', 'Gus Solo', now() + interval '5 days', 'Kalamazoo, MI',
        p_visibility => 'public', p_spot_id => (SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'))$q$, 'Spot not found');
SELECT FROM fn_create_event('LOT_DAY', 'Gus Crew Day', now() + interval '6 days', 'Kalamazoo, MI',
    p_visibility => 'public', p_host_org_id => (SELECT org_id FROM org WHERE slug = 'gus-crew'),
    p_spot_id => (SELECT spot_id FROM spot WHERE name = 'Old Kmart lot'));
SELECT pg_temp.expect('the crew''s admin hosts there as the crew',
    (SELECT count(*) FROM event_location JOIN event USING (event_id) WHERE title = 'Gus Crew Day' AND spot_id IS NOT NULL), 1::bigint);
SELECT pg_temp.as_rider(:F);
SELECT pg_temp.expect('anyone else sees no spots', (SELECT count(*) FROM vw_my_spots), 0::bigint);
SELECT pg_temp.expect_error('…and can''t use one',
    $q$SELECT fn_create_event('LOT_DAY', 'Not Mine', now() + interval '5 days', 'Kalamazoo, MI',
        p_spot_id => (SELECT spot_id FROM kmart))$q$, 'Spot not found');
SELECT FROM fn_create_event('LOT_DAY', 'Phone Lot Day', now() + interval '5 days', 'Kalamazoo, MI',
    p_visibility => 'public', p_place_name => 'Some lot');
SELECT pg_temp.expect_error('linking an event to someone else''s spot by editing is refused',
    format('SELECT fn_update_event(%L, %L)', (SELECT event_id FROM event WHERE title = 'Phone Lot Day'),
           jsonb_build_object('spot_id', (SELECT spot_id FROM kmart))), 'Spot not found');
SELECT pg_temp.expect_error('…and so is writing the row directly',
    format('UPDATE event_location SET spot_id = %L WHERE event_id = %L', (SELECT spot_id FROM kmart),
           (SELECT event_id FROM event WHERE title = 'Phone Lot Day')), 'Spot not found');

-- Editing the place on an event unlinks the old spot (it used to keep it, and its permission).
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_update_event((SELECT event_id FROM event WHERE title = 'Bree Lot Day'),
    '{"place_name": "Old Kmart lot", "address": "123 Westnedge Ave", "meet_notes": "by the light pole"}');
SELECT pg_temp.expect('resending the same place keeps the spot',
    (SELECT permission_status FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM event WHERE title = 'Bree Lot Day')),
    'confirmed');
SELECT FROM fn_update_event((SELECT event_id FROM event WHERE title = 'Bree Lot Day'),
    '{"place_name": "Meijer lot", "address": "999 Elsewhere"}');
SELECT pg_temp.expect('a different place unlinks the spot, so its permission no longer shows',
    (SELECT COALESCE ( CAST ( spot_id AS TEXT ), 'none' ) || '/' || place_name FROM event_location
      WHERE event_id = (SELECT event_id FROM event WHERE title = 'Bree Lot Day')), 'none/Meijer lot');
SELECT pg_temp.expect('…and the badge falls back to the warning',
    (SELECT permission_status FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM event WHERE title = 'Bree Lot Day')),
    'unconfirmed');
SELECT FROM fn_update_event((SELECT event_id FROM event WHERE title = 'Bree Lot Day'),
    jsonb_build_object('spot_id', (SELECT spot_id FROM kmart)));
SELECT pg_temp.expect('picking the saved spot again brings its place and permission back',
    (SELECT event_location.place_name || '/' || event_location.address || '/' || vw_event_decorum.permission_status
     FROM event_location JOIN vw_event_decorum USING (event_id)
     WHERE event_location.event_id = (SELECT event_id FROM event WHERE title = 'Bree Lot Day')),
    'Old Kmart lot/123 Westnedge Ave/confirmed');

-- Edit, revoke, delete.
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_update_spot_permission(
    (SELECT spot_permission_id FROM spot_permission WHERE spot_id = (SELECT spot_id FROM kmart)),
    '{"expires_on": null, "scope_notes": "Sundays 10-4, gone by dark. Renewed."}');
SELECT FROM fn_update_spot_permission(
    (SELECT spot_permission_id FROM spot_permission WHERE spot_id = (SELECT spot_id FROM kmart)),
    jsonb_build_object('expires_on', current_date - 1));
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('the owner can edit a record; a lapsed one shows as expired',
    (SELECT permission_status FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM event WHERE title = 'Rules Lot Day')),
    'expired');
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_update_spot_permission(
    (SELECT spot_permission_id FROM spot_permission WHERE spot_id = (SELECT spot_id FROM kmart)),
    jsonb_build_object('expires_on', current_date + 365));
SELECT pg_temp.expect('…renewed, confirmed again, and the edit is stamped',
    (SELECT (updated_by = fn_me())::text || '/' || scope_notes FROM spot_permission WHERE spot_id = (SELECT spot_id FROM kmart)),
    'true/Sundays 10-4, gone by dark. Renewed.');
SELECT fn_revoke_spot_permission(
    (SELECT spot_permission_id FROM spot_permission WHERE spot_id = (SELECT spot_id FROM crew_yard)), 'Shop owner changed his mind');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('a revoked permission shows as expired',
    (SELECT permission_status FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM event WHERE title = 'Jay Yard Day')),
    'expired');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('a revoked record can''t be edited back to life',
    format('SELECT fn_update_spot_permission(%L, %L)',
           (SELECT spot_permission_id FROM spot_permission WHERE spot_id = (SELECT spot_id FROM crew_yard)), '{"expires_on": null}'),
    'revoked');
SELECT pg_temp.expect_error('only platform admins delete records',
    format('SELECT fn_delete_spot_permission(%L, %L)',
           (SELECT spot_permission_id FROM spot_permission WHERE spot_id = (SELECT spot_id FROM crew_yard)), 'oops'),
    'platform admins only');
RESET ROLE;
INSERT INTO platform_staff (rider_id, role) SELECT rider_id, 'app_admin' FROM ids WHERE handle = 'eve.wrench';
CREATE TEMP TABLE revoked_rec AS SELECT spot_permission_id FROM spot_permission WHERE spot_id = (SELECT spot_id FROM crew_yard);
GRANT SELECT ON revoked_rec TO authenticated;
SET ROLE authenticated;
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect_error('a delete needs a reason',
    format('SELECT fn_delete_spot_permission(%L, %L)', (SELECT spot_permission_id FROM revoked_rec), ' '), 'reason');
SELECT fn_delete_spot_permission((SELECT spot_permission_id FROM revoked_rec), 'entered by mistake');
RESET ROLE;
SELECT pg_temp.expect('every change to a record is in the audit log, delete reason included',
    (SELECT string_agg(operation, ',' ORDER BY audit_id) FROM audit_log
      WHERE table_name = 'spot_permission' AND row_pk = (SELECT spot_permission_id FROM revoked_rec)),
    'INSERT,UPDATE,DELETE,DELETE');
SELECT pg_temp.expect('…with who and why',
    (SELECT new_row ->> 'reason' FROM audit_log
      WHERE table_name = 'spot_permission' AND row_pk = (SELECT spot_permission_id FROM revoked_rec) AND new_row IS NOT NULL
        AND operation = 'DELETE'),
    'entered by mistake');
SET ROLE authenticated;

-- Sharing opens the sharer's profile to the rider they shared with, not the other way round.
RESET ROLE;
SELECT pg_temp.expect('before: Jay can''t see Eve',
    private.fn_can_see_rider((SELECT rider_id FROM ids WHERE handle = 'eve.wrench'), (SELECT rider_id FROM ids WHERE handle = 'jay_new')),
    false);
SET ROLE authenticated;
SELECT pg_temp.as_rider(:E);
SELECT FROM fn_save_spot('Eve shop lot');
SELECT FROM fn_share_spot((SELECT spot_id FROM vw_my_spots WHERE name = 'Eve shop lot'),
    p_rider => (SELECT rider_id FROM ids WHERE handle = 'jay_new'));
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('after: Jay sees who shared the spot with him',
    (SELECT owner_handle FROM vw_my_spots WHERE name = 'Eve shop lot'), 'eve.wrench');
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect('the sharer sees the handle they shared with on the spot''s list',
    (SELECT rider_handle FROM vw_spot_access), 'jay_new');
SELECT fn_remove_spot_access((SELECT spot_access_id FROM vw_spot_access));

-- Archiving and access changes.
SELECT pg_temp.as_rider(:A);
SELECT fn_archive_spot((SELECT spot_id FROM crew_yard));
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect_error('an archived spot can''t be picked',
    $q$SELECT fn_create_event('LOT_DAY', 'Jay Again', now() + interval '8 days', 'Kalamazoo, MI',
        p_spot_id => (SELECT spot_id FROM crew_yard))$q$, 'Spot not found');
SELECT pg_temp.as_rider(:A);
SELECT fn_archive_spot((SELECT spot_id FROM crew_yard), false);
SELECT fn_set_spot_host((SELECT spot_id FROM crew_yard), (SELECT rider_id FROM ids WHERE handle = 'jay_new'), false);
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('the crew owner can take hosting back', (SELECT count(*) FROM vw_my_spots), 0::bigint);
SELECT pg_temp.as_rider(:G);
SELECT fn_remove_spot_access((SELECT spot_access_id FROM vw_spot_access WHERE org_slug = 'gus-crew'));
SELECT pg_temp.expect('a crew can give a shared spot back', (SELECT count(*) FROM vw_my_spots), 0::bigint);

-- Reminders 14 and 3 days out, to whoever manages the spot (crew spots: the crew owner).
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_record_spot_permission((SELECT spot_id FROM crew_yard), 'manager_written', p_expires_on => current_date + 14);
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_save_spot('Bree garage lot');
SELECT FROM fn_record_spot_permission((SELECT spot_id FROM vw_my_spots WHERE name = 'Bree garage lot'), 'rented',
    p_expires_on => current_date + 3);
RESET ROLE;
SELECT pg_temp.expect('reminders go out for permissions 14 and 3 days from expiring',
    private.fn_run_permission_reminders(), 2);
SELECT pg_temp.expect('…once each', private.fn_run_permission_reminders(), 0);
SET ROLE authenticated;
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('the crew owner gets the crew spot''s reminder',
    (SELECT payload ->> 'spot_name' || '/' || (payload ->> 'days') FROM notification WHERE kind = 'spot_permission_expiring'),
    'Crew Yard/14');
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect_error('riders can''t send reminders themselves',
    'SELECT private.fn_run_permission_reminders()', 'permission denied');

-- Time zones: an event's day is its own area's day.
RESET ROLE;
SELECT pg_temp.expect('every town has a time zone (Michigan''s Upper Peninsula line included)',
    (SELECT string_agg(name || '=' || time_zone, ',' ORDER BY name) FROM place
      WHERE (name, state) IN (('Kalamazoo', 'MI'), ('Menominee', 'MI'), ('Honolulu', 'HI'))),
    'Honolulu=Pacific/Honolulu,Kalamazoo=America/Detroit,Menominee=America/Menominee');
SELECT pg_temp.expect('no town is missing one', (SELECT count(*) FROM place WHERE time_zone IS NULL), 0::bigint);
SET ROLE authenticated;
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_save_spot('Waikiki lot');
SELECT FROM fn_record_spot_permission((SELECT spot_id FROM vw_my_spots WHERE name = 'Waikiki lot'), 'permit',
    p_expires_on => current_date + 4);
-- 05:00 UTC on day +5 is still the evening of day +4 in Honolulu, but day +5 in Michigan.
SELECT FROM fn_create_event('LOT_DAY', 'Island Lot Day',
    CAST ( current_date + 5 AS TIMESTAMP ) AT TIME ZONE 'UTC' + interval '5 hours', 'Honolulu, HI',
    p_visibility => 'public', p_spot_id => (SELECT spot_id FROM vw_my_spots WHERE name = 'Waikiki lot'));
SELECT FROM fn_update_event((SELECT event_id FROM event WHERE title = 'Island Lot Day'),
    jsonb_build_object('area_place_id', (SELECT place_id FROM place WHERE name = 'Honolulu' AND state = 'HI')));
SELECT pg_temp.expect('a permission ending on the event''s local day covers it',
    (SELECT permission_status FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM event WHERE title = 'Island Lot Day')),
    'confirmed');
SELECT FROM fn_update_event((SELECT event_id FROM event WHERE title = 'Island Lot Day'),
    jsonb_build_object('area_place_id', (SELECT place_id FROM place WHERE name = 'Kalamazoo' AND state = 'MI')));
SELECT pg_temp.expect('…the same moment in Michigan is the next day, after it ran out',
    (SELECT permission_status FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM event WHERE title = 'Island Lot Day')),
    'expired');

-- Platform admins can delete a spot outright.
SELECT pg_temp.expect_error('riders can''t delete a spot',
    format('SELECT fn_delete_spot(%L, %L)', (SELECT spot_id FROM vw_my_spots WHERE name = 'Bree garage lot'), 'gone'),
    'platform admins only');
CREATE TEMP TABLE garage AS SELECT spot_id FROM vw_my_spots WHERE name = 'Bree garage lot';
SELECT pg_temp.as_rider(:E);
SELECT fn_delete_spot((SELECT spot_id FROM garage), 'duplicate');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('a deleted spot is gone with its records',
    (SELECT count(*) FROM vw_my_spots WHERE name = 'Bree garage lot'), 0::bigint);

-- =============================================================================
-- 26. AFTER-EVENT REPORT (024): reminder, ride outs, text limits
-- =============================================================================
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('RIDE_OUT', 'Done Ride Out', now() - interval '50 minutes', 'Kalamazoo, MI',
    p_visibility => 'public', p_ends_at => now() - interval '10 minutes');
RESET ROLE;
-- Test setup: move it back so it ended two hours ago.
UPDATE event SET starts_at = now() - interval '3 hours', ends_at = now() - interval '2 hours' WHERE title = 'Done Ride Out';
SELECT pg_temp.expect('no nudge before the reminder delay (3 hours after the end)',
    (private.fn_run_event_report_reminders() >= 0
     AND NOT EXISTS (SELECT 1 FROM notification WHERE kind = 'event_report_due' AND payload ->> 'title' = 'Done Ride Out')), true);
UPDATE app_setting SET value = '1' WHERE key = 'event_report_reminder_hours';
SELECT FROM private.fn_run_event_report_reminders();
SELECT FROM private.fn_run_event_report_reminders();
SELECT pg_temp.expect('the host gets one nudge once the delay has passed',
    (SELECT count(*) FROM notification WHERE kind = 'event_report_due' AND payload ->> 'title' = 'Done Ride Out'
       AND rider_id = (SELECT rider_id FROM ids WHERE handle = 'ace_wheelies')), 1::bigint);
SELECT pg_temp.expect('no nudge for an event that already has its report',
    (SELECT count(*) FROM notification WHERE kind = 'event_report_due' AND payload ->> 'title' = 'Past Lot Day'), 0::bigint);
SET ROLE authenticated;
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('notes are capped at 2,000 characters',
    format('SELECT fn_file_event_report(%L, 12, p_notes => %L)', (SELECT event_id FROM event WHERE title = 'Done Ride Out'), repeat('x', 2001)),
    'event_report_notes_length');
SELECT FROM fn_file_event_report((SELECT event_id FROM event WHERE title = 'Done Ride Out'), 12, true,
    p_police_contact => 'escort', p_notes => '   ');
SELECT pg_temp.expect('a ride out has no "left the lot clean", and blank notes are stored as none',
    (SELECT COALESCE ( CAST ( lot_left_clean AS TEXT ), 'n/a' ) || '/' || COALESCE ( notes, 'none' ) || '/' || police_contact
     FROM event_report WHERE event_id = (SELECT event_id FROM event WHERE title = 'Done Ride Out')), 'n/a/none/escort');
SELECT pg_temp.expect('filing the report clears the nudge',
    (SELECT read_at IS NOT NULL FROM notification WHERE kind = 'event_report_due' AND payload ->> 'title' = 'Done Ride Out'), true);
SELECT FROM fn_file_event_report((SELECT event_id FROM event WHERE title = 'Done Ride Out'), 15,
    p_incident_count => 1::smallint, p_incident_summary => 'Lowside at the light, rider OK', p_police_contact => 'escort');
SELECT pg_temp.expect('the host can amend the report; still one report per event',
    (SELECT count(*) || '/' || max(attendance_estimate) || '/' || max(incident_count) FROM event_report
      WHERE event_id = (SELECT event_id FROM event WHERE title = 'Done Ride Out')), '1/15/1');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('riders who aren''t hosts can''t read the report',
    (SELECT count(*) FROM event_report WHERE event_id = (SELECT event_id FROM event WHERE title = 'Done Ride Out')), 0::bigint);

-- =============================================================================
-- 27. WASHER PAGES (025): list numbers, vibe colors, washer photos
-- =============================================================================
SELECT pg_temp.as_rider(:A);
SELECT fn_pbs_stamp((SELECT award_id FROM awards WHERE accomplishment_code = 'TWELVE_OCLOCK'), 'PBS-0002');
SELECT fn_pbs_upsert_vibe('FIRSTS', 'Firsts', p_color => '#E8742C');
SELECT fn_pbs_upsert_accomplishment('TWELVE_OCLOCK', 'FIRSTS', '12 o''clock wheelie', p_min_witnesses => 2::smallint,
    p_evidence_guidance => 'Video preferred', p_number => 107::smallint);
SELECT pg_temp.expect_error('list numbers are permanent',
    $q$SELECT fn_pbs_upsert_accomplishment('TWELVE_OCLOCK', 'FIRSTS', '12 o''clock wheelie', p_number => 108::smallint)$q$,
    'permanent');
SELECT fn_pbs_upsert_accomplishment('TWELVE_OCLOCK', 'FIRSTS', '12 o''clock wheelie', p_min_witnesses => 2::smallint,
    p_evidence_guidance => 'Video preferred');

RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('the stack page gets the list number and vibe color (re-saving keeps the number)',
    (SELECT accomplishment_number || '/' || vibe_color || '/' || COALESCE ( photo_path, 'no photo' )
     FROM fn_pbs_holder_stack((SELECT public_code FROM codes WHERE who = 'bree'))), '107/#e8742c/no photo');
SELECT pg_temp.expect('anyone can open a washer page',
    (SELECT status || '/' || accomplishment_number || '/' || holder_name || '/' || witness_count FROM fn_pbs_washer('pbs-0002')),
    'valid/107/Bree/2');
SELECT pg_temp.expect('a voided washer''s page says so',
    (SELECT status FROM fn_pbs_washer('PBS-0001')), 'voided');
SELECT pg_temp.expect_error('signed out, no photo changes',
    $q$SELECT fn_pbs_set_washer_photo('PBS-0002', 'stamped', 'PBS-0002/stamped-abc123.webp')$q$, 'permission denied');
RESET ROLE; SET ROLE authenticated;

-- Bree's stack moved to her new phone's account (rider F) in section 13.
SELECT pg_temp.as_rider(:F);
SELECT fn_pbs_set_washer_photo('PBS-0002', 'stamped', 'PBS-0002/stamped-abc123.webp');
SELECT pg_temp.expect_error('the holder can''t set the engraved photo',
    $q$SELECT fn_pbs_set_washer_photo('PBS-0002', 'engraved', 'PBS-0002/engraved-abc123.jpg')$q$, 'Only stampers');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect_error('the old account can''t set the stamped photo',
    $q$SELECT fn_pbs_set_washer_photo('PBS-0002', 'stamped', 'PBS-0002/stamped-zzz999.webp')$q$, 'Only stampers');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('photo paths are checked',
    $q$SELECT fn_pbs_set_washer_photo('PBS-0002', 'engraved', 'PBS-0001/engraved-abc123.jpg')$q$, 'Photo path must be');
SELECT pg_temp.expect_error('a voided washer takes no new photos',
    $q$SELECT fn_pbs_set_washer_photo('PBS-0001', 'engraved', 'PBS-0001/engraved-abc123.jpg')$q$, 'voided');
SELECT fn_pbs_set_washer_photo('pbs-0002', 'engraved', 'PBS-0002/engraved-xyz789.jpg');
RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('the washer page shows both photos',
    (SELECT engraved_photo_path || ' + ' || stamped_photo_path FROM fn_pbs_washer('PBS-0002')),
    'PBS-0002/engraved-xyz789.jpg + PBS-0002/stamped-abc123.webp');
RESET ROLE; SET ROLE authenticated;
SELECT pg_temp.as_rider(:F);
SELECT fn_pbs_set_washer_photo('PBS-0002', 'stamped');
RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('removing the stamped photo falls back to the engraved one on the stack',
    (SELECT photo_path FROM fn_pbs_holder_stack((SELECT public_code FROM codes WHERE who = 'bree'))),
    'PBS-0002/engraved-xyz789.jpg');
RESET ROLE;
SELECT pg_temp.expect('every photo change stays on file', (SELECT count(*) FROM pbs.washer_photo), 3::bigint);
SELECT pg_temp.expect_error('photo history can''t be edited',
    'UPDATE pbs.washer_photo SET storage_path = NULL', 'append-only');
SET ROLE authenticated;

-- =============================================================================
-- 28. THE REAL LIST + WASHER UPLOAD RIGHTS (026)
-- =============================================================================
RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('the list is in: 100 numbered, 7 vibes with colors, a capstone per vibe',
    (SELECT count(*) FILTER (WHERE number BETWEEN 1 AND 100) || '/' || count(DISTINCT vibe_color) FILTER (WHERE number IS NOT NULL)
            || '/' || count(*) FILTER (WHERE is_capstone)
     FROM fn_pbs_catalog()), '100/7/7');
SELECT pg_temp.expect('names and descriptions are split from "Name: what to do"',
    (SELECT name || ' | ' || description || ' | ' || evidence_guidance FROM fn_pbs_catalog() WHERE number = 1),
    'The Sprout | Show up to your first lot day or group ride | Whoever brought you');
SELECT pg_temp.expect('vibes keep the list''s order and color',
    (SELECT string_agg(DISTINCT vibe || '=' || vibe_color, ',') FROM fn_pbs_catalog() WHERE number IN (23, 100)),
    'Friendly Degenerate=#7b3fbf,Stunts=#d62a2a');
SELECT pg_temp.expect('the washer page reports the capstone flag',
    (SELECT count(*) FROM fn_pbs_washer('PBS-0002') WHERE is_capstone IS NOT NULL), 1::bigint);
SELECT pg_temp.expect_error('signed out can''t ask for upload rights',
    $q$SELECT * FROM fn_pbs_washer_photo_rights('PBS-0002')$q$, 'permission denied');
RESET ROLE; SET ROLE authenticated;
SELECT pg_temp.as_rider(:F);
SELECT pg_temp.expect('the holder may add the stamped (back) photo, not the engraved one',
    (SELECT can_engraved || '/' || can_stamped FROM fn_pbs_washer_photo_rights('pbs-0002')), 'false/true');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('a stamper may add both',
    (SELECT can_engraved || '/' || can_stamped FROM fn_pbs_washer_photo_rights('PBS-0002')), 'true/true');
SELECT pg_temp.expect('nobody adds photos to a voided washer',
    (SELECT can_engraved || '/' || can_stamped FROM fn_pbs_washer_photo_rights('PBS-0001')), 'false/false');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('anyone else may add neither',
    (SELECT can_engraved || '/' || can_stamped FROM fn_pbs_washer_photo_rights('PBS-0002')), 'false/false');
SELECT pg_temp.as_rider(:A);
SELECT fn_pbs_upsert_accomplishment('N023', 'STUNTS', 'Highchair', p_evidence_guidance => 'Witnessed');
SELECT pg_temp.expect('editing an imported one keeps its number and capstone flag',
    (SELECT number || '/' || is_capstone FROM fn_pbs_catalog() WHERE code = 'N023'), '23/false');
SELECT fn_pbs_upsert_accomplishment('N023', 'STUNTS', 'Highchair', p_evidence_guidance => 'Witnessed', p_status => 'retired');
RESET ROLE;
SELECT pg_temp.expect_error('numbers stay put even when edited straight in the SQL Editor',
    $q$UPDATE pbs.accomplishment SET number = 999 WHERE code = 'N023'$q$, 'permanent');
SELECT pg_temp.expect_error('an accomplishment can''t be deleted, only retired',
    $q$DELETE FROM pbs.accomplishment WHERE code = 'N099'$q$, 'append');
UPDATE pbs.accomplishment SET name = 'Highchair (seat stand)' WHERE code = 'N023';
SELECT pg_temp.expect('a plain wording fix in the SQL Editor works and keeps the number',
    (SELECT number || ' ' || name FROM pbs.accomplishment WHERE code = 'N023'), '23 Highchair (seat stand)');
SET ROLE authenticated;
SELECT pg_temp.expect('retiring one takes it off the public list',
    (SELECT count(*) FROM fn_pbs_catalog() WHERE code = 'N023'), 0::bigint);

-- =============================================================================
-- 29. STAMPING DATE + INITIALS (027)
-- =============================================================================
RESET ROLE;
CREATE TEMP TABLE mi_today AS SELECT CAST ( now() AT TIME ZONE 'America/Detroit' AS date ) AS d;
GRANT SELECT ON mi_today TO anon, authenticated;
SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('a stamper''s initials carry over from their last stamp; the date defaults to today',
    (SELECT stamper_initials || '/' || (stamped_on = (SELECT d FROM mi_today)) FROM fn_pbs_washer('PBS-0002')), 'AW/true');
RESET ROLE; SET ROLE authenticated;
SELECT pg_temp.as_rider(:F);
SELECT FROM fn_pbs_log_award('N001', now() - interval '3 days', p_area => 'Portage, MI');
CREATE TEMP TABLE sprout AS SELECT award_id FROM fn_pbs_my_awards() WHERE accomplishment_code = 'N001';
SELECT pg_temp.as_rider(:B);
SELECT fn_pbs_witness((SELECT award_id FROM sprout), 'Brought her myself');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('the stamping date can''t be in the future',
    $q$SELECT fn_pbs_stamp((SELECT award_id FROM sprout), 'PBS-0003', p_stamped_on => (SELECT d + 1 FROM mi_today))$q$, 'future');
SELECT pg_temp.expect_error('…or before the accomplishment',
    $q$SELECT fn_pbs_stamp((SELECT award_id FROM sprout), 'PBS-0003', p_stamped_on => (SELECT d - 5 FROM mi_today))$q$, 'before the accomplishment');
SELECT pg_temp.expect_error('initials are 2-3 letters',
    $q$SELECT fn_pbs_stamp((SELECT award_id FROM sprout), 'PBS-0003', p_initials => 'A1')$q$, '2-3 letters');
SELECT fn_pbs_stamp((SELECT award_id FROM sprout), 'PBS-0003', p_stamped_on => (SELECT d - 1 FROM mi_today), p_initials => 'lr');
RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect('the washer keeps both dates (accomplishment and stamping) and the initials',
    (SELECT ((SELECT d FROM mi_today) - performed_on) || ' days before / ' || ((SELECT d FROM mi_today) - stamped_on) || ' day before / ' || stamper_initials
     FROM fn_pbs_washer('PBS-0003')), '3 days before / 1 day before / LR');
SELECT pg_temp.expect('the stack lists washers by stamping date',
    (SELECT string_agg(serial, ',') FROM fn_pbs_holder_stack((SELECT public_code FROM codes WHERE who = 'bree'))), 'PBS-0003,PBS-0002');
RESET ROLE; SET ROLE authenticated;

-- =============================================================================
-- 30. EARNING + STAFF SCREENS (028): share link, witness, stamp queue, challenges, moves, roles
-- =============================================================================
SELECT pg_temp.as_rider(:F);
SELECT FROM fn_pbs_log_award('N002', now() - interval '1 day', p_area => 'Portage, MI', p_note => 'first time at the lot');
CREATE TEMP TABLE n2 AS SELECT award_id FROM fn_pbs_my_awards() WHERE accomplishment_code = 'N002';
GRANT SELECT ON n2 TO anon;
SELECT pg_temp.expect('my list carries the number, vibe color and day',
    (SELECT accomplishment_number || '/' || (vibe_color IS NOT NULL) || '/' || (performed_on IS NOT NULL) || '/' || stage
     FROM fn_pbs_my_awards() WHERE accomplishment_code = 'N002'), '2/true/true/logged');
SELECT pg_temp.expect('the holder opens their own award: mine, can''t self-witness, sees the note',
    (SELECT is_mine || '/' || witness_block || '/' || note FROM fn_pbs_award((SELECT award_id FROM n2))),
    'true/own/first time at the lot');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('a rider with the link but no stack is told to start one; no note for them',
    (SELECT witness_block || '/' || COALESCE ( note, 'hidden' ) FROM fn_pbs_award((SELECT award_id FROM n2))), 'no_stack/hidden');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('a rider with a stack can witness it',
    (SELECT COALESCE ( witness_block, 'can witness' ) FROM fn_pbs_award((SELECT award_id FROM n2))), 'can witness');
SELECT fn_pbs_witness((SELECT award_id FROM n2), 'Saw her pull up');
SELECT pg_temp.expect('after witnessing: already, witnessed, and the witness sees their own statement',
    (SELECT witness_block || '/' || stage || '/' || (witnesses -> 0 ->> 'statement') FROM fn_pbs_award((SELECT award_id FROM n2))),
    'already/witnessed/Saw her pull up');
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect('other riders see who witnessed, not what they said',
    (SELECT (witnesses -> 0 ->> 'name') || '/' || COALESCE ( witnesses -> 0 ->> 'statement', 'hidden' ) FROM fn_pbs_award((SELECT award_id FROM n2))),
    'Dre/hidden');
SELECT pg_temp.expect('an unknown award id returns nothing',
    (SELECT count(*) FROM fn_pbs_award(gen_random_uuid())), 0::bigint);
RESET ROLE; SET ROLE anon; SELECT set_config('request.jwt.claim.sub', '', false);
SELECT pg_temp.expect_error('signed out can''t open an award',
    $q$SELECT * FROM fn_pbs_award((SELECT award_id FROM n2))$q$, 'permission denied');
RESET ROLE; SET ROLE authenticated;

-- Stampers: the queue and the stamp form's defaults.
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('riders who aren''t stampers can''t see the queue',
    'SELECT * FROM fn_pbs_stamp_queue()', 'Stampers only');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('the queue lists witnessed ones first, never propers or voided ones',
    (SELECT string_agg(stage, ',') FROM fn_pbs_stamp_queue()) LIKE 'witnessed%'
    AND NOT EXISTS (SELECT 1 FROM fn_pbs_stamp_queue() WHERE stage NOT IN ('logged', 'witnessed')), true);
SELECT pg_temp.expect('the queue has the new one',
    (SELECT stage FROM fn_pbs_stamp_queue() WHERE award_id = (SELECT award_id FROM n2)), 'witnessed');
SELECT pg_temp.expect('stamp defaults: next free serial, my last initials, today',
    (SELECT next_serial || '/' || initials || '/' || (today = (SELECT d FROM mi_today)) FROM fn_pbs_stamp_defaults()), 'PBS-0004/LR/true');
SELECT fn_pbs_stamp((SELECT award_id FROM n2), (SELECT next_serial FROM fn_pbs_stamp_defaults()));
SELECT pg_temp.expect('stamped with the defaults; it leaves the queue',
    (SELECT stage || '/' || serial FROM fn_pbs_award((SELECT award_id FROM n2)))
    || '/' || (SELECT count(*) FROM fn_pbs_stamp_queue() WHERE award_id = (SELECT award_id FROM n2)), 'proper/PBS-0004/0');

-- Challenges from the washer page; admins rule.
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect_error('a challenge says what''s wrong',
    $q$SELECT fn_pbs_challenge_washer('pbs-0004', 'nope')$q$, '10 characters');
SELECT FROM fn_pbs_challenge_washer('pbs-0004', 'I was there and she never rode in', 'https://example.com/proof');
SELECT pg_temp.expect_error('one open challenge per rider per award',
    $q$SELECT fn_pbs_challenge_washer('PBS-0004', 'Challenging again for no reason')$q$, 'already have an open');
SELECT pg_temp.expect_error('a voided one can''t be challenged again',
    $q$SELECT fn_pbs_challenge_washer('PBS-0001', 'Challenging a voided washer')$q$, 'already voided');
SELECT pg_temp.expect_error('a serial that doesn''t exist',
    $q$SELECT fn_pbs_challenge_washer('PBS-9999', 'Challenging a missing washer')$q$, 'No washer');
SELECT pg_temp.as_rider(:F);
SELECT pg_temp.expect('the holder was alerted: witnessed, stamped, challenged (in that order)',
    (SELECT string_agg(kind, ',' ORDER BY created_at, kind) FROM notification
     WHERE kind LIKE 'pbs\_%' AND payload ->> 'award_id' = (SELECT award_id::text FROM n2)), 'pbs_witnessed,pbs_stamped,pbs_challenged');
SELECT pg_temp.expect('the alert says how far along it is',
    (SELECT (payload ->> 'number') || '/' || (payload ->> 'serial') FROM notification WHERE kind = 'pbs_stamped'
       AND payload ->> 'award_id' = (SELECT award_id::text FROM n2)), '2/PBS-0004');
SELECT pg_temp.expect('the holder sees the open challenge on their list',
    (SELECT open_challenges FROM fn_pbs_my_awards() WHERE accomplishment_code = 'N002'), 1::bigint);
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('only PBS admins see challenges',
    'SELECT * FROM fn_pbs_challenges()', 'PBS admins only');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('admins see the open challenge with who raised it',
    (SELECT serial || '/' || raised_by_handle || '/' || evidence_url FROM fn_pbs_challenges()),
    'PBS-0004/cole.12oclock/https://example.com/proof');
SELECT fn_pbs_rule_challenge((SELECT challenge_id FROM fn_pbs_challenges()), false, 'Dre confirmed it in person');
SELECT pg_temp.expect('dismissed: off the open list, on the full list with the ruling; the washer stays valid',
    (SELECT count(*) FROM fn_pbs_challenges()) || '/'
    || (SELECT status || ' by ' || ruled_by_handle FROM fn_pbs_challenges(false) WHERE serial = 'PBS-0004') || '/'
    || (SELECT status FROM fn_pbs_washer('PBS-0004')), '0/dismissed by ace_wheelies/valid');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('whoever raised it hears the ruling',
    (SELECT (payload ->> 'outcome') || ': ' || (payload ->> 'ruling') FROM notification WHERE kind = 'pbs_challenge_ruled'),
    'dismissed: Dre confirmed it in person');
SELECT pg_temp.as_rider(:F);
SELECT pg_temp.expect('…and so does the holder', (SELECT payload ->> 'side' FROM notification WHERE kind = 'pbs_challenge_ruled'
       AND payload ->> 'award_id' = (SELECT award_id::text FROM n2)), 'holder');
SELECT pg_temp.as_rider(:A);

-- Account moves waiting on an admin.
SELECT pg_temp.as_rider(:C);
CREATE TEMP TABLE mig2 AS SELECT fn_pbs_request_migration((SELECT public_code FROM codes WHERE who = 'dre'),
    'admin_review', (SELECT public_code FROM codes WHERE who = 'bree'), 'Dre got a new phone') AS id;
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('only the move-deciding role sees pending moves',
    'SELECT * FROM fn_pbs_moves_to_decide()', 'Not allowed');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('admins see the move, the witness, and that the wait isn''t over',
    (SELECT holder_name || '/' || from_handle || '->' || to_handle || '/' || witness_name || '/' || can_approve
     FROM fn_pbs_moves_to_decide()), 'Dre/dre_stoppies->cole.12oclock/Bree/false');
SELECT fn_pbs_decide_migration((SELECT id FROM mig2), false, 'Dre still has his phone');
SELECT pg_temp.expect('a rejected move leaves the list', (SELECT count(*) FROM fn_pbs_moves_to_decide()), 0::bigint);

-- Staff roles by handle.
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('only PBS admins grant roles',
    $q$SELECT fn_pbs_set_role('dre_stoppies', 'pbs_admin')$q$, 'PBS admins only');
SELECT pg_temp.as_rider(:A);
SELECT fn_pbs_set_role('@Dre_Stoppies', 'stamper');
SELECT pg_temp.expect('granted by handle; the staff list shows who granted it',
    (SELECT role || ' by ' || granted_by_handle FROM fn_pbs_staff_list() WHERE handle = 'dre_stoppies'), 'stamper by ace_wheelies');
SELECT pg_temp.expect_error('no locking yourself out',
    $q$SELECT fn_pbs_set_role('ace_wheelies', 'pbs_admin', false)$q$, 'own admin role');
SELECT pg_temp.expect_error('roles are stamper or pbs_admin',
    $q$SELECT fn_pbs_set_role('dre_stoppies', 'app_admin')$q$, 'stamper or pbs_admin');
SELECT pg_temp.expect_error('handle must exist',
    $q$SELECT fn_pbs_set_role('nobody_here', 'stamper')$q$, 'No rider');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('the new stamper sees the queue', (SELECT count(*) >= 0 FROM fn_pbs_stamp_queue()), true);
SELECT pg_temp.as_rider(:A);
SELECT fn_pbs_set_role('dre_stoppies', 'stamper', false);
SELECT pg_temp.expect('revoked: off the staff list', (SELECT count(*) FROM fn_pbs_staff_list() WHERE handle = 'dre_stoppies'), 0::bigint);
RESET ROLE;
SELECT pg_temp.expect('no PBS function is executable by PUBLIC any more',
    (SELECT count(*) FROM pg_proc, aclexplode(proacl) acl
     WHERE proname LIKE 'fn\_pbs\_%' AND pronamespace = 'public'::regnamespace AND acl.grantee = 0), 0::bigint);
SET ROLE authenticated;

-- =============================================================================
-- 31. REPORTS, MODERATION, FEEDBACK (029)
-- =============================================================================
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('my staff roles: only mine, both kinds',
    (SELECT fn_my_staff()::text), '{"pbs": ["pbs_admin"], "platform": []}');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('a moderator learns they''re a moderator', (SELECT fn_my_staff() ->> 'platform'), '["moderator"]');

SELECT pg_temp.as_rider(:C);
CREATE TEMP TABLE rep AS SELECT (fn_report('rider', (SELECT rider_id FROM ids WHERE handle = 'bree636'), 'harassment', '  keeps DMing me  ')).report_id;
GRANT SELECT ON rep TO authenticated;
SELECT pg_temp.expect('reporting the same rider again while it''s open returns the same report',
    (fn_report('rider', (SELECT rider_id FROM ids WHERE handle = 'bree636'), 'harassment')).report_id, (SELECT report_id FROM rep));
SELECT pg_temp.expect_error('no reporting yourself',
    $q$SELECT fn_report('rider', fn_me(), 'spam')$q$, 'yourself');
SELECT pg_temp.expect_error('the target has to exist',
    $q$SELECT fn_report('event', gen_random_uuid(), 'spam')$q$, 'Nothing to report');
RESET ROLE;
CREATE TEMP TABLE some_msg AS SELECT message_id FROM message WHERE kind = 'text' ORDER BY created_at LIMIT 1;
GRANT SELECT ON some_msg TO authenticated;
SET ROLE authenticated; SELECT pg_temp.as_rider(:C);
SELECT FROM fn_report('message', (SELECT message_id FROM some_msg), 'spam');
SELECT pg_temp.expect_error('only moderators see the queue', 'SELECT * FROM fn_reports()', 'Moderators only');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('the queue names the target, links it, and trims the details',
    (SELECT target_label || ' ' || target_path || ' / ' || reporter_handle || ' / ' || details FROM fn_reports() WHERE report_id = (SELECT report_id FROM rep)),
    '@bree636 /r/bree636 / cole.12oclock / keeps DMing me');
SELECT pg_temp.expect('a reported message points to its chat for the audited review, without the text',
    (SELECT (conversation_id IS NOT NULL) || ' ' || (target_label LIKE 'Message from @%') FROM fn_reports() WHERE target_kind = 'message'),
    'true true');
SELECT pg_temp.expect('the moderator reads the chat with handles, and the read is logged',
    (SELECT count(*) > 0 AND bool_and(sender_handle IS NOT NULL OR kind = 'system')
     FROM fn_moderator_read_chat((SELECT conversation_id FROM fn_reports() WHERE target_kind = 'message'), 'report ' || (SELECT report_id::text FROM rep))), true);
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect_error('…and only a moderator can',
    $q$SELECT * FROM fn_moderator_read_chat((SELECT conversation_id FROM conversation LIMIT 1), 'curious')$q$, 'Moderators only');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('closing a report says what was done',
    $q$SELECT fn_review_report((SELECT report_id FROM rep), 'actioned', ' ')$q$, 'Say what was done');
SELECT FROM fn_review_report((SELECT report_id FROM rep), 'actioned', 'Talked to Bree; she''ll stop');
SELECT pg_temp.expect('closed: off the open queue, on the full list with the moderator',
    (SELECT count(*) FROM fn_reports() WHERE report_id = (SELECT report_id FROM rep)) || '/'
    || (SELECT status || ' by ' || reviewed_by_handle FROM fn_reports(false) WHERE report_id = (SELECT report_id FROM rep)),
    '0/actioned by dre_stoppies');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('the reporter sees what happened to their report',
    (SELECT status || ': ' || resolution FROM report WHERE report_id = (SELECT report_id FROM rep)), 'actioned: Talked to Bree; she''ll stop');

-- Feedback from testers.
SELECT pg_temp.expect_error('empty feedback is refused', $q$SELECT fn_send_feedback('bug', '   ')$q$, 'Write something');
SELECT pg_temp.expect_error('feedback kinds are fixed', $q$SELECT fn_send_feedback('rant', 'hello')$q$, 'feedback_kind_check');
CREATE TEMP TABLE fb AS SELECT fn_send_feedback('bug', 'The map button does nothing on my phone', '/e/123', 'iPhone Safari', 'abc123') AS id;
GRANT SELECT ON fb TO authenticated;
SELECT pg_temp.expect('a tester reads their own feedback', (SELECT kind || '/' || status || '/' || page FROM feedback), 'bug/new//e/123');
SELECT pg_temp.expect_error('…but can''t edit it directly',
    'UPDATE feedback SET status = ''fixed''', 'permission denied');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('other riders can''t read it', (SELECT count(*) FROM feedback), 0::bigint);
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('moderators don''t get the feedback list', 'SELECT * FROM fn_feedback_list()', 'App admins only');
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect('app admins see every tester''s feedback with their handle',
    (SELECT handle || ': ' || body FROM fn_feedback_list('new')), 'cole.12oclock: The map button does nothing on my phone');
SELECT FROM fn_review_feedback((SELECT id FROM fb), 'planned', 'Good catch — fixing it this week');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('the tester sees the status and the reply, and gets an alert',
    (SELECT status || ' / ' || admin_note FROM feedback) || ' / ' || (SELECT payload ->> 'status' FROM notification WHERE kind = 'feedback_update'),
    'planned / Good catch — fixing it this week / planned');
SELECT count(fn_send_feedback('idea', 'idea number ' || n)) FROM generate_series(1, 19) n;
SELECT pg_temp.expect_error('20 a day per tester', $q$SELECT fn_send_feedback('idea', 'one too many')$q$, '20 today');

-- =============================================================================
-- 32. AT THE EVENT (030 + 006): jobs by handle, "I'm here" check-in, turnout
-- =============================================================================
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('LOT_DAY', 'Check-in Lot Day', now() + interval '1 hour', 'Portage, MI', p_visibility => 'public');
SELECT FROM fn_create_event('LOT_DAY', 'Next Month Lot Day', now() + interval '30 days', 'Portage, MI', p_visibility => 'public');
RESET ROLE; CREATE TEMP TABLE cin AS SELECT event_id FROM event WHERE title = 'Check-in Lot Day';
GRANT SELECT ON cin TO authenticated; SET ROLE authenticated;
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_submit_rsvp((SELECT event_id FROM cin), 'going');
SELECT pg_temp.expect_error('only hosts hand out jobs',
    $q$SELECT fn_set_event_role((SELECT event_id FROM cin), 'bree636', 'lot_lead')$q$, 'Only hosts');
SELECT pg_temp.as_rider(:A);
SELECT fn_set_event_role((SELECT event_id FROM cin), '@Bree636', 'lot_lead');
SELECT pg_temp.expect_error('jobs go to riders who are going',
    $q$SELECT fn_set_event_role((SELECT event_id FROM cin), 'cole.12oclock', 'medic')$q$, 'who are going');
SELECT pg_temp.expect_error('…on every path in, not just the function',
    $q$INSERT INTO event_role (event_id, rider_id, role, assigned_by)
       SELECT (SELECT event_id FROM cin), rider_id, 'medic', fn_me() FROM ids WHERE handle = 'cole.12oclock'$q$, 'who are going');
SELECT pg_temp.expect_error('jobs fit the kind of event (no sweep at a lot day)',
    $q$SELECT fn_set_event_role((SELECT event_id FROM cin), 'bree636', 'sweep')$q$, 'isn''t one for this kind');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('the rider is told about the job, and everyone sees it on the event',
    (SELECT payload ->> 'role' FROM notification WHERE kind = 'event_role') || '/'
    || (SELECT roles -> 0 ->> 'handle' FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM cin)), 'lot_lead/bree636');
SELECT pg_temp.as_rider(:A);
SELECT fn_set_event_role((SELECT event_id FROM cin), 'bree636', 'lot_lead', false);
SELECT pg_temp.expect('a job can be taken back',
    (SELECT count(*) FROM event_role WHERE event_id = (SELECT event_id FROM cin)), 0::bigint);

SELECT pg_temp.as_rider(:B);
SELECT FROM fn_check_in((SELECT event_id FROM cin));
SELECT pg_temp.expect('checking in twice is fine', (fn_check_in((SELECT event_id FROM cin))).rider_id IS NOT NULL, true);
SELECT pg_temp.expect('I can see that I checked in',
    (SELECT count(*) FROM event_checkin WHERE event_id = (SELECT event_id FROM cin) AND rider_id = fn_me()), 1::bigint);
SELECT pg_temp.expect_error('check-in opens 2 hours before the start',
    $q$SELECT fn_check_in((SELECT event_id FROM event WHERE title = 'Next Month Lot Day'))$q$, 'not open');
SELECT pg_temp.as_rider(:C);
SELECT FROM fn_check_in((SELECT event_id FROM cin));
SELECT pg_temp.expect('riders don''t get the turnout numbers',
    (SELECT count(*) FROM vw_event_turnout WHERE event_id = (SELECT event_id FROM cin)), 0::bigint);
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('the host sees turnout: going / checked in / walk-ins / no-shows so far',
    (SELECT said_going || '/' || checked_in || '/' || walk_ins || '/' || no_shows FROM vw_event_turnout WHERE event_id = (SELECT event_id FROM cin)),
    '2/2/1/1');

-- =============================================================================
-- 33. EACH KIND OF EVENT ASKS FOR WHAT FITS IT (031)
-- =============================================================================
SELECT pg_temp.expect('rides roll out, shows open their doors, track days open their gates',
    (SELECT string_agg(code || '=' || start_label, ',' ORDER BY code) FROM event_type WHERE code IN ('RIDE_OUT', 'SHOW', 'TRACK_DAY')),
    'RIDE_OUT=Roll out,SHOW=Doors open,TRACK_DAY=Gates open');
SELECT pg_temp.expect('charity and memorial rides are one type',
    (SELECT name || '/' || uses_route || '/' || spot_rules FROM event_type WHERE code = 'CHARITY'), 'Charity / Memorial Ride/true/open');
SELECT pg_temp.expect('rides get corkers; lot days don''t',
    (SELECT ('corker' = ANY (jobs)) || '/' || (SELECT 'corker' = ANY (jobs) FROM event_type WHERE code = 'LOT_DAY') FROM event_type WHERE code = 'RIDE_OUT'),
    'true/false');
SELECT pg_temp.expect('officials: shown for rides, a link on lot days, off for hang outs',
    (SELECT string_agg(officials, ',' ORDER BY code) FROM event_type WHERE code IN ('HANG_OUT', 'LOT_DAY', 'RIDE_OUT')), 'off,optional,shown');

SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('TRACK_DAY', 'Grattan Day', now() + interval '10 days', 'Belding, MI', p_visibility => 'public');
SELECT FROM fn_create_event('CHARITY', 'Ride for Bigz', now() + interval '12 days', 'Portage, MI', p_visibility => 'friends',
    p_place_name => 'VFW lot', p_location_requires_rsvp => true);
RESET ROLE;
CREATE TEMP TABLE kinds AS SELECT title, event_id FROM event WHERE title IN ('Grattan Day', 'Ride for Bigz', 'Sunday Lot Day');
GRANT SELECT ON kinds TO authenticated;
SET ROLE authenticated; SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('no lot-permission badge for a track day; a lot day still gets one',
    (SELECT permission_status FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM kinds WHERE title = 'Grattan Day')) || '/'
    || (SELECT permission_status FROM vw_event_decorum WHERE event_id = (SELECT event_id FROM kinds WHERE title = 'Sunday Lot Day')),
    'not_applicable/unconfirmed');

SELECT pg_temp.expect_error('a charity / memorial ride says who it''s for',
    $q$SELECT fn_set_event_details((SELECT event_id FROM kinds WHERE title = 'Ride for Bigz'), '{"distance": "25 miles"}')$q$, 'Fill in: Riding for');
SELECT pg_temp.expect_error('details belong to the kind of event',
    $q$SELECT fn_set_event_details((SELECT event_id FROM kinds WHERE title = 'Ride for Bigz'), '{"riding_for": "Bigz", "track_fee": "150"}')$q$, 'isn''t a detail');
SELECT pg_temp.expect_error('links are links',
    $q$SELECT fn_set_event_details((SELECT event_id FROM kinds WHERE title = 'Ride for Bigz'), '{"riding_for": "Bigz", "donation_link": "gofundme"}')$q$, 'https://');
SELECT fn_set_event_details((SELECT event_id FROM kinds WHERE title = 'Ride for Bigz'),
    '{"riding_for": "In memory of Marcus Hill", "donation_link": "https://example.com/bigz", "destination": "Fort Custer cemetery", "distance": " "}');
SELECT fn_set_event_details((SELECT event_id FROM kinds WHERE title = 'Grattan Day'), '{"track_fee": "$1,150.5", "gear": "Full leathers"}');
SELECT pg_temp.expect('money is stored as a plain amount; blanks are dropped',
    (SELECT string_agg(key || '=' || value, ',' ORDER BY sort_order) FROM fn_event_details((SELECT event_id FROM kinds WHERE title = 'Grattan Day'))),
    'track_fee=1150.5,gear=Full leathers');
SELECT pg_temp.expect_error('…and has to be an amount',
    $q$SELECT fn_set_event_details((SELECT event_id FROM kinds WHERE title = 'Grattan Day'), '{"track_fee": "a lot"}')$q$, 'amount in dollars');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect_error('only hosts set details',
    $q$SELECT fn_set_event_details((SELECT event_id FROM kinds WHERE title = 'Grattan Day'), '{}')$q$, 'Only hosts');
SELECT pg_temp.expect('a friend sees who it''s for, but not where the ride goes before they can see the spot',
    (SELECT string_agg(key, ',' ORDER BY sort_order) FROM fn_event_details((SELECT event_id FROM kinds WHERE title = 'Ride for Bigz'))),
    'riding_for,donation_link');
SELECT pg_temp.expect_error('event details aren''t readable straight from the table',
    'SELECT count(*) FROM event_detail', 'permission denied');
SELECT FROM fn_submit_rsvp((SELECT event_id FROM kinds WHERE title = 'Ride for Bigz'), 'going');
SELECT pg_temp.expect('once they can see the spot, they see the destination too',
    (SELECT value FROM fn_event_details((SELECT event_id FROM kinds WHERE title = 'Ride for Bigz')) WHERE key = 'destination'), 'Fort Custer cemetery');
SELECT pg_temp.as_rider(:A);
SELECT fn_set_event_role((SELECT event_id FROM kinds WHERE title = 'Ride for Bigz'), 'bree636', 'corker');
SELECT pg_temp.expect('a rider going on a ride can be a corker',
    (SELECT role FROM event_role WHERE event_id = (SELECT event_id FROM kinds WHERE title = 'Ride for Bigz')), 'corker');

-- =============================================================================
-- 34. FIXING A LOGGED ACCOMPLISHMENT BEFORE ANYONE VOUCHES (032)
-- =============================================================================
SELECT pg_temp.as_rider(:F);
CREATE TEMP TABLE fix AS SELECT fn_pbs_log_award('N040', now() - interval '1 day', p_area => 'Portage', p_note => 'first try') AS id;
GRANT SELECT ON fix TO authenticated;
SELECT pg_temp.expect('fresh: the owner can edit it', (SELECT can_edit FROM fn_pbs_award((SELECT id FROM fix))), true);
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect_error('only the stack''s owner edits',
    $q$SELECT fn_pbs_edit_award((SELECT id FROM fix), 'N041', now())$q$, 'Only the stack''s owner');
SELECT pg_temp.as_rider(:F);
SELECT pg_temp.expect_error('video proof still needs a link',
    $q$SELECT fn_pbs_edit_award((SELECT id FROM fix), 'N041', now() - interval '2 days', 'video')$q$, 'needs a link');
SELECT pg_temp.expect_error('not in the future',
    $q$SELECT fn_pbs_edit_award((SELECT id FROM fix), 'N041', now() + interval '2 days')$q$, 'future');
SELECT pg_temp.expect_error('not something already on the stack',
    $q$SELECT fn_pbs_edit_award((SELECT id FROM fix), 'N002', now() - interval '2 days')$q$, 'already on this stack');
SELECT fn_pbs_edit_award((SELECT id FROM fix), 'n041', now() - interval '2 days', 'video', 'https://example.com/clip', 'Kalamazoo, MI', 'second try');
SELECT pg_temp.expect('the award reads as edited everywhere: list, page, link, note',
    (SELECT accomplishment_code || '/' || area FROM fn_pbs_my_awards() WHERE award_id = (SELECT id FROM fix)) || '/'
    || (SELECT evidence_kind || '/' || evidence_url || '/' || note || '/' || (last_edited_at IS NOT NULL) FROM fn_pbs_award((SELECT id FROM fix))),
    'N041/Kalamazoo, MI/video/https://example.com/clip/second try/true');
SELECT pg_temp.expect_error('the edited accomplishment counts as on the stack',
    $q$SELECT fn_pbs_log_award('N041', now() - interval '1 day')$q$, 'Already logged');
SELECT pg_temp.expect('…and the old one is free to log again',
    (SELECT fn_pbs_log_award('N040', now() - interval '1 day') IS NOT NULL), true);
SELECT fn_pbs_edit_award((SELECT id FROM fix), 'N041', (SELECT performed_at FROM fn_pbs_my_awards() WHERE award_id = (SELECT id FROM fix)),
    'video', 'https://example.com/clip', 'Kalamazoo, MI', 'second try');
RESET ROLE;
SELECT pg_temp.expect('nothing changed → nothing recorded; the original row is untouched; the edit is in the ledger',
    (SELECT count(*) FROM pbs.award_edit WHERE award_id = (SELECT id FROM fix)) || '/'
    || (SELECT accomplishment.code || '/' || award.note FROM pbs.award JOIN pbs.accomplishment USING (accomplishment_id) WHERE award_id = (SELECT id FROM fix)) || '/'
    || (SELECT count(*) FROM pbs.ledger WHERE table_name = 'award_edit' AND row_key = (SELECT id::text FROM fix)),
    '1/N040/first try/1');
SELECT pg_temp.expect_error('edits can''t be edited or deleted either',
    $q$DELETE FROM pbs.award_edit WHERE award_id = (SELECT id FROM fix)$q$, 'append-only');
SET ROLE authenticated;
SELECT pg_temp.as_rider(:D);
SELECT fn_pbs_witness((SELECT id FROM fix), 'Saw the second try');
SELECT pg_temp.as_rider(:F);
SELECT pg_temp.expect('once someone vouches, the details are locked',
    (SELECT can_edit FROM fn_pbs_award((SELECT id FROM fix))), false);
SELECT pg_temp.expect_error('…and the database says why',
    $q$SELECT fn_pbs_edit_award((SELECT id FROM fix), 'N042', now() - interval '2 days')$q$, 'already vouched');

-- =============================================================================
-- 35. DELETING A CANCELED EVENT (033)
-- =============================================================================
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('LOT_DAY', 'Oops Duplicate', now() + interval '3 days', 'Portage, MI', p_visibility => 'public');
RESET ROLE; CREATE TEMP TABLE dup AS SELECT event_id FROM event WHERE title = 'Oops Duplicate';
GRANT SELECT ON dup TO authenticated; SET ROLE authenticated;
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_submit_rsvp((SELECT event_id FROM dup), 'going');
SELECT pg_temp.as_rider(:A);
SELECT fn_set_event_role((SELECT event_id FROM dup), 'bree636', 'lot_lead');
SELECT pg_temp.expect_error('cancel first, so guests get the note',
    $q$SELECT fn_delete_event((SELECT event_id FROM dup))$q$, 'Cancel the event first');
SELECT FROM fn_post_event_update((SELECT event_id FROM dup), 'Posted it twice, sorry', 'canceled');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('a guest still sees the canceled event and its chat before it''s deleted',
    (SELECT count(*) FROM event WHERE event_id = (SELECT event_id FROM dup)) || '/'
    || (SELECT count(*) FROM vw_my_conversations WHERE event_id = (SELECT event_id FROM dup)), '1/1');
SELECT pg_temp.expect_error('guests can''t delete it',
    $q$SELECT fn_delete_event((SELECT event_id FROM dup))$q$, 'Only the event''s hosts');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('the canceled event sits on the host''s hosting list until it''s deleted',
    (SELECT count(*) FROM vw_my_hosted_events WHERE event_id = (SELECT event_id FROM dup)), 1::bigint);
SELECT fn_delete_event((SELECT event_id FROM dup));
SELECT pg_temp.expect('deleted: gone for the host too — event, hosting list',
    (SELECT count(*) FROM event WHERE event_id = (SELECT event_id FROM dup)) || '/'
    || (SELECT count(*) FROM vw_my_hosted_events WHERE event_id = (SELECT event_id FROM dup)), '0/0');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('…and for guests: the event, its chat, and the alert about the job',
    (SELECT count(*) FROM event WHERE event_id = (SELECT event_id FROM dup)) || '/'
    || (SELECT count(*) FROM vw_my_conversations WHERE event_id = (SELECT event_id FROM dup)) || '/'
    || (SELECT count(*) FROM notification WHERE payload ->> 'event_id' = (SELECT event_id::text FROM dup)), '0/0/0');
RESET ROLE;
SELECT pg_temp.expect('nothing is erased: the row stays, with who deleted it',
    (SELECT (deleted_at IS NOT NULL) || '/' || (deleted_by = (SELECT rider_id FROM ids WHERE handle = 'ace_wheelies')) FROM event WHERE event_id = (SELECT event_id FROM dup)),
    'true/true');
SET ROLE authenticated;
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect_error('deleting twice says it''s gone',
    $q$SELECT fn_delete_event((SELECT event_id FROM dup))$q$, 'Event not found');
SELECT FROM fn_create_event('LOT_DAY', 'Spam Lot Day', now() + interval '3 days', 'Portage, MI', p_visibility => 'public');
SELECT FROM fn_post_event_update((SELECT event_id FROM event WHERE title = 'Spam Lot Day'), 'nvm', 'canceled');
RESET ROLE; CREATE TEMP TABLE spam AS SELECT event_id FROM event WHERE title = 'Spam Lot Day';
GRANT SELECT ON spam TO authenticated; SET ROLE authenticated;
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect_error('an app admin deleting someone else''s event says why',
    $q$SELECT fn_delete_event((SELECT event_id FROM spam))$q$, 'Say why');
SELECT fn_delete_event((SELECT event_id FROM spam), 'Report: spam event');
RESET ROLE;
SELECT pg_temp.expect('the admin''s reason is kept',
    (SELECT delete_reason FROM event WHERE event_id = (SELECT event_id FROM spam)), 'Report: spam event');
SET ROLE authenticated;

-- =============================================================================
-- 36. THE ADMIN PANEL (034): acting on reports, riders, staff, the action log, the data editor
-- =============================================================================
-- Acting on a report takes a moderator, a reason, and an action that fits the target.
SELECT pg_temp.as_rider(:C);
CREATE TEMP TABLE rep_jay AS SELECT (fn_report('rider', (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'harassment', 'threats in DMs')).report_id;
GRANT SELECT ON rep_jay TO authenticated;
SELECT pg_temp.expect_error('riders can''t moderate',
    $q$SELECT fn_moderate('suspend', 'rider', (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'threats')$q$, 'Moderators only');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('the queue names the rider behind a reported message, and that it''s still up',
    (SELECT author_handle || ' / ' || target_state FROM fn_reports() WHERE target_kind = 'message' LIMIT 1),
    'ace_wheelies / visible');
SELECT pg_temp.expect_error('every action needs a reason',
    $q$SELECT fn_moderate('suspend', 'rider', (SELECT rider_id FROM ids WHERE handle = 'jay_new'), '  ')$q$, 'Say why');
SELECT pg_temp.expect_error('the action has to fit the target',
    $q$SELECT fn_moderate('suspend', 'event', (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'threats')$q$, 'is for a rider');
SELECT pg_temp.expect_error('moderators can''t suspend themselves',
    $q$SELECT fn_moderate('suspend', 'rider', fn_me(), 'testing')$q$, 'yourself');
SELECT pg_temp.expect_error('…or other staff',
    $q$SELECT fn_moderate('suspend', 'rider', (SELECT rider_id FROM ids WHERE handle = 'eve.wrench'), 'testing')$q$, 'Staff can''t be suspended');
SELECT fn_moderate('suspend', 'rider', (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'Threats in DMs; see report', (SELECT report_id FROM rep_jay));
SELECT pg_temp.expect('suspending from a report closes it, saying what was done',
    (SELECT status || ': ' || resolution FROM fn_reports(false) WHERE report_id = (SELECT report_id FROM rep_jay)),
    'actioned: Account suspended: Threats in DMs; see report');
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('a suspended rider has no profile in the app…', (SELECT fn_me() IS NULL), true);
SELECT pg_temp.expect('…but the app can tell them why',
    (SELECT status || ': ' || reason FROM fn_my_status()), 'suspended: Threats in DMs; see report');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('suspending twice says so',
    $q$SELECT fn_moderate('suspend', 'rider', (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'again')$q$, 'already suspended');
SELECT fn_moderate('unsuspend', 'rider', (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'Appeal accepted');
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('lifted: back in, and no reason shown', (SELECT status || '/' || COALESCE(reason, '-') FROM fn_my_status()), 'active/-');
SELECT pg_temp.as_rider(:D);
SELECT fn_moderate('warn', 'rider', (SELECT rider_id FROM ids WHERE handle = 'bree636'), 'Keep the DMs friendly, please');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('a warning reaches the rider as an alert with the note',
    (SELECT payload ->> 'note' FROM notification WHERE kind = 'moderator_note'), 'Keep the DMs friendly, please');

-- Removing a reported message.
SELECT pg_temp.as_rider(:D);
SELECT fn_moderate('remove_message', 'message', (SELECT message_id FROM some_msg), 'Spam link',
    (SELECT report_id FROM fn_reports() WHERE target_kind = 'message' LIMIT 1));
SELECT pg_temp.expect('the message is removed and its report closed',
    (SELECT target_state || ' / ' || status || ': ' || resolution FROM fn_reports(false) WHERE target_kind = 'message' LIMIT 1),
    'removed / actioned: Message removed: Spam link');
RESET ROLE;
SELECT pg_temp.expect('a removed message keeps its row, marked deleted',
    (SELECT deleted_at IS NOT NULL FROM message WHERE message_id = (SELECT message_id FROM some_msg)), true);
SET ROLE authenticated;

-- Taking an event down: canceled (guests are told) and hidden; it can come back.
SELECT pg_temp.as_rider(:A);
SELECT FROM fn_create_event('LOT_DAY', 'Sketchy Lot Day', now() + interval '4 days', 'Portage, MI', p_visibility => 'public');
RESET ROLE; CREATE TEMP TABLE sketchy AS SELECT event_id FROM event WHERE title = 'Sketchy Lot Day';
GRANT SELECT ON sketchy TO authenticated; SET ROLE authenticated;
SELECT pg_temp.as_rider(:B);
SELECT FROM fn_submit_rsvp((SELECT event_id FROM sketchy), 'going');
SELECT pg_temp.as_rider(:D);
SELECT fn_moderate('take_down_event', 'event', (SELECT event_id FROM sketchy), 'Street takeover on a public road');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('taken down: gone for guests', (SELECT count(*) FROM event WHERE event_id = (SELECT event_id FROM sketchy)), 0::bigint);
RESET ROLE;
SELECT pg_temp.expect('…canceled with a note from the moderators, and the reason kept',
    (SELECT status || ' / ' || delete_reason FROM event WHERE event_id = (SELECT event_id FROM sketchy)) || ' / '
    || (SELECT body FROM event_update WHERE event_id = (SELECT event_id FROM sketchy) AND update_kind = 'canceled'),
    'canceled / Street takeover on a public road / Canceled by LotDaze moderators.');
SET ROLE authenticated;
SELECT pg_temp.as_rider(:D);
SELECT fn_moderate('restore_event', 'event', (SELECT event_id FROM sketchy), 'Host showed the lot owner''s OK');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('restored: visible again, still canceled',
    (SELECT status::text FROM event WHERE event_id = (SELECT event_id FROM sketchy)), 'canceled');

-- Hiding a crew.
SELECT pg_temp.as_rider(:D);
SELECT fn_moderate('hide_crew', 'org', (SELECT org_id FROM org WHERE slug = 'gus-crew'), 'Crew bio doxxes a rider');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('a hidden crew is gone for riders', (SELECT count(*) FROM org WHERE slug = 'gus-crew'), 0::bigint);
SELECT pg_temp.as_rider(:D);
RESET ROLE; CREATE TEMP TABLE gus_crew AS SELECT org_id FROM org WHERE slug = 'gus-crew'; GRANT SELECT ON gus_crew TO authenticated; SET ROLE authenticated;
SELECT fn_moderate('restore_crew', 'org', (SELECT org_id FROM gus_crew), 'Bio fixed');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('…and back when restored', (SELECT count(*) FROM org WHERE slug = 'gus-crew'), 1::bigint);

-- Looking riders up, and the log.
SELECT pg_temp.expect_error('only staff look riders up', $q$SELECT * FROM fn_admin_rider_search('bree')$q$, 'Moderators only');
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('rider search matches handles, the exact one first',
    (SELECT string_agg(handle, ',') FROM fn_admin_rider_search('@bree636')), 'bree636');
SELECT pg_temp.expect('a rider''s page shows reports about them and what staff did',
    (SELECT (fn_admin_rider((SELECT rider_id FROM ids WHERE handle = 'jay_new')) -> 'reports_about' -> 0 ->> 'status') || ' / '
        || (SELECT string_agg(action ->> 'action', ',') FROM jsonb_array_elements(fn_admin_rider((SELECT rider_id FROM ids WHERE handle = 'jay_new')) -> 'actions') action)),
    'actioned / unsuspend,suspend');
SELECT pg_temp.expect('the action log keeps every action with who and why',
    (SELECT count(*) || ' / ' || bool_and(acted_by_handle = 'dre_stoppies' AND reason IS NOT NULL) FROM fn_staff_actions()), '8 / true');
SELECT pg_temp.expect('…and filters to one target',
    (SELECT string_agg(action, ',' ORDER BY acted_at) FROM fn_staff_actions('event', (SELECT event_id::text FROM sketchy))),
    'take_down_event,restore_event');

-- Platform staff, by handle.
SELECT pg_temp.expect_error('moderators don''t manage staff', 'SELECT * FROM fn_platform_staff_list()', 'App admins only');
SELECT pg_temp.as_rider(:E);
SELECT fn_set_platform_role('@cole.12oclock', 'moderator');
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('a new moderator gets the role', (SELECT fn_my_staff() ->> 'platform'), '["moderator"]');
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect('the staff list shows roles by handle, with who granted them',
    (SELECT string_agg(handle || ':' || role || ':' || COALESCE(granted_by_handle, '-'), ',' ORDER BY role, handle) FROM fn_platform_staff_list()),
    'eve.wrench:app_admin:-,cole.12oclock:moderator:eve.wrench,dre_stoppies:moderator:-');
SELECT fn_set_platform_role('cole.12oclock', 'moderator', false);
SELECT pg_temp.expect('…and removing it takes it away', (SELECT count(*) FROM fn_platform_staff_list() WHERE handle = 'cole.12oclock'), 0::bigint);
SELECT pg_temp.expect_error('an app admin can''t remove their own app admin role',
    $q$SELECT fn_set_platform_role('eve.wrench', 'app_admin', false)$q$, 'own app admin');
SELECT pg_temp.expect_error('roles are only moderator and app_admin',
    $q$SELECT fn_set_platform_role('bree636', 'owner')$q$, 'moderator or app_admin');

-- The data editor: only what the spec lists, only for app admins, every change logged.
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect_error('moderators don''t get the data editor', $q$SELECT * FROM fn_admin_list('event_type')$q$, 'App admins only');
SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect_error('only entities in the spec', $q$SELECT * FROM fn_admin_list('platform_staff')$q$, 'Unknown entity');
SELECT pg_temp.expect('search finds a kind of event, keyed by its id',
    (SELECT label || ' ' || (id ? 'event_type_id') FROM fn_admin_list('event_type', 'memorial')), 'Charity / Memorial Ride true');
SELECT pg_temp.expect('search text is data, not SQL',
    (SELECT count(*) FROM fn_admin_list('event_type', $s$' OR 1=1 --$s$)), 0::bigint);
CREATE TEMP TABLE charity_id AS SELECT id FROM fn_admin_list('event_type', 'memorial');
SELECT fn_admin_edit('event_type', (SELECT id FROM charity_id), '{"blurb": "Ride for a cause or for someone we lost", "jobs": ["road_captain", "sweep", "corker"], "code": "HACKED"}');
SELECT pg_temp.expect('an edit changes spec fields (lists too) and ignores anything else',
    (SELECT blurb || ' / ' || array_to_string(jobs, ',') || ' / ' || code FROM event_type WHERE event_type_id = CAST ((SELECT id ->> 'event_type_id' FROM charity_id) AS SMALLINT)),
    'Ride for a cause or for someone we lost / road_captain,sweep,corker / CHARITY');
SELECT pg_temp.expect_error('a patch with nothing editable is refused',
    $q$SELECT fn_admin_edit('event_type', (SELECT id FROM charity_id), '{"code": "HACKED"}')$q$, 'Nothing that can be changed');
SELECT pg_temp.expect_error('the table''s own rules still apply',
    $q$SELECT fn_admin_edit('event_type', (SELECT id FROM charity_id), '{"jobs": ["bouncer"]}')$q$, 'event_type_jobs_check');
SELECT pg_temp.expect('the record shows its values and its history, before and after',
    (SELECT (rec -> 'values' ->> 'blurb') || ' / ' || (rec -> 'history' -> 0 ->> 'action') || ' by ' || (rec -> 'history' -> 0 ->> 'by')
        || ' / ' || (rec -> 'history' -> 0 -> 'after' ->> 'blurb' <> rec -> 'history' -> 0 -> 'before' ->> 'blurb')
     FROM (SELECT fn_admin_record('event_type', (SELECT id FROM charity_id)) AS rec) record),
    'Ride for a cause or for someone we lost / edit by eve.wrench / true');
SELECT fn_admin_edit('app_setting', '{"key": "stats_min_events_per_cell"}', '{"value": 2}');
RESET ROLE;
SELECT pg_temp.expect('settings take JSON values', (SELECT value FROM app_setting WHERE key = 'stats_min_events_per_cell'), CAST ('2' AS JSONB));
SET ROLE authenticated; SELECT pg_temp.as_rider(:E);
SELECT fn_admin_edit('app_setting', '{"key": "stats_min_events_per_cell"}', '{"value": 1}');
SELECT pg_temp.expect_error('settings aren''t created here',
    $q$SELECT fn_admin_create('app_setting', '{"value": 1}')$q$, 'aren''t made here');
SELECT pg_temp.expect_error('a new row names its required fields',
    $q$SELECT fn_admin_create('riding_style', '{"code": "drift"}')$q$, 'Fill in: Name');
CREATE TEMP TABLE drift AS SELECT fn_admin_create('riding_style', '{"code": "drift", "name": "Drift"}') -> 'id' AS id;
SELECT pg_temp.expect_error('duplicates are refused in plain words',
    $q$SELECT fn_admin_create('riding_style', '{"code": "drift", "name": "Drift again"}')$q$, 'already one');
RESET ROLE;
INSERT INTO rider_riding_style (rider_id, riding_style_id) SELECT rider_id, CAST ((SELECT id ->> 'riding_style_id' FROM drift) AS SMALLINT) FROM ids WHERE handle = 'bree636';
SET ROLE authenticated; SELECT pg_temp.as_rider(:E);
SELECT pg_temp.expect_error('deleting says why',
    $q$SELECT fn_admin_delete('riding_style', (SELECT id FROM drift), '')$q$, 'Say why');
SELECT pg_temp.expect_error('a style riders picked can''t be deleted',
    $q$SELECT fn_admin_delete('riding_style', (SELECT id FROM drift), 'Not a real style')$q$, 'Still in use');
SELECT pg_temp.expect_error('kinds of event can''t be deleted here',
    $q$SELECT fn_admin_delete('event_type', (SELECT id FROM charity_id), 'nope')$q$, 'aren''t deleted here');
CREATE TEMP TABLE new_detail AS SELECT fn_admin_create('event_type_detail',
    jsonb_build_object('event_type_id', (SELECT id -> 'event_type_id' FROM charity_id), 'key', 'in_memory_of', 'label', 'In memory of', 'kind', 'text')) -> 'id' AS id;
SELECT pg_temp.expect('a new extra field joins its kind of event, keyed by both columns',
    (SELECT (id ? 'event_type_id') || ' ' || (id ->> 'key') FROM new_detail), 'true in_memory_of');
SELECT fn_admin_edit('event_type_detail', (SELECT id FROM new_detail), '{"label": "Riding in memory of", "key": "renamed"}');
SELECT fn_admin_delete('event_type_detail', (SELECT id FROM new_detail), 'Testing the editor');
SELECT pg_temp.expect('create, edit (key unchanged), delete — all in the log',
    (SELECT string_agg(action, ',' ORDER BY acted_at) FROM fn_staff_actions('event_type_detail')), 'create,edit,delete');
SELECT pg_temp.expect('the deleted field''s last values are kept in the log',
    (SELECT before_row ->> 'key' || ' / ' || (before_row ->> 'label') FROM fn_staff_actions('event_type_detail') WHERE action = 'delete'),
    'in_memory_of / Riding in memory of');

-- =============================================================================
-- 37. FINDING RIDERS (035): search on by default, matches anywhere in a handle or name
-- =============================================================================
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('search matches the middle of a handle',
    (SELECT string_agg(handle, ',' ORDER BY handle) FROM fn_search_riders('wheel')), 'ace_wheelies');
SELECT pg_temp.expect('…and a display name, starts-with first',
    (SELECT string_agg(handle, ',') FROM fn_search_riders('bree')), 'bree636,bree_newphone');
SELECT pg_temp.expect('an exact handle comes first',
    (SELECT handle FROM fn_search_riders('@bree_newphone') LIMIT 1), 'bree_newphone');
SELECT pg_temp.expect('_ in a search is a real underscore, not a wildcard',
    (SELECT count(*) FROM fn_search_riders('e_w')), 1::bigint);
SELECT pg_temp.expect('one character isn''t a search',
    (SELECT count(*) FROM fn_search_riders('a')), 0::bigint);
SELECT pg_temp.expect('you don''t find yourself',
    (SELECT count(*) FROM fn_search_riders('jay')), 0::bigint);
SELECT pg_temp.as_rider(:B);
UPDATE rider_privacy SET findable = false WHERE rider_id = fn_me();
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('a rider who turns search off drops out of it',
    (SELECT string_agg(handle, ',') FROM fn_search_riders('bree')), 'bree_newphone');
SELECT pg_temp.as_rider(:B);
UPDATE rider_privacy SET findable = true WHERE rider_id = fn_me();

-- =============================================================================
-- 38. PUSH NOTIFICATIONS (036): devices, settings, who gets notified and what the lock screen says
-- (net.http_post is CI's stand-in: it records what would go to the Worker)
-- =============================================================================
RESET ROLE;
INSERT INTO vault.decrypted_secrets (name, decrypted_secret) VALUES ('push_hook_secret', 'test-hook-secret');
CREATE TEMP TABLE push_conv AS
SELECT
    (SELECT conversation_id FROM conversation WHERE kind = 'dm' AND dm_status = 'active'
        AND dm_low_id = LEAST((SELECT rider_id FROM ids WHERE handle = 'cole.12oclock'), (SELECT rider_id FROM ids WHERE handle = 'dre_stoppies'))
        AND dm_high_id = GREATEST((SELECT rider_id FROM ids WHERE handle = 'cole.12oclock'), (SELECT rider_id FROM ids WHERE handle = 'dre_stoppies'))) AS dm
    , (SELECT conversation_id FROM conversation WHERE kind = 'dm' AND dm_status = 'requested'
        AND requested_by = (SELECT rider_id FROM ids WHERE handle = 'jay_new')) AS request;
GRANT SELECT ON push_conv TO authenticated;
CREATE TEMP VIEW last_push AS SELECT body -> 'notifications' AS notifications, headers, url FROM net.http_request_queue ORDER BY id DESC LIMIT 1;
GRANT SELECT ON last_push TO authenticated;
GRANT USAGE ON SCHEMA net TO authenticated;
GRANT SELECT ON net.http_request_queue TO authenticated;
SET ROLE authenticated;

SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('notification defaults: lock screen hides the message, every kind of chat on',
    (SELECT show_preview || ',' || dm || ',' || event_chat || ',' || crew_chat || ',' || push_ready FROM fn_notification_settings()),
    'false,true,true,true,true');
SELECT pg_temp.expect_error('only real push services are accepted as a device address',
    $q$SELECT fn_push_subscribe('https://evil.example.com/fcm/send/x', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg')$q$,
    'push address');
SELECT fn_push_subscribe('https://fcm.googleapis.com/fcm/send/dre-phone', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg', 'Android · Chrome');
SELECT pg_temp.expect('a device is listed once it''s turned on', (SELECT string_agg(device, ',') FROM fn_push_devices()), 'Android · Chrome');

SELECT pg_temp.as_rider(:C);
SELECT FROM fn_send_message((SELECT dm FROM push_conv), 'meet at the plaza at 9');
SELECT pg_temp.expect('a DM goes to the Worker with the shared secret, one notification for their one device',
    (SELECT jsonb_array_length(notifications) || ' ' || (headers ->> 'x-push-secret') || ' ' || url FROM last_push),
    '1 test-hook-secret https://lotdaze.recd-it.app/api/push/send');
SELECT pg_temp.expect('by default the lock screen says who, not what',
    (SELECT (notifications -> 0 -> 'payload' ->> 'title') || ' / ' || (notifications -> 0 -> 'payload' ->> 'body') FROM last_push),
    'LotDaze / New message from @cole.12oclock');
SELECT pg_temp.expect('…and the message text isn''t in it anywhere', (SELECT position('plaza' IN notifications::text) FROM last_push), 0);
SELECT pg_temp.expect('tapping it opens the chat; the app icon shows the unread count',
    (SELECT (notifications -> 0 -> 'payload' ->> 'url') = '/messages/' || (SELECT dm FROM push_conv)
        AND CAST ((notifications -> 0 -> 'payload' ->> 'badge') AS INT) >= 1 FROM last_push), true);
SELECT pg_temp.as_rider(:D);
SELECT fn_set_notification_settings(p_show_preview => true);
SELECT pg_temp.as_rider(:C);
SELECT FROM fn_send_message((SELECT dm FROM push_conv), 'see you there');
SELECT pg_temp.expect('with previews on: the sender and the message',
    (SELECT (notifications -> 0 -> 'payload' ->> 'title') || ' / ' || (notifications -> 0 -> 'payload' ->> 'body') FROM last_push),
    '@cole.12oclock / see you there');
SELECT FROM fn_send_message((SELECT dm FROM push_conv), 'you going to {{event:' || (SELECT event_id FROM event ORDER BY created_at LIMIT 1) || '}} later?');
SELECT pg_temp.expect('a linked event shows as #event on the lock screen, never its token (037)',
    (SELECT notifications -> 0 -> 'payload' ->> 'body' FROM last_push), 'you going to #event later?');
SELECT fn_push_subscribe('https://web.push.apple.com/cole-phone', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg', 'iPhone · Safari');
SELECT FROM fn_send_message((SELECT dm FROM push_conv), 'one more');
SELECT pg_temp.expect('the sender never gets their own message',
    (SELECT string_agg(n ->> 'endpoint', ',') FROM last_push, jsonb_array_elements(notifications) n), 'https://fcm.googleapis.com/fcm/send/dre-phone');

-- Who doesn't get one.
CREATE TEMP TABLE push_count AS SELECT count(*) AS n FROM net.http_request_queue;
SELECT pg_temp.as_rider(:D);
SELECT fn_set_notification_settings(p_dm => false);
SELECT pg_temp.as_rider(:C);
SELECT FROM fn_send_message((SELECT dm FROM push_conv), 'dm notifications off');
SELECT pg_temp.as_rider(:D);
SELECT fn_set_notification_settings(p_dm => true);
SELECT fn_set_muted((SELECT dm FROM push_conv), true);
SELECT pg_temp.as_rider(:C);
SELECT FROM fn_send_message((SELECT dm FROM push_conv), 'muted chat');
SELECT pg_temp.expect('nothing is sent when that kind of chat is switched off, or the chat is muted',
    (SELECT count(*) FROM net.http_request_queue) - (SELECT n FROM push_count), 0::bigint);
SELECT pg_temp.as_rider(:D);
SELECT fn_set_muted((SELECT dm FROM push_conv), false);
RESET ROLE;
INSERT INTO message (conversation_id, sender_id, kind, body)
VALUES ((SELECT dm FROM push_conv), (SELECT rider_id FROM ids WHERE handle = 'cole.12oclock'), 'system', 'system note');
SELECT pg_temp.expect('system notes never notify', (SELECT count(*) FROM net.http_request_queue) - (SELECT n FROM push_count), 0::bigint);
DELETE FROM vault.decrypted_secrets WHERE name = 'push_hook_secret';
SET ROLE authenticated;
SELECT pg_temp.as_rider(:C);
SELECT FROM fn_send_message((SELECT dm FROM push_conv), 'not set up');
SELECT pg_temp.expect('without the secret nothing is sent, and the message still goes through',
    (SELECT count(*) FROM net.http_request_queue) - (SELECT n FROM push_count) || ' ' || (SELECT count(*) FROM message WHERE body = 'not set up'),
    '0 1');
SELECT pg_temp.expect_error('"send me a test" says when the server isn''t set up', 'SELECT fn_push_test()', 'set up on the server');
RESET ROLE;
INSERT INTO vault.decrypted_secrets (name, decrypted_secret) VALUES ('push_hook_secret', 'test-hook-secret');

-- A message request, and a location, as the lock screen would show them.
INSERT INTO message (conversation_id, sender_id, kind, body)
VALUES ((SELECT request FROM push_conv), (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'text', 'yo can I come');
SET ROLE authenticated;
SELECT pg_temp.as_rider(:A);
SELECT fn_push_subscribe('https://updates.push.services.mozilla.com/wpush/v2/ace', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg', 'Windows · Firefox');
RESET ROLE;
INSERT INTO message (conversation_id, sender_id, kind, body)
VALUES ((SELECT request FROM push_conv), (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'text', 'still there?');
SELECT pg_temp.expect('a message request says so',
    (SELECT notifications -> 0 -> 'payload' ->> 'body' FROM last_push), 'Message request from @jay_new');
UPDATE notification_setting SET show_preview = true WHERE rider_id = (SELECT rider_id FROM ids WHERE handle = 'dre_stoppies');
INSERT INTO notification_setting (rider_id, show_preview) VALUES ((SELECT rider_id FROM ids WHERE handle = 'ace_wheelies'), true);
INSERT INTO message (conversation_id, sender_id, kind, body)
VALUES ((SELECT request FROM push_conv), (SELECT rider_id FROM ids WHERE handle = 'jay_new'), 'location', '42.2917,-85.5872');
SELECT pg_temp.expect('a shared location never puts the coordinates on the lock screen',
    (SELECT (notifications -> 0 -> 'payload' ->> 'title') || ' / ' || (notifications -> 0 -> 'payload' ->> 'body') || ' / ' || position('85.58' IN notifications::text) FROM last_push),
    '@jay_new · message request / Shared a location / 0');
SET ROLE authenticated;

-- Testing, devices moving between accounts, and devices that go away.
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('"send me a test" reaches each of my devices', (SELECT fn_push_test()), 1);
SELECT pg_temp.expect('…as a test notification', (SELECT notifications -> 0 -> 'payload' ->> 'tag' FROM last_push), 'test');
SELECT fn_push_test(); SELECT fn_push_test(); SELECT fn_push_test(); SELECT fn_push_test();
SELECT pg_temp.expect_error('five tests an hour', 'SELECT fn_push_test()', 'enough tests');
RESET ROLE;
INSERT INTO net._http_response (id, status_code, content)
SELECT request_id, 200, '{"results": [{"endpoint": "https://fcm.googleapis.com/fcm/send/dre-phone", "status": 410}, {"endpoint": "https://web.push.apple.com/cole-phone", "status": 201}]}'
FROM push_send WHERE processed_at IS NULL ORDER BY push_send_id DESC LIMIT 1;
SELECT private.fn_push_collect();
SELECT pg_temp.expect('a device the push service says is gone (410) is forgotten; a delivered one is marked',
    (SELECT count(*) FROM push_subscription WHERE endpoint LIKE '%dre-phone') || ' ' ||
    (SELECT last_success_at IS NOT NULL FROM push_subscription WHERE endpoint LIKE '%cole-phone') || ' ' ||
    (SELECT gone_count || '/' || ok_count FROM push_send WHERE processed_at IS NOT NULL ORDER BY push_send_id DESC LIMIT 1),
    '0 true 1/1');
SELECT pg_temp.expect('the log never holds message text',
    (SELECT count(*) FROM information_schema.columns WHERE table_name = 'push_send' AND column_name IN ('body', 'payload', 'notifications')), 0::bigint);
SET ROLE authenticated;
SELECT pg_temp.as_rider(:D);
SELECT fn_push_subscribe('https://web.push.apple.com/cole-phone', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg', 'iPhone · Safari');
SELECT pg_temp.expect('a phone signed in as someone else now notifies the new account only',
    (SELECT count(*) FROM fn_push_devices()), 1::bigint);
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('…and the old account no longer has it', (SELECT count(*) FROM fn_push_devices()), 0::bigint);
SELECT pg_temp.as_rider(:D);
SELECT fn_push_subscribe('https://fcm.googleapis.com/fcm/send/dre-' || n, 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg') FROM generate_series(1, 11) n;
SELECT pg_temp.expect('at most 10 devices per rider', (SELECT count(*) FROM fn_push_devices()), 10::bigint);
SELECT fn_push_unsubscribe((SELECT endpoint FROM fn_push_devices() ORDER BY endpoint LIMIT 1));
SELECT fn_push_remove_device((SELECT push_subscription_id FROM fn_push_devices() ORDER BY endpoint LIMIT 1));
SELECT pg_temp.expect('turning a device off removes it', (SELECT count(*) FROM fn_push_devices()), 8::bigint);
RESET ROLE;
CREATE TEMP TABLE dre_device AS SELECT push_subscription_id FROM push_subscription
    WHERE rider_id = (SELECT rider_id FROM ids WHERE handle = 'dre_stoppies') LIMIT 1;
GRANT SELECT ON dre_device TO authenticated;
SET ROLE authenticated;
SELECT pg_temp.as_rider(:C);
SELECT fn_push_remove_device((SELECT push_subscription_id FROM dre_device));
SELECT pg_temp.as_rider(:D);
SELECT pg_temp.expect('nobody can remove someone else''s device', (SELECT count(*) FROM fn_push_devices()), 8::bigint);
SELECT pg_temp.expect_error('the tables are only reachable through the functions', 'SELECT count(*) FROM push_subscription', 'permission denied');

-- =============================================================================
-- 39. FINDING CREWS (038): search, friends who ride with them, and alerts for joining
-- =============================================================================
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('crew search matches part of a name',
    (SELECT string_agg(name, ',') FROM fn_search_orgs('stunt')), 'Kzoo Stunt Crew');
SELECT pg_temp.expect('…the @slug',
    (SELECT string_agg(name, ',') FROM fn_search_orgs('@kzoo-stunt')), 'Kzoo Stunt Crew');
SELECT pg_temp.expect('…and can be narrowed to one kind (Kzoo is a club)',
    (SELECT count(*) FROM fn_search_orgs('kzoo', 'crew')) || ' ' || (SELECT count(*) FROM fn_search_orgs('kzoo', 'club')), '0 1');
SELECT pg_temp.expect('one letter isn''t a search; nothing typed lists what''s around',
    (SELECT count(*) FROM fn_search_orgs('k')) || ' ' || (SELECT count(*) > 0 FROM fn_search_orgs('')), '0 true');
SELECT pg_temp.expect('closed crews never show up', (SELECT count(*) FROM fn_search_orgs('temp')), 0::bigint);
SELECT pg_temp.expect('a crew you left shows how you stand with it and how to get back in',
    (SELECT my_status || ' / ' || join_policy || ' / ' || member_count FROM fn_search_orgs('kzoo')), 'left / request / 3');
RESET ROLE;
UPDATE org SET is_listed = false WHERE slug = 'gus-crew';
SET ROLE authenticated;
SELECT pg_temp.expect('an unlisted crew is hidden from search…', (SELECT count(*) FROM fn_search_orgs('gus')), 0::bigint);
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('…except from its own members', (SELECT count(*) FROM fn_search_orgs('gus')), 1::bigint);
RESET ROLE;
UPDATE org SET is_listed = true WHERE slug = 'gus-crew';
SET ROLE authenticated;

-- Friends who ride with a crew: only friends who show that crew on their profile.
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('a crew shows how many of your friends ride with it',
    (SELECT friends_in FROM fn_search_orgs('kzoo')), 1);
SELECT pg_temp.as_rider(:A);
SELECT fn_show_crew_on_profile((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'), false);
SELECT pg_temp.as_rider(:G);
SELECT pg_temp.expect('…not counting friends who keep that crew off their profile',
    (SELECT friends_in FROM fn_search_orgs('kzoo')), 0);
SELECT pg_temp.as_rider(:A);
SELECT fn_show_crew_on_profile((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'), true);

-- Asking to join alerts the admins; approval alerts the rider and clears the admins' alert.
SELECT pg_temp.as_rider(:C);
SELECT FROM fn_join_org((SELECT org_id FROM fn_search_orgs('kzoo')));
SELECT pg_temp.expect('asking to join shows as requested', (SELECT my_status FROM fn_search_orgs('kzoo')), 'requested');
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('the crew''s owner gets an alert naming who asked',
    (SELECT payload ->> 'handle' || ' → ' || (payload ->> 'name') FROM notification WHERE kind = 'org_join_request'), 'cole.12oclock → Kzoo Stunt Crew');
SELECT pg_temp.as_rider(:B);
SELECT pg_temp.expect('…members who aren''t admins don''t', (SELECT count(*) FROM notification WHERE kind = 'org_join_request'), 0::bigint);
SELECT pg_temp.as_rider(:A);
SELECT fn_review_join_request((SELECT org_id FROM org WHERE slug = 'kzoo-stunt'), (SELECT rider_id FROM ids WHERE handle = 'cole.12oclock'), true);
SELECT pg_temp.expect('handling the request clears the admin''s alert', (SELECT count(*) FROM notification WHERE kind = 'org_join_request'), 0::bigint);
SELECT pg_temp.as_rider(:C);
SELECT pg_temp.expect('approved: the rider is told, and is a member',
    (SELECT payload ->> 'name' FROM notification WHERE kind = 'org_join_approved' ORDER BY created_at DESC LIMIT 1) || ' / ' || (SELECT my_status FROM fn_search_orgs('kzoo')),
    'Kzoo Stunt Crew / active');

-- Invites alert the rider; joining clears it.
SELECT pg_temp.as_rider(:G);
SELECT FROM fn_invite_to_org((SELECT org_id FROM org WHERE slug = 'gus-crew'), (SELECT rider_id FROM ids WHERE handle = 'ace_wheelies'));
SELECT pg_temp.as_rider(:A);
SELECT pg_temp.expect('an invite reaches the rider as an alert', (SELECT payload ->> 'slug' FROM notification WHERE kind = 'org_invite'), 'gus-crew');
SELECT FROM fn_join_org((SELECT org_id FROM org WHERE slug = 'gus-crew'));
SELECT pg_temp.expect('…and joining clears it', (SELECT count(*) FROM notification WHERE kind = 'org_invite'), 0::bigint);

-- A crew that banned you doesn't show up.
RESET ROLE;
UPDATE org_member SET status = 'banned'
WHERE org_id = (SELECT org_id FROM org WHERE slug = 'kzoo-stunt') AND rider_id = (SELECT rider_id FROM ids WHERE handle = 'jay_new');
SET ROLE authenticated;
SELECT pg_temp.as_rider(:J);
SELECT pg_temp.expect('a crew that banned you doesn''t show up in search', (SELECT count(*) FROM fn_search_orgs('kzoo')), 0::bigint);
RESET ROLE;
UPDATE org_member SET status = 'active'
WHERE org_id = (SELECT org_id FROM org WHERE slug = 'kzoo-stunt') AND rider_id = (SELECT rider_id FROM ids WHERE handle = 'jay_new');
SET ROLE authenticated;

-- =============================================================================
-- 15. LEDGER INTEGRITY (run last: it deliberately breaks the chain)
-- =============================================================================
SELECT pg_temp.expect('ledger chain verifies', (SELECT ok FROM fn_pbs_verify_ledger()), true);
SELECT pg_temp.expect('ledger head is published', (SELECT length(entry_hash) FROM fn_pbs_ledger_head()), 64);
RESET ROLE;
SELECT pg_temp.expect_error('awards are append-only, even for the database owner',
    'DELETE FROM pbs.award', 'append-only');
SELECT pg_temp.expect_error('ledger is append-only', 'UPDATE pbs.ledger SET payload = ''{}''', 'append-only');
ALTER TABLE pbs.ledger DISABLE TRIGGER tr_ledger_append_only;          -- simulate someone with full access tampering
UPDATE pbs.ledger SET payload = payload || '{"display_name": "Someone Else"}' WHERE seq = 10;
ALTER TABLE pbs.ledger ENABLE TRIGGER tr_ledger_append_only;
SELECT pg_temp.expect('tampering is detected at the exact entry',
    (SELECT ok::text || ':' || first_bad_seq FROM fn_pbs_verify_ledger()), 'false:10');

\echo 'ALL SCENARIO CHECKS PASSED'
