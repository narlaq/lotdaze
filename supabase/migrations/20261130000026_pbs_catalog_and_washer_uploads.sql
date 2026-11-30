-- =============================================================================
-- 026_pbs_catalog_and_washer_uploads.sql — the real Proper BoltStack list, and washer photo uploads.
--
--   * Imports the list from the Proper BoltStack site (data/accomplishments.json, 2026-11-30):
--     7 vibes with their colors and 100 numbered accomplishments. The database is the source of
--     truth from here on (docs/pbs-catalog.md says how to change it). Codes are N001–N100; the list
--     number is permanent. A title written "Name: what to do" is split into name and description;
--     the proof text becomes evidence_guidance. Re-running is safe (upsert by code).
--   * pbs.accomplishment.is_capstone: the last, hardest one in each vibe. Returned by the catalog,
--     stack and washer functions; fn_pbs_upsert_accomplishment takes p_capstone.
--   * Washer photos upload through the LotDaze Worker into Cloudflare R2 (apps/web/worker). The Worker
--     asks fn_pbs_washer_photo_rights first, stores the file, then records it with
--     fn_pbs_set_washer_photo — both run as the signed-in rider, so the database decides who may.
-- =============================================================================
SET search_path = public, private, extensions;

ALTER TABLE pbs.accomplishment ADD COLUMN is_capstone BOOLEAN NOT NULL DEFAULT FALSE;

