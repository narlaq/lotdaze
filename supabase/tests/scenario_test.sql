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
INSERT INTO spot (owner_rider_id, name, address) VALUES (fn_me(), 'Old Kmart lot', '123 Westnedge Ave');
INSERT INTO spot_permission (spot_id, permission_type, granted_by_name, granted_by_contact, granted_on, expires_on,
                             scope_notes, recorded_by)
SELECT spot_id, 'owner_written', 'Dave (property manager)', '269-555-0100', current_date - 1, current_date + 365,
       'Sundays 10-4, gone by dark', fn_me()
FROM spot WHERE name = 'Old Kmart lot';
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
SELECT pg_temp.expect('catalog is public', (SELECT count(*) FROM fn_pbs_catalog()), 2::bigint);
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
    fn_pbs_stamp((SELECT award_id FROM awards WHERE accomplishment_code = 'FIRST_LOT_DAY'), 'pbs-0001'), 'PBS-0001');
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
SELECT pg_temp.expect('new riders are not findable in search by default',
    (SELECT findable FROM vw_me), false);
SELECT pg_temp.expect('exact handle always finds a rider',
    (SELECT relation FROM fn_find_rider('@Ace_Wheelies')), 'none');
SELECT pg_temp.expect('search skips riders who haven''t opted in',
    (SELECT count(*) FROM fn_search_riders('ace')), 0::bigint);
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
SELECT pg_temp.expect('opted-in riders show up in search',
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