-- The list's guard rails hold however a change is made (app, SQL Editor, migration):
-- a number, once set, never changes (so it's never reused), and vibes and accomplishments are retired,
-- never deleted (someone may hold that washer).
CREATE OR REPLACE FUNCTION pbs.fn_tr_number_permanent()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.number IS NOT NULL
        AND NEW.number IS DISTINCT FROM OLD.number
    THEN
        RAISE EXCEPTION 'List numbers are permanent (% is #%)', OLD.code, OLD.number;
    END IF;
    RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION pbs.fn_tr_number_permanent() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER tr_number_permanent BEFORE UPDATE OF number ON pbs.accomplishment
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_tr_number_permanent();
CREATE TRIGGER tr_no_delete BEFORE DELETE ON pbs.accomplishment
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();
CREATE TRIGGER tr_no_delete BEFORE DELETE ON pbs.vibe
    FOR EACH ROW EXECUTE FUNCTION pbs.fn_append_only();

-- -----------------------------------------------------------------------------
-- The list
-- -----------------------------------------------------------------------------
INSERT INTO pbs.vibe
(
    code
    , name
    , description
    , sort_order
    , color
)
VALUES
    ('ROOTS', 'Roots', 'Orange. The roots we all share, where we all begin.', 10, '#e8742c'),
    ('STUNTS', 'Stunts', 'Red. These only get stamped in person, at a lot day or a closed venue.', 20, '#d62a2a'),
    ('SEAT_TIME', 'Seat Time', 'Blue. Miles or hours both count. An hour of riding counts as 30 miles, and you can mix the two on the running totals. If you''re just sitting there, people will know.', 30, '#2f6fd6'),
    ('COMMUNITY', 'Community', 'Green. Community is the point of all of this. We need each other.', 40, '#2e9b4e'),
    ('GRIT', 'Grit', 'Black. For weather, a stamper sees you at the meetup and confirms your claims.', 50, '#1c1c1c'),
    ('WRENCH', 'Wrench', 'Gold. Someone has to watch you do the work, or knowingly confirm work you''ve done.', 60, '#c9a227'),
    ('DEGENERATE', 'Friendly Degenerate', 'Purple. You can''t put yourself in for these. Somebody who saw it has to rat you out.', 70, '#7b3fbf')
ON CONFLICT (code) DO UPDATE
SET
    name = EXCLUDED.name
    , description = EXCLUDED.description
    , sort_order = EXCLUDED.sort_order
    , color = EXCLUDED.color;

INSERT INTO pbs.accomplishment
(
    number
    , code
    , vibe_id
    , name
    , description
    , evidence_guidance
    , is_capstone
    , status
    , kind
    , sort_order
)
SELECT
    list.number
    , list.code
    , vibe.vibe_id
    , list.name
    , list.description
    , list.evidence_guidance
    , list.is_capstone
    , list.status
    , 'core'
    , list.number
FROM
(
    VALUES
        (1, 'N001', 'ROOTS', 'The Sprout', 'Show up to your first lot day or group ride', 'Whoever brought you', FALSE, 'active'),
        (2, 'N002', 'ROOTS', 'Get your motorcycle endorsement, through a rider course or the state test', NULL, 'Course card or license shown to a witness (nothing recorded)', FALSE, 'active'),
        (3, 'N003', 'ROOTS', 'Pick up a dropped bike the right way', 'Back to the bike, legs do the lifting', 'Witnessed at a lot day', FALSE, 'active'),
        (4, 'N004', 'ROOTS', 'Walk a witness through a full pre-ride check (T-CLOCS) on your bike', NULL, 'Witnessed', FALSE, 'active'),
        (5, 'N005', 'ROOTS', 'Full-lock U-turn inside two parking spaces, no foot down', NULL, 'Witnessed at a lot day', FALSE, 'active'),
        (6, 'N006', 'ROOTS', 'Emergency stop from 30 mph to a cone mark', NULL, 'Witnessed at a lot day', FALSE, 'active'),
        (7, 'N007', 'ROOTS', 'Three clean figure-eights in the lot, no foot down', NULL, 'Witnessed at a lot day', FALSE, 'active'),
        (8, 'N008', 'ROOTS', 'Finish a group ride in formation, start to finish', NULL, 'Ride leader', FALSE, 'active'),
        (9, 'N009', 'ROOTS', 'Demonstrate the standard group-riding hand signals', NULL, 'Ride leader', FALSE, 'active'),
        (10, 'N010', 'ROOTS', 'Ride 100 miles in one day with the crew', NULL, 'Ride leader or GPS log', TRUE, 'active'),
        (11, 'N011', 'STUNTS', 'First wheelie, front wheel clearly off the ground', NULL, 'Witnessed', FALSE, 'active'),
        (12, 'N012', 'STUNTS', 'Clutch-up wheelies, still chasing', NULL, 'Witnessed', FALSE, 'active'),
        (13, 'N013', 'STUNTS', '12 o''clock, balance point held 3 seconds', NULL, 'Witnessed, counted out loud', FALSE, 'active'),
        (14, 'N014', 'STUNTS', 'Seated wheelie held 100 ft', NULL, 'Witnessed', FALSE, 'active'),
        (15, 'N015', 'STUNTS', 'Seated wheelie held 300 ft', NULL, 'Witnessed', FALSE, 'active'),
        (16, 'N016', 'STUNTS', 'Wheelie through a gear change', NULL, 'Witnessed', FALSE, 'active'),
        (17, 'N017', 'STUNTS', 'Standing / Staggered wheelie', NULL, 'Witnessed', FALSE, 'active'),
        (18, 'N018', 'STUNTS', 'Tail scrape', 'Deep wheelie to the scrape plate, on purpose', 'Witnessed, fresh scrape marks', FALSE, 'active'),
        (19, 'N019', 'STUNTS', 'Circle wheelie, full 360', NULL, 'Witnessed', FALSE, 'active'),
        (20, 'N020', 'STUNTS', 'Stoppie', NULL, 'Witnessed', FALSE, 'active'),
        (21, 'N021', 'STUNTS', 'DO A BURNOUT', NULL, 'Witnessed', FALSE, 'active'),
        (22, 'N022', 'STUNTS', 'Tandem Wheelie', NULL, 'Witnessed', FALSE, 'active'),
        (23, 'N023', 'STUNTS', 'Highchair', NULL, 'Witnessed', FALSE, 'active'),
        (24, 'N024', 'STUNTS', 'One-hander', 'One hand off during a wheelie', 'Witnessed', FALSE, 'active'),
        (25, 'N025', 'STUNTS', 'No-hander', 'Both hands off during a wheelie', 'Witnessed', FALSE, 'active'),
        (26, 'N026', 'STUNTS', 'Drift / Donut / Rolling Burnout', NULL, 'Witnessed', FALSE, 'active'),
        (27, 'N027', 'STUNTS', 'Seat Stander / Surfing / Christ', NULL, 'Witnessed', FALSE, 'active'),
        (28, 'N028', 'STUNTS', 'Land the same trick clean three times in a row', NULL, 'Witnessed', FALSE, 'active'),
        (29, 'N029', 'STUNTS', 'Teach someone their first wheelie', NULL, 'Witnessed, and the student''s #11 stamped the same day', FALSE, 'active'),
        (30, 'N030', 'STUNTS', 'Ride in an organized stunt show or exhibition', NULL, 'Event lineup or organizer', TRUE, 'active'),
        (31, 'N031', 'SEAT_TIME', '1,000 miles or 30 hours of seat time since your Sprout', NULL, 'Odometer photos, GPS logs, or hours a stamper can vouch for', FALSE, 'active'),
        (32, 'N032', 'SEAT_TIME', '5,000 miles or 150 hours', NULL, 'Odometer photos, GPS logs, or hours a stamper can vouch for', FALSE, 'active'),
        (33, 'N033', 'SEAT_TIME', '10,000 miles or 300 hours', NULL, 'Odometer photos, GPS logs, or hours a stamper can vouch for', FALSE, 'active'),
        (34, 'N034', 'SEAT_TIME', '25,000 miles or 750 hours', NULL, 'Odometer photos, GPS logs, or hours a stamper can vouch for', FALSE, 'active'),
        (35, 'N035', 'SEAT_TIME', '50,000 miles or 1,500 hours', NULL, 'Odometer photos, GPS logs, or hours a stamper can vouch for', FALSE, 'active'),
        (36, 'N036', 'SEAT_TIME', '300-mile day, or 5 hours of riding in one day', NULL, 'GPS log, or a stamper who was there', FALSE, 'active'),
        (37, 'N037', 'SEAT_TIME', '500-mile day, or 8 hours of riding in one day', NULL, 'GPS log, or a stamper who was there', FALSE, 'active'),
        (38, 'N038', 'SEAT_TIME', '1,000 miles in 24 hours (SaddleSore-style)', NULL, 'GPS log plus timestamped gas receipts', FALSE, 'active'),
        (39, 'N039', 'SEAT_TIME', 'Another state and back in one day', NULL, 'GPS log', FALSE, 'active'),
        (40, 'N040', 'SEAT_TIME', 'Four states in one day', NULL, 'GPS log', FALSE, 'active'),
        (41, 'N041', 'SEAT_TIME', 'Lake Michigan Circle Tour, or your region''s big loop', NULL, 'GPS log', FALSE, 'active'),
        (42, 'N042', 'SEAT_TIME', 'Cross the Mackinac Bridge on two wheels', NULL, 'GPS log or photo with the bike on the bridge approach', FALSE, 'active'),
        (43, 'N043', 'SEAT_TIME', 'Ride to a lot day or meet in another state', NULL, 'Host crew confirms', FALSE, 'active'),
        (44, 'N044', 'SEAT_TIME', '100,000 miles or 3,000 hours on one bike', NULL, 'Odometer checked by a stamper in person, or hours a stamper can vouch for', TRUE, 'active'),
        (45, 'N045', 'COMMUNITY', 'Group ride with 25+ riders', NULL, 'Ride leader', FALSE, 'active'),
        (46, 'N046', 'COMMUNITY', 'Ride out with 100+ riders', NULL, 'Organizer', FALSE, 'active'),
        (47, 'N047', 'COMMUNITY', 'Lead a ride out', NULL, 'Sweep rider', FALSE, 'active'),
        (48, 'N048', 'COMMUNITY', 'Sweep / Plug / Cork for a ride out', NULL, 'Ride leader', FALSE, 'active'),
        (49, 'N049', 'COMMUNITY', 'Organize a lot day', NULL, 'Witnessed', FALSE, 'active'),
        (50, 'N050', 'COMMUNITY', 'Organize a lot day that draws 50+ riders', NULL, 'Witnessed head count', FALSE, 'active'),
        (51, 'N051', 'COMMUNITY', 'Stop to help a stranded rider', NULL, 'The rider you helped, or your riding partner', FALSE, 'active'),
        (52, 'N052', 'COMMUNITY', 'Ride out with a crew in another city', NULL, 'Host crew confirms', FALSE, 'active'),
        (53, 'N053', 'COMMUNITY', 'Charity or memorial ride', NULL, 'Event roster or organizer', FALSE, 'active'),
        (54, 'N054', 'COMMUNITY', 'Bring a rider from another crew into the BoltStack', NULL, 'Their Sprout carries your initials', FALSE, 'active'),
        (55, 'N055', 'COMMUNITY', 'Stamp 10 washers for other riders', NULL, 'Your initials on 10 stacks', FALSE, 'active'),
        (56, 'N056', 'COMMUNITY', 'Volunteer at a ride event (road guard, registration, setup)', NULL, 'Organizer', FALSE, 'active'),
        (57, 'N057', 'COMMUNITY', 'Host a wrench day where 3+ bikes get worked on', NULL, 'Witnessed', FALSE, 'active'),
        (58, 'N058', 'COMMUNITY', 'Finish a first-aid or Stop the Bleed course', NULL, 'Course card shown to a witness', FALSE, 'active'),
        (59, 'N059', 'COMMUNITY', 'Run a skills clinic', 'Set out cones and coach Roots drills', 'Witnessed', FALSE, 'active'),
        (60, 'N060', 'COMMUNITY', 'Bring a new rider through their first group ride', NULL, 'Their Sprout carries your initials', TRUE, 'active'),
        (61, 'N061', 'GRIT', 'A full ride of 30+ miles in rain', NULL, 'Witness, video, weather record', FALSE, 'active'),
        (62, 'N062', 'GRIT', 'Ride below 40°F', NULL, 'Witness, video, weather record', FALSE, 'active'),
        (63, 'N063', 'GRIT', 'Commute on the bike every workday for a month', NULL, 'Pictures or something with a timestamp from each day', FALSE, 'active'),
        (64, 'N064', 'GRIT', 'Two hours of riding in 95°F+', NULL, 'Witness, video, weather record', FALSE, 'active'),
        (65, 'N065', 'GRIT', '100 miles at night in one ride', NULL, 'GPS log', FALSE, 'active'),
        (66, 'N066', 'GRIT', '20+ miles of gravel or dirt', NULL, 'Video, GPS route', FALSE, 'active'),
        (67, 'N067', 'GRIT', '50+ miles with gusts over 25 mph', NULL, 'GPS route, weather record', FALSE, 'active'),
        (68, 'N068', 'GRIT', 'Moto-camp', 'Ride out, sleep next to the bike, ride home', 'GPS route and a photo of camp with the bike', FALSE, 'active'),
        (69, 'N069', 'GRIT', '300 miles in one day on a stunt-built bike', NULL, 'GPS route, and the bike seen by a witness', FALSE, 'active'),
        (70, 'N070', 'GRIT', 'Ride on New Year''s Day', NULL, 'Witnessed', FALSE, 'active'),
        (71, 'N071', 'GRIT', 'Show up to a rained-on lot day and ride anyway', NULL, 'Witnessed', FALSE, 'active'),
        (72, 'N072', 'GRIT', 'Ride in every month of a calendar year', NULL, 'GPS route or witnesses, one per month', TRUE, 'active'),
        (73, 'N073', 'WRENCH', 'Oil and filter change', NULL, 'Witnessed', FALSE, 'active'),
        (74, 'N074', 'WRENCH', 'Clean, lube and adjust the chain to spec', NULL, 'Witnessed', FALSE, 'active'),
        (75, 'N075', 'WRENCH', 'Chain and sprocket swap', NULL, 'Witnessed', FALSE, 'active'),
        (76, 'N076', 'WRENCH', 'Change a tire', NULL, 'Witnessed', FALSE, 'active'),
        (77, 'N077', 'WRENCH', 'Swap brake pads', NULL, 'Witnessed', FALSE, 'active'),
        (78, 'N078', 'WRENCH', 'Bleed the brakes', NULL, 'Witnessed', FALSE, 'active'),
        (79, 'N079', 'WRENCH', 'Replace a clutch or throttle cable', NULL, 'Witnessed', FALSE, 'active'),
        (80, 'N080', 'WRENCH', 'Install a crash cage or subcage', NULL, 'Witnessed', FALSE, 'active'),
        (81, 'N081', 'WRENCH', 'Check valve clearances', NULL, 'Witnessed', FALSE, 'active'),
        (82, 'N082', 'WRENCH', 'Track down an electrical fault with a multimeter', NULL, 'Witnessed', FALSE, 'active'),
        (83, 'N083', 'WRENCH', 'Install stunt controls', 'A hand brake or a 12 o''clock bar', 'Witnessed', FALSE, 'active'),
        (84, 'N084', 'WRENCH', 'A roadside fix that gets you home', NULL, 'Riding partner', FALSE, 'active'),
        (85, 'N085', 'WRENCH', 'Fix someone else''s bike at a meet', NULL, 'The owner, plus a witness', FALSE, 'active'),
        (86, 'N086', 'WRENCH', 'Bring a dead bike back to riding', NULL, 'Witnessed before and after, including the first ride', TRUE, 'active'),
        (87, 'N087', 'DEGENERATE', 'Got kill-switched at a red light by your own crew', NULL, 'Witnessed', FALSE, 'active'),
        (88, 'N088', 'DEGENERATE', 'Dropped it at 0 mph with an audience', NULL, 'Witnessed', FALSE, 'active'),
        (89, 'N089', 'DEGENERATE', 'Revved at a green light in neutral while people watched', NULL, 'Witnessed', FALSE, 'active'),
        (90, 'N090', 'DEGENERATE', 'Couldn''t figure out why it wouldn''t start, and the kill switch was off', NULL, 'Witnessed', FALSE, 'active'),
        (91, 'N091', 'DEGENERATE', 'First crash you walked away from', NULL, 'Witnessed', FALSE, 'active'),
        (92, 'N092', 'DEGENERATE', 'The discovery that the exhaust is indeed HOT', NULL, 'Witnessed, and the mark shown', FALSE, 'active'),
        (93, 'N093', 'DEGENERATE', 'A zip-tie repair that held for 500+ miles', NULL, 'Witness saw the zip tie, then the odometer', FALSE, 'active'),
        (94, 'N094', 'DEGENERATE', 'Rode home on a repair that was mostly duct tape and zip ties', NULL, 'Witnessed', FALSE, 'active'),
        (95, 'N095', 'DEGENERATE', 'Ran out of gas and pushed it to the station', NULL, 'Riding partner', FALSE, 'active'),
        (96, 'N096', 'DEGENERATE', 'Rolled 20+ deep into a gas station and left it cleaner than you found it', NULL, 'Witnessed', FALSE, 'active'),
        (97, 'N097', 'DEGENERATE', 'Topped off a friends tank, sharing gas', NULL, 'Sweep rider', FALSE, 'active'),
        (98, 'N098', 'DEGENERATE', 'Lost a part on the highway and never found it', NULL, 'Riding partner', FALSE, 'active'),
        (99, 'N099', 'DEGENERATE', 'Came to a lot day "just to watch" and stayed six hours', NULL, 'Witnessed', FALSE, 'active'),
        (100, 'N100', 'DEGENERATE', 'Fixed or picked up someone else''s wrecked or broken bike. Being there when they call you.', NULL, 'Witnessed', TRUE, 'active')
) list (number, code, vibe_code, name, description, evidence_guidance, is_capstone, status)
    INNER JOIN pbs.vibe ON vibe.code = list.vibe_code
ON CONFLICT (code) DO UPDATE
SET
    number = EXCLUDED.number
    , vibe_id = EXCLUDED.vibe_id
    , name = EXCLUDED.name
    , description = EXCLUDED.description
    , evidence_guidance = EXCLUDED.evidence_guidance
    , is_capstone = EXCLUDED.is_capstone
    , status = EXCLUDED.status
    , sort_order = EXCLUDED.sort_order
    , updated_at = NOW();

DO $$
BEGIN
    IF
    (
        SELECT COUNT(*)
        FROM pbs.accomplishment
        WHERE number BETWEEN 1 AND 100
    ) <> 100
    THEN
        RAISE EXCEPTION 'expected the 100 numbered accomplishments';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- Admin upsert takes the capstone flag
-- -----------------------------------------------------------------------------
DROP FUNCTION public.fn_pbs_upsert_accomplishment(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, DATE, DATE, SMALLINT, TEXT, SMALLINT, TEXT, SMALLINT);
CREATE OR REPLACE FUNCTION public.fn_pbs_upsert_accomplishment
(
    p_code TEXT
    , p_vibe_code TEXT
    , p_name TEXT
    , p_description TEXT DEFAULT NULL
    , p_kind TEXT DEFAULT 'core'
    , p_season_label TEXT DEFAULT NULL
    , p_available_from DATE DEFAULT NULL
    , p_available_until DATE DEFAULT NULL
    , p_min_witnesses SMALLINT DEFAULT NULL
    , p_evidence_guidance TEXT DEFAULT 'Eye witness or video'
    , p_sort SMALLINT DEFAULT 100
    , p_status TEXT DEFAULT 'active'
    , p_number SMALLINT DEFAULT NULL
    , p_capstone BOOLEAN DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    v_vibe SMALLINT;
BEGIN
    IF NOT pbs.fn_has_role(fn_require_me(), 'pbs_admin') THEN
        RAISE EXCEPTION 'PBS admins only' USING ERRCODE = '42501';
    END IF;
    SELECT vibe_id
    INTO v_vibe
    FROM pbs.vibe
    WHERE code = UPPER(p_vibe_code);
    IF v_vibe IS NULL THEN
        RAISE EXCEPTION 'Unknown vibe %', p_vibe_code;
    END IF;
    -- List numbers are permanent: set once, never changed or reused.
    IF p_number IS NOT NULL
        AND EXISTS
        (
            SELECT 1
            FROM pbs.accomplishment
            WHERE
                code = UPPER(p_code)
                AND number IS NOT NULL
                AND number <> p_number
        )
    THEN
        RAISE EXCEPTION 'List numbers are permanent (% already has one)', UPPER(p_code);
    END IF;
    INSERT INTO pbs.accomplishment
    (
        code
        , vibe_id
        , name
        , description
        , kind
        , season_label
        , available_from
        , available_until
        , min_witnesses
        , evidence_guidance
        , sort_order
        , status
        , number
        , is_capstone
    )
    VALUES
    (
        UPPER(p_code)
        , v_vibe
        , p_name
        , p_description
        , p_kind
        , p_season_label
        , p_available_from
        , p_available_until
        , p_min_witnesses
        , p_evidence_guidance
        , p_sort
        , p_status
        , p_number
        , COALESCE ( p_capstone, FALSE )
    )
    ON CONFLICT (code) DO UPDATE
    SET
        vibe_id = EXCLUDED.vibe_id
        , name = EXCLUDED.name
        , description = EXCLUDED.description
        , kind = EXCLUDED.kind
        , season_label = EXCLUDED.season_label
        , available_from = EXCLUDED.available_from
        , available_until = EXCLUDED.available_until
        , min_witnesses = EXCLUDED.min_witnesses
        , evidence_guidance = EXCLUDED.evidence_guidance
        , sort_order = EXCLUDED.sort_order
        , status = EXCLUDED.status
        , number = COALESCE ( accomplishment.number, EXCLUDED.number )
        , is_capstone = COALESCE ( p_capstone, accomplishment.is_capstone )
        , updated_at = NOW();
END $$;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_upsert_accomplishment(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, DATE, DATE, SMALLINT, TEXT, SMALLINT, TEXT, SMALLINT, BOOLEAN)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_pbs_upsert_accomplishment(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, DATE, DATE, SMALLINT, TEXT, SMALLINT, TEXT, SMALLINT, BOOLEAN)
TO authenticated;

-- -----------------------------------------------------------------------------
-- Reads: capstone on the status view, catalog, stack and washer page
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW pbs.vw_award_status AS
SELECT
    award.award_id
    , award.holder_id
    , holder.public_code AS holder_code
    , holder.display_name AS holder_name
    , accomplishment.code AS accomplishment_code
    , accomplishment.name AS accomplishment
    , vibe.code AS vibe_code
    , vibe.name AS vibe
    , accomplishment.kind
    , accomplishment.season_label
    , award.performed_at
    , award.event_id
    , award.area
    , award.evidence_kind
    ,
    (
        SELECT COUNT(*)
        FROM pbs.award_witness
        WHERE award_witness.award_id = award.award_id
    ) AS witness_count
    , COALESCE ( accomplishment.min_witnesses, CAST ( pbs.fn_setting('default_min_witnesses') #>> '{}' AS SMALLINT ) ) AS witnesses_required
    , proper.serial
    , proper.stamped_at
    , proper.stamper_id
    , void.voided_at
    , CASE
        WHEN void.award_id IS NOT NULL THEN 'voided'
        WHEN proper.award_id IS NOT NULL THEN 'proper'
        WHEN
        (
            SELECT COUNT(*)
            FROM pbs.award_witness
            WHERE award_witness.award_id = award.award_id
        ) >= COALESCE ( accomplishment.min_witnesses, CAST ( pbs.fn_setting('default_min_witnesses') #>> '{}' AS SMALLINT ) )
            THEN 'witnessed'
        ELSE 'logged'
      END AS stage
    , accomplishment.number AS accomplishment_number
    , vibe.color AS vibe_color
    , accomplishment.description AS accomplishment_description
    , accomplishment.evidence_guidance
    , proper.material
    , accomplishment.is_capstone
FROM
    pbs.award
    INNER JOIN pbs.holder ON holder.holder_id = award.holder_id
    INNER JOIN pbs.accomplishment ON accomplishment.accomplishment_id = award.accomplishment_id
    INNER JOIN pbs.vibe ON vibe.vibe_id = accomplishment.vibe_id
    LEFT JOIN pbs.proper ON proper.award_id = award.award_id
    LEFT JOIN pbs.void ON void.award_id = award.award_id;
REVOKE ALL ON pbs.vw_award_status FROM PUBLIC, anon, authenticated;

DROP FUNCTION public.fn_pbs_catalog();
CREATE OR REPLACE FUNCTION public.fn_pbs_catalog()
RETURNS TABLE
(
    vibe_code TEXT
    , vibe TEXT
    , code TEXT
    , name TEXT
    , description TEXT
    , kind TEXT
    , season_label TEXT
    , available_from DATE
    , available_until DATE
    , evidence_guidance TEXT
    , number SMALLINT
    , vibe_color TEXT
    , vibe_description TEXT
    , is_capstone BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        vibe.code
        , vibe.name
        , accomplishment.code
        , accomplishment.name
        , accomplishment.description
        , accomplishment.kind
        , accomplishment.season_label
        , accomplishment.available_from
        , accomplishment.available_until
        , accomplishment.evidence_guidance
        , accomplishment.number
        , vibe.color
        , vibe.description
        , accomplishment.is_capstone
    FROM
        pbs.accomplishment
        INNER JOIN pbs.vibe ON vibe.vibe_id = accomplishment.vibe_id
    WHERE accomplishment.status = 'active'
    ORDER BY
        vibe.sort_order
        , accomplishment.sort_order
        , accomplishment.code;
$$;

DROP FUNCTION public.fn_pbs_holder_stack(TEXT);
CREATE OR REPLACE FUNCTION public.fn_pbs_holder_stack
(
    p_holder_code TEXT
)
RETURNS TABLE
(
    holder_name TEXT
    , accomplishment_code TEXT
    , accomplishment TEXT
    , vibe TEXT
    , serial TEXT
    , stamped_at TIMESTAMPTZ
    , accomplishment_number SMALLINT
    , accomplishment_description TEXT
    , evidence_guidance TEXT
    , vibe_code TEXT
    , vibe_color TEXT
    , performed_at TIMESTAMPTZ
    , area TEXT
    , witness_count BIGINT
    , photo_path TEXT
    , is_capstone BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        award_status.holder_name
        , award_status.accomplishment_code
        , award_status.accomplishment
        , award_status.vibe
        , award_status.serial
        , award_status.stamped_at
        , award_status.accomplishment_number
        , award_status.accomplishment_description
        , award_status.evidence_guidance
        , award_status.vibe_code
        , award_status.vibe_color
        , award_status.performed_at
        , award_status.area
        , award_status.witness_count
        , COALESCE
          (
              (SELECT storage_path FROM pbs.fn_washer_photo(award_status.serial, 'stamped'))
              , (SELECT storage_path FROM pbs.fn_washer_photo(award_status.serial, 'engraved'))
          ) AS photo_path
        , award_status.is_capstone
    FROM pbs.vw_award_status award_status
    WHERE
        award_status.holder_code = UPPER(BTRIM(p_holder_code))
        AND award_status.stage = 'proper'
    ORDER BY
        award_status.stamped_at;
$$;

DROP FUNCTION public.fn_pbs_washer(TEXT);
CREATE OR REPLACE FUNCTION public.fn_pbs_washer
(
    p_serial TEXT
)
RETURNS TABLE
(
    serial TEXT
    , status TEXT
    , accomplishment_number SMALLINT
    , accomplishment_code TEXT
    , accomplishment TEXT
    , accomplishment_description TEXT
    , evidence_guidance TEXT
    , vibe_code TEXT
    , vibe TEXT
    , vibe_color TEXT
    , holder_code TEXT
    , holder_name TEXT
    , performed_at TIMESTAMPTZ
    , area TEXT
    , witness_count BIGINT
    , material TEXT
    , stamped_at TIMESTAMPTZ
    , voided_at TIMESTAMPTZ
    , engraved_photo_path TEXT
    , engraved_photo_at TIMESTAMPTZ
    , stamped_photo_path TEXT
    , stamped_photo_at TIMESTAMPTZ
    , is_capstone BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        award_status.serial
        , CASE
            WHEN award_status.stage = 'voided' THEN 'voided'
            ELSE 'valid'
          END AS status
        , award_status.accomplishment_number
        , award_status.accomplishment_code
        , award_status.accomplishment
        , award_status.accomplishment_description
        , award_status.evidence_guidance
        , award_status.vibe_code
        , award_status.vibe
        , award_status.vibe_color
        , award_status.holder_code
        , award_status.holder_name
        , award_status.performed_at
        , award_status.area
        , award_status.witness_count
        , award_status.material
        , award_status.stamped_at
        , award_status.voided_at
        , engraved.storage_path AS engraved_photo_path
        , engraved.added_at AS engraved_photo_at
        , stamped.storage_path AS stamped_photo_path
        , stamped.added_at AS stamped_photo_at
        , award_status.is_capstone
    FROM
        pbs.vw_award_status award_status
        LEFT JOIN LATERAL pbs.fn_washer_photo(award_status.serial, 'engraved') engraved ON TRUE
        LEFT JOIN LATERAL pbs.fn_washer_photo(award_status.serial, 'stamped') stamped ON TRUE
    WHERE award_status.serial = UPPER(BTRIM(p_serial));
$$;

REVOKE EXECUTE ON FUNCTION
    public.fn_pbs_catalog()
    , public.fn_pbs_holder_stack(TEXT)
    , public.fn_pbs_washer(TEXT)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION
    public.fn_pbs_catalog()
    , public.fn_pbs_holder_stack(TEXT)
    , public.fn_pbs_washer(TEXT)
TO anon, authenticated;

-- -----------------------------------------------------------------------------
-- Washer photo rights: one rule, used by the page (to show the buttons), the Worker (before it
-- stores a file) and fn_pbs_set_washer_photo (before it records one).
--   engraved: stampers and PBS admins (Lucas photographs washers as he engraves them)
--   stamped : stampers and PBS admins, or the holder through their linked LotDaze account
--   nobody  : on a voided washer
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION pbs.fn_washer_photo_rights
(
    p_serial TEXT
    , p_rider UUID
)
RETURNS TABLE
(
    serial TEXT
    , can_engraved BOOLEAN
    , can_stamped BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        award_status.serial
        , award_status.stage <> 'voided'
            AND pbs.fn_has_role(p_rider, 'stamper') AS can_engraved
        , award_status.stage <> 'voided'
            AND
            (
                pbs.fn_has_role(p_rider, 'stamper')
                OR pbs.fn_rider_of(award_status.holder_id) IS NOT DISTINCT FROM p_rider
            ) AS can_stamped
    FROM pbs.vw_award_status award_status
    WHERE
        p_rider IS NOT NULL
        AND award_status.serial = UPPER(BTRIM(p_serial));
$$;
REVOKE EXECUTE ON FUNCTION pbs.fn_washer_photo_rights(TEXT, UUID) FROM PUBLIC, anon, authenticated;

-- What may I do with this washer's photos? (No row = not signed in or no such washer.)
CREATE OR REPLACE FUNCTION public.fn_pbs_washer_photo_rights
(
    p_serial TEXT
)
RETURNS TABLE
(
    serial TEXT
    , can_engraved BOOLEAN
    , can_stamped BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
    SELECT
        rights.serial
        , rights.can_engraved
        , rights.can_stamped
    FROM pbs.fn_washer_photo_rights(p_serial, fn_me()) rights;
$$;
REVOKE EXECUTE ON FUNCTION public.fn_pbs_washer_photo_rights(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_pbs_washer_photo_rights(TEXT) TO authenticated;

-- Same signature as 025; the permission check now uses the shared rule.
CREATE OR REPLACE FUNCTION public.fn_pbs_set_washer_photo
(
    p_serial TEXT
    , p_kind TEXT
    , p_path TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pbs, private
AS $$
DECLARE
    me       UUID := fn_require_me();
    v_serial TEXT := UPPER(BTRIM(p_serial));
    rights   RECORD;
BEGIN
    IF p_kind NOT IN ('engraved', 'stamped') THEN
        RAISE EXCEPTION 'Photo kind is engraved or stamped';
    END IF;
    SELECT *
    INTO rights
    FROM pbs.fn_washer_photo_rights(v_serial, me);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Washer not found';
    END IF;
    IF EXISTS
    (
        SELECT 1
        FROM pbs.vw_award_status
        WHERE
            serial = v_serial
            AND stage = 'voided'
    )
    THEN
        RAISE EXCEPTION 'This washer was voided';
    END IF;
    IF
    (
        p_kind = 'engraved'
        AND NOT rights.can_engraved
    )
    OR
    (
        p_kind = 'stamped'
        AND NOT rights.can_stamped
    )
    THEN
        RAISE EXCEPTION 'Only stampers (or the holder, for the stamped photo) can change this photo' USING ERRCODE = '42501';
    END IF;
    IF p_path IS NOT NULL
        AND p_path !~ ('^' || v_serial || '/' || p_kind || '-[a-z0-9-]{6,40}\.(jpg|jpeg|png|webp)$')
    THEN
        RAISE EXCEPTION 'Photo path must be %/%-<id>.<jpg|png|webp>', v_serial, p_kind;
    END IF;
    INSERT INTO pbs.washer_photo
    (
        serial
        , kind
        , storage_path
        , added_by
    )
    VALUES
    (
        v_serial
        , p_kind
        , p_path
        , me
    );
END $$;
