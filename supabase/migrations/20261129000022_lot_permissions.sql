-- =============================================================================
-- 022_lot_permissions.sql — lot permission, built out (docs/permissions.md, answers 2026-11-29).
--
--   * Saved spots and permission records are written through fn_* functions only.
--     Owners add, edit (e.g. new dates or proof) and revoke records; only a platform admin deletes one.
--   * Crew spots are managed by the crew OWNER, who picks which members may host events there.
--   * Sharing: a spot's manager can share it (and its permission status) with another rider or crew,
--     who can then use it for their events. The owner's contact details never leave the owner.
--   * Status gains `confirmed_verbal` ("Verbal OK"): verbal permission counts, but riders should
--     know it can be pulled quickly. Public stats count it as confirmed (the event had permission).
--   * Events link to a saved spot from Host/Edit; fn_update_event learns spot_id and detaches the
--     spot when the host types a different place (that used to keep the old spot_id).
--   * Reminders 14 and 3 days before a permission expires (app_setting 'permission_reminder_days').
--   * Time zones: place.time_zone; an event's date is worked out in its area's zone, not Detroit's.
-- Later (by decision): proof-photo storage, staff "verified" flag, weekday/hour windows.
-- =============================================================================
SET search_path = public, private, extensions;

-- -----------------------------------------------------------------------------
-- 1. Time zones for places, and an event's local date
-- -----------------------------------------------------------------------------
ALTER TABLE public.place ADD COLUMN time_zone TEXT;

-- Worked out from each town's coordinates (IANA zone boundaries): one zone per state, then the
-- towns on the other side of a zone line in states that span two or more.
UPDATE public.place
SET time_zone = 'America/Anchorage'
WHERE state IN ('AK');
UPDATE public.place
SET time_zone = 'America/Boise'
WHERE state IN ('ID');
UPDATE public.place
SET time_zone = 'America/Chicago'
WHERE state IN ('AL', 'AR', 'IA', 'IL', 'KS', 'LA', 'MN', 'MO', 'MS', 'ND', 'NE', 'OK', 'SD', 'TN', 'TX', 'WI');
UPDATE public.place
SET time_zone = 'America/Denver'
WHERE state IN ('CO', 'MT', 'NM', 'UT', 'WY');
UPDATE public.place
SET time_zone = 'America/Detroit'
WHERE state IN ('MI');
UPDATE public.place
SET time_zone = 'America/Indiana/Indianapolis'
WHERE state IN ('IN');
UPDATE public.place
SET time_zone = 'America/Los_Angeles'
WHERE state IN ('CA', 'NV', 'OR', 'WA');
UPDATE public.place
SET time_zone = 'America/New_York'
WHERE state IN ('CT', 'DC', 'DE', 'FL', 'GA', 'KY', 'MA', 'MD', 'ME', 'NC', 'NH', 'NJ', 'NY', 'OH', 'PA', 'RI', 'SC', 'VA', 'VT', 'WV');
UPDATE public.place
SET time_zone = 'America/Phoenix'
WHERE state IN ('AZ');
UPDATE public.place
SET time_zone = 'Pacific/Honolulu'
WHERE state IN ('HI');
UPDATE public.place
SET time_zone = 'America/Juneau'
WHERE
    state = 'AK'
    AND (latitude, longitude) IN
    (
    (58.3019, -134.4197)
    , (59.2360, -135.4453)
    , (59.4583, -135.3139)
    );
UPDATE public.place
SET time_zone = 'America/Metlakatla'
WHERE
    state = 'AK'
    AND (latitude, longitude) IN
    (
    (55.1290, -131.5770)
    );
UPDATE public.place
SET time_zone = 'America/Nome'
WHERE
    state = 'AK'
    AND (latitude, longitude) IN
    (
    (53.8741, -166.5341)
    , (53.8898, -166.5422)
    , (54.1343, -165.7751)
    , (55.0609, -162.3185)
    , (61.5278, -165.5864)
    , (61.5311, -166.0967)
    , (64.5011, -165.4064)
    , (66.8985, -162.5981)
    );
UPDATE public.place
SET time_zone = 'America/Sitka'
WHERE
    state = 'AK'
    AND (latitude, longitude) IN
    (
    (55.3418, -131.6476)
    , (55.4764, -133.1483)
    , (56.4708, -132.3767)
    , (56.8125, -132.9556)
    , (57.0532, -135.3309)
    );
UPDATE public.place
SET time_zone = 'America/New_York'
WHERE
    state = 'AL'
    AND (latitude, longitude) IN
    (
    (32.4682, -85.0791)
    , (32.4710, -85.0008)
    , (32.5401, -85.0986)
    , (32.8187, -85.1794)
    , (32.8346, -85.2297)
    , (32.8687, -85.1905)
    );
UPDATE public.place
SET time_zone = 'America/Denver'
WHERE
    state = 'AZ'
    AND (latitude, longitude) IN
    (
    (35.2831, -109.2070)
    , (35.3853, -110.3207)
    , (35.6447, -109.0957)
    , (35.6806, -109.0526)
    , (35.7114, -109.5421)
    , (35.7445, -109.0765)
    , (36.1350, -111.2399)
    , (36.1544, -109.5526)
    , (36.3033, -109.2157)
    , (36.3528, -109.6179)
    , (36.4169, -109.2287)
    , (36.5972, -111.0743)
    , (36.7278, -110.2546)
    , (36.8621, -111.4406)
    );
UPDATE public.place
SET time_zone = 'America/Chicago'
WHERE
    state = 'FL'
    AND (latitude, longitude) IN
    (
    (29.9481, -85.4200)
    , (30.0853, -85.6073)
    , (30.1127, -85.2005)
    , (30.1310, -85.6033)
    , (30.1441, -85.7508)
    , (30.1530, -85.5699)
    , (30.1533, -85.6113)
    , (30.1595, -85.6598)
    , (30.1633, -85.7408)
    , (30.1710, -85.6252)
    , (30.1766, -85.8055)
    , (30.1966, -85.6966)
    , (30.2010, -85.6269)
    , (30.2397, -85.9241)
    , (30.2455, -85.6483)
    , (30.3210, -86.1416)
    , (30.3571, -87.1639)
    , (30.3644, -85.4383)
    , (30.3738, -87.0914)
    , (30.3744, -86.3586)
    , (30.3785, -87.0555)
    , (30.3841, -87.2750)
    , (30.3882, -86.9908)
    , (30.3935, -86.4958)
    , (30.3960, -86.2288)
    , (30.4016, -86.8636)
    , (30.4065, -87.0055)
    , (30.4102, -86.6651)
    , (30.4206, -86.6171)
    , (30.4210, -87.3075)
    , (30.4213, -87.2169)
    , (30.4266, -87.2797)
    , (30.4288, -87.1800)
    , (30.4410, -86.6136)
    , (30.4416, -86.5652)
    , (30.4430, -87.2225)
    , (30.4438, -85.0474)
    , (30.4469, -86.9069)
    , (30.4557, -86.6383)
    , (30.4591, -86.5503)
    , (30.4616, -87.3150)
    , (30.4630, -86.5394)
    , (30.4688, -87.2361)
    , (30.4982, -86.1360)
    , (30.5085, -86.5027)
    , (30.5102, -87.2125)
    , (30.5169, -86.4822)
    , (30.5188, -87.2728)
    , (30.5816, -87.2914)
    , (30.5988, -87.0322)
    , (30.5994, -87.1611)
    , (30.6085, -87.3400)
    , (30.6152, -87.0216)
    , (30.6324, -87.0397)
    , (30.6774, -87.1800)
    , (30.6902, -87.0536)
    , (30.7080, -84.9255)
    , (30.7210, -86.1152)
    , (30.7241, -87.3141)
    , (30.7621, -86.5705)
    , (30.7744, -85.2269)
    , (30.7819, -85.5385)
    , (30.7919, -85.6796)
    , (30.9568, -85.5166)
    , (30.9577, -85.1621)
    , (30.9732, -87.2639)
    );
UPDATE public.place
SET time_zone = 'America/Los_Angeles'
WHERE
    state = 'ID'
    AND (latitude, longitude) IN
    (
    (45.9265, -116.1224)
    , (46.2271, -116.0293)
    , (46.2349, -116.2407)
    , (46.3804, -116.9754)
    , (46.4049, -116.8049)
    , (46.4166, -117.0177)
    , (46.4793, -116.2551)
    , (46.7324, -117.0002)
    , (47.3143, -116.5627)
    , (47.3352, -116.8885)
    , (47.4741, -115.9279)
    , (47.5060, -115.9993)
    , (47.5383, -116.1193)
    , (47.5388, -116.2374)
    , (47.6777, -116.7805)
    , (47.7180, -116.9516)
    , (47.7296, -116.7702)
    , (47.7660, -116.7866)
    , (47.8124, -116.8966)
    , (47.9663, -116.8685)
    , (48.1810, -116.9116)
    , (48.2766, -116.5533)
    , (48.3055, -116.5338)
    , (48.6913, -116.3163)
    );
UPDATE public.place
SET time_zone = 'America/Chicago'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (37.8831, -87.0494)
    , (37.9323, -87.8950)
    , (37.9445, -87.4053)
    , (37.9748, -87.5559)
    , (38.0262, -87.5159)
    , (38.0417, -87.3681)
    , (38.0480, -87.5620)
    , (38.0492, -87.2742)
    , (38.0992, -87.5789)
    , (38.1200, -86.9142)
    , (38.1689, -86.9900)
    , (38.1700, -87.7831)
    , (38.2050, -87.5742)
    , (38.2512, -87.5811)
    , (38.2720, -87.6878)
    , (38.3387, -87.3450)
    , (38.3553, -87.5675)
    , (40.7609, -87.1509)
    , (40.7634, -87.2936)
    , (40.7703, -87.4453)
    , (40.9367, -87.1509)
    , (40.9462, -87.4534)
    , (41.1417, -87.3148)
    , (41.1950, -87.1986)
    , (41.2914, -87.4206)
    , (41.3167, -87.0259)
    , (41.3186, -87.2003)
    , (41.3309, -87.3948)
    , (41.3648, -87.4411)
    , (41.4053, -87.2753)
    , (41.4103, -87.2131)
    , (41.4170, -87.3653)
    , (41.4306, -86.8984)
    , (41.4389, -87.1114)
    , (41.4500, -87.4700)
    , (41.4631, -87.1447)
    , (41.4731, -87.0611)
    , (41.4789, -87.4548)
    , (41.4806, -86.6917)
    , (41.4828, -87.3328)
    , (41.4942, -87.5217)
    , (41.5284, -87.4236)
    , (41.5323, -87.2550)
    , (41.5414, -86.9006)
    , (41.5420, -87.1373)
    , (41.5536, -87.4520)
    , (41.5584, -87.2745)
    , (41.5645, -87.5125)
    , (41.5667, -86.5520)
    , (41.5750, -87.2389)
    , (41.5759, -87.1762)
    , (41.5834, -87.5000)
    , (41.5934, -87.3464)
    , (41.5992, -86.9059)
    , (41.6077, -86.7139)
    , (41.6106, -87.0642)
    , (41.6156, -87.0742)
    , (41.6228, -87.1917)
    , (41.6259, -87.1334)
    , (41.6392, -87.4548)
    , (41.6798, -87.4945)
    , (41.6984, -86.8592)
    , (41.7075, -86.8950)
    , (41.7103, -86.5342)
    , (41.7389, -86.8570)
    );
UPDATE public.place
SET time_zone = 'America/Indiana/Knox'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (41.2073, -86.6020)
    , (41.2150, -86.7759)
    , (41.2959, -86.6250)
    , (41.4181, -86.4858)
    );
UPDATE public.place
SET time_zone = 'America/Indiana/Marengo'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (38.3345, -86.4642)
    );
UPDATE public.place
SET time_zone = 'America/Indiana/Petersburg'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (38.4920, -87.2786)
    );
UPDATE public.place
SET time_zone = 'America/Indiana/Tell_City'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (37.9114, -86.7444)
    , (37.9514, -86.7678)
    );
UPDATE public.place
SET time_zone = 'America/Indiana/Vevay'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (38.7478, -85.0672)
    );
UPDATE public.place
SET time_zone = 'America/Indiana/Vincennes'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (38.2239, -86.8622)
    , (38.2989, -86.9550)
    , (38.3914, -86.9311)
    , (38.6592, -87.1728)
    , (38.6664, -86.7911)
    , (38.6770, -86.9142)
    , (38.6773, -87.5286)
    , (38.7742, -87.3078)
    , (38.8428, -86.9914)
    );
UPDATE public.place
SET time_zone = 'America/Indiana/Winamac'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (41.0514, -86.6031)
    );
UPDATE public.place
SET time_zone = 'America/Kentucky/Louisville'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (38.2120, -86.1219)
    , (38.2776, -85.7372)
    , (38.2856, -85.8241)
    , (38.2945, -85.9755)
    , (38.2967, -85.7600)
    , (38.3056, -85.6963)
    , (38.3517, -85.9416)
    , (38.3981, -85.7550)
    , (38.4531, -85.6702)
    , (38.5417, -85.7677)
    );
UPDATE public.place
SET time_zone = 'America/New_York'
WHERE
    state = 'IN'
    AND (latitude, longitude) IN
    (
    (38.9495, -84.8538)
    , (39.0178, -85.0588)
    , (39.0570, -84.9013)
    , (39.0909, -84.8500)
    , (39.1126, -84.8641)
    , (39.1623, -84.8430)
    , (39.2184, -84.8561)
    );
UPDATE public.place
SET time_zone = 'America/Denver'
WHERE
    state = 'KS'
    AND (latitude, longitude) IN
    (
    (37.9807, -101.7543)
    , (38.4697, -101.7527)
    , (38.8978, -101.7521)
    , (39.3508, -101.7102)
    );
UPDATE public.place
SET time_zone = 'America/Chicago'
WHERE
    state = 'KY'
    AND (latitude, longitude) IN
    (
    (36.5042, -88.8742)
    , (36.5712, -89.1862)
    , (36.6103, -88.3148)
    , (36.6484, -87.1664)
    , (36.6543, -87.4606)
    , (36.6651, -87.4428)
    , (36.6673, -88.9934)
    , (36.6909, -85.1347)
    , (36.7023, -85.6916)
    , (36.7223, -86.5772)
    , (36.7417, -88.6367)
    , (36.7534, -86.1905)
    , (36.7903, -85.3705)
    , (36.8100, -87.1542)
    , (36.8453, -86.8872)
    , (36.8573, -88.3503)
    , (36.8642, -86.7103)
    , (36.8650, -87.8353)
    , (36.8656, -87.4912)
    , (36.8706, -89.0098)
    , (36.8803, -86.4183)
    , (36.9648, -89.0892)
    , (36.9801, -85.6122)
    , (36.9848, -85.0630)
    , (36.9903, -86.4436)
    , (36.9959, -85.9119)
    , (37.0176, -88.5314)
    , (37.0290, -88.6860)
    , (37.0334, -88.3500)
    , (37.0395, -88.6292)
    , (37.0463, -88.5686)
    , (37.0476, -88.4770)
    , (37.0562, -85.0886)
    , (37.0767, -88.9737)
    , (37.0834, -88.6000)
    , (37.0945, -88.0803)
    , (37.1028, -85.3063)
    , (37.1092, -87.8820)
    , (37.1367, -85.9569)
    , (37.1389, -88.4034)
    , (37.1673, -87.6925)
    , (37.1795, -85.9069)
    , (37.1909, -87.4528)
    , (37.1925, -86.2678)
    , (37.2011, -87.1789)
    , (37.2256, -86.6836)
    , (37.2609, -85.4989)
    , (37.2711, -87.1764)
    , (37.2723, -85.8911)
    , (37.2742, -87.5119)
    , (37.2939, -87.1233)
    , (37.3281, -87.4989)
    , (37.3328, -88.0811)
    , (37.3442, -86.7547)
    , (37.3976, -87.7628)
    , (37.4020, -86.8758)
    , (37.4512, -86.9092)
    , (37.4767, -87.8200)
    , (37.4800, -86.2939)
    , (37.4931, -87.1319)
    , (37.5178, -87.6903)
    , (37.5389, -87.2583)
    , (37.5467, -87.9839)
    , (37.6070, -87.5286)
    , (37.6750, -87.0347)
    , (37.6828, -87.8631)
    , (37.6834, -87.9167)
    , (37.7717, -86.9042)
    , (37.7742, -87.1133)
    , (37.7801, -86.4605)
    , (37.8334, -86.6328)
    , (37.8362, -87.5900)
    , (37.8803, -86.2839)
    , (37.9001, -86.7550)
    , (37.9370, -86.9022)
    );
UPDATE public.place
SET time_zone = 'America/Kentucky/Louisville'
WHERE
    state = 'KY'
    AND (latitude, longitude) IN
    (
    (38.1051, -85.7588)
    , (38.1112, -85.8702)
    , (38.1237, -85.7197)
    , (38.1412, -85.6877)
    , (38.1429, -85.6241)
    , (38.1454, -85.8583)
    , (38.1598, -85.5877)
    , (38.1601, -85.6597)
    , (38.1884, -85.8458)
    , (38.1923, -85.6833)
    , (38.1942, -85.5644)
    , (38.1951, -85.6519)
    , (38.1970, -85.6633)
    , (38.2001, -85.8227)
    , (38.2040, -85.7252)
    , (38.2212, -85.5891)
    , (38.2267, -85.6166)
    , (38.2379, -85.5527)
    , (38.2381, -85.5883)
    , (38.2454, -85.5388)
    , (38.2529, -85.6558)
    , (38.2542, -85.7594)
    , (38.2548, -85.6313)
    , (38.2567, -85.6016)
    , (38.2667, -85.5330)
    , (38.2726, -85.6627)
    , (38.2731, -85.6230)
    , (38.2740, -85.6344)
    , (38.2795, -85.6500)
    , (38.2870, -85.6411)
    , (38.2973, -85.6033)
    , (38.3090, -85.5269)
    , (38.3148, -85.5238)
    , (38.3156, -85.5616)
    , (38.3451, -85.6155)
    );
UPDATE public.place
SET time_zone = 'America/Kentucky/Monticello'
WHERE
    state = 'KY'
    AND (latitude, longitude) IN
    (
    (36.8298, -84.8491)
    );
UPDATE public.place
SET time_zone = 'America/Menominee'
WHERE
    state = 'MI'
    AND (latitude, longitude) IN
    (
    (45.1078, -87.6143)
    , (45.7869, -87.9037)
    , (45.7950, -88.0721)
    , (45.8064, -87.9885)
    , (45.8202, -88.0660)
    , (46.0811, -88.6271)
    , (46.0927, -88.6423)
    , (46.0980, -88.3340)
    , (46.4547, -90.1710)
    , (46.4752, -89.9399)
    , (46.4813, -90.0529)
    );
UPDATE public.place
SET time_zone = 'America/Denver'
WHERE
    state = 'ND'
    AND (latitude, longitude) IN
    (
    (46.0014, -102.6368)
    , (46.1831, -103.3949)
    , (46.3725, -102.3271)
    , (46.4178, -101.5649)
    , (46.4822, -103.3218)
    , (46.8792, -102.7896)
    , (46.8853, -103.1996)
    , (46.9139, -103.5243)
    , (46.9181, -104.0044)
    , (47.2300, -102.7702)
    , (47.3720, -102.7541)
    );
UPDATE public.place
SET time_zone = 'America/North_Dakota/Beulah'
WHERE
    state = 'ND'
    AND (latitude, longitude) IN
    (
    (47.2633, -101.7780)
    , (47.2944, -101.6227)
    , (47.3211, -101.3816)
    );
UPDATE public.place
SET time_zone = 'America/North_Dakota/Center'
WHERE
    state = 'ND'
    AND (latitude, longitude) IN
    (
    (47.1164, -101.2996)
    );
UPDATE public.place
SET time_zone = 'America/North_Dakota/New_Salem'
WHERE
    state = 'ND'
    AND (latitude, longitude) IN
    (
    (46.8267, -100.8896)
    );
UPDATE public.place
SET time_zone = 'America/Denver'
WHERE
    state = 'NE'
    AND (latitude, longitude) IN
    (
    (40.0492, -101.5329)
    , (40.5169, -101.6432)
    , (40.8419, -101.7252)
    , (41.0928, -102.4707)
    , (41.1281, -101.7196)
    , (41.1428, -102.9780)
    , (41.2358, -103.6630)
    , (41.4050, -102.3444)
    , (41.5564, -103.7386)
    , (41.5716, -101.6916)
    , (41.6653, -103.0991)
    , (41.7550, -103.3241)
    , (41.8258, -103.6605)
    , (41.8475, -103.6616)
    , (41.8666, -103.6672)
    , (41.9402, -103.8086)
    , (42.0005, -101.7618)
    , (42.0428, -101.0427)
    , (42.1016, -102.8722)
    , (42.6872, -103.8827)
    , (42.7183, -102.4641)
    , (42.8047, -102.2032)
    , (42.8294, -102.9999)
    );
UPDATE public.place
SET time_zone = 'America/Denver'
WHERE
    state = 'NV'
    AND (latitude, longitude) IN
    (
    (40.7391, -114.0734)
    );
UPDATE public.place
SET time_zone = 'America/Boise'
WHERE
    state = 'OR'
    AND (latitude, longitude) IN
    (
    (43.8768, -116.9949)
    , (43.9821, -117.2382)
    , (44.0266, -116.9629)
    );
UPDATE public.place
SET time_zone = 'America/Denver'
WHERE
    state = 'SD'
    AND (latitude, longitude) IN
    (
    (43.0255, -102.5563)
    , (43.1725, -101.7327)
    , (43.1886, -102.7396)
    , (43.2397, -102.3310)
    , (43.4316, -103.4744)
    , (43.7666, -103.5988)
    , (43.8339, -101.5099)
    , (44.0078, -103.3155)
    , (44.0394, -101.6651)
    , (44.0625, -103.1463)
    , (44.0805, -103.2310)
    , (44.1125, -103.0682)
    , (44.1439, -103.0751)
    , (44.1511, -103.3080)
    , (44.1900, -103.3438)
    , (44.3522, -103.7652)
    , (44.3536, -100.3737)
    , (44.3766, -103.7296)
    , (44.4097, -103.5091)
    , (44.4908, -103.8594)
    , (44.5067, -103.8922)
    , (44.6714, -103.8521)
    , (45.0025, -101.2335)
    , (45.0042, -101.2338)
    , (45.0475, -101.6010)
    , (45.4291, -101.0740)
    , (45.5203, -102.4613)
    , (45.5842, -103.5460)
    , (45.9214, -101.3496)
    , (45.9408, -102.1593)
    );
UPDATE public.place
SET time_zone = 'America/New_York'
WHERE
    state = 'TN'
    AND (latitude, longitude) IN
    (
    (34.9942, -85.3494)
    , (34.9959, -85.1502)
    , (35.0142, -85.2519)
    , (35.0240, -85.0238)
    , (35.0456, -85.3097)
    , (35.0531, -85.0502)
    , (35.0654, -85.2491)
    , (35.0920, -84.8544)
    , (35.1060, -84.8900)
    , (35.1123, -85.2941)
    , (35.1137, -85.1380)
    , (35.1226, -85.3439)
    , (35.1595, -84.8766)
    , (35.1609, -84.8577)
    , (35.1648, -85.3013)
    , (35.1742, -84.6535)
    , (35.1815, -85.3236)
    , (35.1959, -85.1847)
    , (35.2031, -85.2536)
    , (35.2087, -85.1269)
    , (35.2348, -84.8880)
    , (35.2359, -85.1908)
    , (35.2754, -85.2225)
    , (35.3234, -84.5249)
    , (35.3823, -85.1088)
    , (35.4245, -84.4874)
    , (35.4428, -84.5930)
    , (35.4470, -85.0844)
    , (35.4940, -85.0125)
    , (35.5148, -84.7902)
    , (35.5198, -84.3635)
    , (35.5901, -84.2419)
    , (35.6015, -84.4610)
    , (35.6612, -84.1721)
    , (35.6832, -84.2552)
    , (35.6920, -84.8608)
    , (35.7145, -83.5119)
    , (35.7328, -84.3338)
    , (35.7565, -83.9705)
    , (35.7884, -83.5543)
    , (35.7895, -83.9738)
    , (35.7951, -83.9318)
    , (35.7973, -84.2560)
    , (35.8037, -83.8713)
    , (35.8218, -84.0480)
    , (35.8656, -84.6849)
    , (35.8681, -83.5618)
    , (35.8795, -84.5641)
    , (35.8809, -84.5085)
    , (35.8845, -84.1535)
    , (35.8906, -83.7246)
    , (35.9340, -84.5524)
    , (35.9606, -83.9207)
    , (35.9670, -83.1877)
    , (36.0104, -84.2696)
    , (36.0154, -83.4149)
    , (36.0290, -84.4208)
    , (36.0445, -84.3444)
    , (36.0612, -83.7457)
    , (36.1034, -84.1319)
    , (36.1040, -83.5527)
    , (36.1048, -84.5972)
    , (36.1076, -83.2868)
    , (36.1223, -83.4924)
    , (36.1307, -82.4246)
    , (36.1451, -82.4168)
    , (36.1542, -83.7041)
    , (36.1632, -82.8310)
    , (36.1751, -82.7588)
    , (36.1773, -83.7953)
    , (36.1812, -83.7938)
    , (36.1895, -82.9585)
    , (36.1954, -82.3496)
    , (36.1956, -84.0680)
    , (36.1962, -82.0704)
    , (36.1995, -83.7418)
    , (36.2140, -83.2949)
    , (36.2159, -82.6882)
    , (36.2179, -84.1547)
    , (36.2506, -83.7974)
    , (36.2762, -84.1288)
    , (36.2809, -83.5149)
    , (36.2943, -82.4735)
    , (36.2990, -84.2233)
    , (36.2993, -82.3179)
    , (36.3001, -82.4237)
    , (36.3134, -82.3535)
    , (36.3262, -82.2896)
    , (36.3301, -84.1838)
    , (36.3437, -83.2841)
    , (36.3487, -82.2107)
    , (36.3623, -84.1405)
    , (36.3718, -82.1587)
    , (36.3829, -84.1199)
    , (36.4073, -83.0054)
    , (36.4098, -84.0477)
    , (36.4098, -84.4905)
    , (36.4118, -82.4246)
    , (36.4182, -82.6238)
    , (36.4198, -82.4765)
    , (36.4395, -82.4557)
    , (36.4426, -83.5996)
    , (36.4543, -83.5694)
    , (36.4587, -83.8719)
    , (36.4709, -82.8518)
    , (36.4743, -82.2610)
    , (36.4746, -81.8048)
    , (36.4851, -82.5032)
    , (36.4981, -84.5127)
    , (36.5223, -82.7135)
    , (36.5298, -83.2174)
    , (36.5332, -82.3268)
    , (36.5454, -82.6610)
    , (36.5484, -82.5618)
    , (36.5698, -82.2568)
    , (36.5823, -83.6569)
    , (36.5846, -82.4893)
    , (36.5851, -82.1710)
    , (36.5879, -84.1269)
    , (36.5951, -82.1887)
    );
UPDATE public.place
SET time_zone = 'America/Denver'
WHERE
    state = 'TX'
    AND (latitude, longitude) IN
    (
    (31.1746, -105.3572)
    , (31.2985, -105.8452)
    , (31.4454, -106.0883)
    , (31.5023, -106.1586)
    , (31.5851, -106.2728)
    , (31.5923, -106.2241)
    , (31.6362, -106.2905)
    , (31.6546, -106.3033)
    , (31.6551, -106.1389)
    , (31.6726, -106.2397)
    , (31.6926, -106.2075)
    , (31.7587, -106.4869)
    , (31.8110, -106.1643)
    , (31.8136, -106.4122)
    , (31.8496, -106.1728)
    , (31.9115, -106.6003)
    , (31.9512, -106.6025)
    , (31.9587, -106.5781)
    , (31.9993, -106.6055)
    );

DO $$
BEGIN
    IF EXISTS
    (
        SELECT 1
        FROM public.place
        WHERE
            time_zone IS NULL
            OR NOT EXISTS
            (
                SELECT 1
                FROM pg_timezone_names
                WHERE pg_timezone_names.name = place.time_zone
            )
    )
    THEN
        RAISE EXCEPTION 'every place needs a valid time zone';
    END IF;
END $$;

-- The calendar date an event happens on, in its area's time zone.
CREATE OR REPLACE FUNCTION private.fn_event_local_date
(
    p_event UUID
)
RETURNS DATE
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT CAST ( event.starts_at AT TIME ZONE COALESCE ( place.time_zone, 'America/Detroit' ) AS DATE )
    FROM
        event
        LEFT JOIN place ON place.place_id = event.area_place_id
    WHERE event.event_id = p_event;
$$;

-- -----------------------------------------------------------------------------
-- 2. Tables: archived spots, edit tracking, and spot access (sharing + crew hosts)
-- -----------------------------------------------------------------------------
ALTER TABLE public.spot ADD COLUMN archived_at TIMESTAMPTZ;      -- hidden from pickers; history kept
CREATE TRIGGER tr_spot_audit AFTER INSERT OR UPDATE OR DELETE ON public.spot
    FOR EACH ROW EXECUTE FUNCTION private.fn_audit_row('spot_id');

ALTER TABLE public.spot_permission
    ADD COLUMN updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , ADD COLUMN updated_by UUID REFERENCES public.rider;
CREATE TRIGGER tr_spot_permission_touch BEFORE UPDATE ON public.spot_permission
    FOR EACH ROW EXECUTE FUNCTION private.fn_touch_updated_at();

-- Who else may use a spot.
--   crew_host: a member of the crew that owns the spot, picked by the crew owner
--   shared   : another rider, or another crew (its admins, hosting as that crew)
CREATE TABLE public.spot_access
(
    spot_access_id      UUID PRIMARY KEY DEFAULT GEN_RANDOM_UUID()
    , spot_id           UUID NOT NULL REFERENCES public.spot ON DELETE CASCADE
    , access_kind       TEXT NOT NULL CHECK (access_kind IN ('crew_host', 'shared'))
    , rider_id          UUID REFERENCES public.rider ON DELETE CASCADE
    , org_id            UUID REFERENCES public.org ON DELETE CASCADE
    , note              TEXT CHECK (LENGTH(note) <= 280)
    , granted_by        UUID NOT NULL REFERENCES public.rider
    , created_at        TIMESTAMPTZ NOT NULL DEFAULT NOW()
    , CHECK (NUM_NONNULLS(rider_id, org_id) = 1)
    , CHECK (access_kind <> 'crew_host' OR rider_id IS NOT NULL)
);
CREATE UNIQUE INDEX ux_spot_access_rider ON public.spot_access (spot_id, rider_id) WHERE rider_id IS NOT NULL;
CREATE UNIQUE INDEX ux_spot_access_org   ON public.spot_access (spot_id, org_id)   WHERE org_id IS NOT NULL;
CREATE INDEX ix_spot_access_rider ON public.spot_access (rider_id) WHERE rider_id IS NOT NULL;
CREATE INDEX ix_spot_access_org   ON public.spot_access (org_id)   WHERE org_id IS NOT NULL;
CREATE TRIGGER tr_spot_access_audit AFTER INSERT OR UPDATE OR DELETE ON public.spot_access
    FOR EACH ROW EXECUTE FUNCTION private.fn_audit_row('spot_access_id');

INSERT INTO public.app_setting
(
    key
    , value
    , description
)
VALUES
    ('permission_reminder_days', '[14, 3]', 'Days before a lot permission expires that the spot''s manager gets a reminder');

-- -----------------------------------------------------------------------------
-- 3. The rules
-- -----------------------------------------------------------------------------

-- Manages the spot (edit it, its permission records, who may use it): the rider who owns it, or
-- the OWNER of the crew that owns it.
CREATE OR REPLACE FUNCTION private.fn_can_manage_spot
(
    p_spot UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT COALESCE (
        (
            SELECT
                spot.owner_rider_id = p_rider
                OR
                (
                    spot.owner_org_id IS NOT NULL
                    AND fn_org_role(spot.owner_org_id, p_rider) IS NOT DISTINCT FROM 'owner'
                )
            FROM spot
            WHERE spot.spot_id = p_spot
        )
        , FALSE );
$$;

-- May pick the spot for an event: its manager; a member the crew owner picked (while still an
-- active member); a rider it's shared with; or an admin of a crew it's shared with, for that
-- crew's events (p_host_org). Archived spots can't be picked.
CREATE OR REPLACE FUNCTION private.fn_can_use_spot
(
    p_spot UUID
    , p_rider UUID
    , p_host_org UUID DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        p_rider IS NOT NULL
        AND EXISTS
        (
            SELECT 1
            FROM spot
            WHERE
                spot.spot_id = p_spot
                AND spot.archived_at IS NULL
        )
        AND
        (
            fn_can_manage_spot(p_spot, p_rider)
            OR EXISTS
            (
                SELECT 1
                FROM
                    spot_access
                    INNER JOIN spot ON spot.spot_id = spot_access.spot_id
                WHERE
                    spot_access.spot_id = p_spot
                    AND spot_access.rider_id = p_rider
                    AND
                    (
                        spot_access.access_kind = 'shared'
                        OR fn_org_role(spot.owner_org_id, p_rider) IS NOT NULL
                    )
            )
            OR
            (
                p_host_org IS NOT NULL
                AND fn_is_org_admin(p_host_org, p_rider)
                AND EXISTS
                (
                    SELECT 1
                    FROM spot_access
                    WHERE
                        spot_access.spot_id = p_spot
                        AND spot_access.org_id = p_host_org
                )
            )
        );
$$;

-- May see the spot itself (name, address, pin, notes): its manager and everyone it was given to.
CREATE OR REPLACE FUNCTION private.fn_can_see_spot
(
    p_spot UUID
    , p_rider UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        p_rider IS NOT NULL
        AND
        (
            fn_can_manage_spot(p_spot, p_rider)
            OR EXISTS
            (
                SELECT 1
                FROM spot_access
                WHERE
                    spot_access.spot_id = p_spot
                    AND
                    (
                        spot_access.rider_id = p_rider
                        OR
                        (
                            spot_access.org_id IS NOT NULL
                            AND fn_is_org_admin(spot_access.org_id, p_rider)
                        )
                    )
            )
        );
$$;

-- Verbal permission counts, but shows as the weaker "Verbal OK".
CREATE OR REPLACE FUNCTION private.fn_permission_is_verbal
(
    p_type TEXT
)
RETURNS BOOLEAN
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT p_type IN ('owner_verbal', 'manager_verbal');
$$;

-- A spot's status on a day: confirmed / confirmed_verbal / expired (records exist, none cover the
-- day: lapsed or revoked) / unconfirmed (nothing on file, or no saved spot).
CREATE OR REPLACE FUNCTION private.fn_spot_permission_status
(
    p_spot UUID
    , p_day DATE
)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        CASE
            WHEN live.written > 0 THEN 'confirmed'
            WHEN live.verbal > 0 THEN 'confirmed_verbal'
            WHEN live.any_record > 0 THEN 'expired'
            ELSE 'unconfirmed'
        END
    FROM
    (
        SELECT
            COUNT(*) FILTER
            (
                WHERE
                    spot_permission.revoked_at IS NULL
                    AND spot_permission.granted_on <= p_day
                    AND
                    (
                        spot_permission.expires_on IS NULL
                        OR spot_permission.expires_on >= p_day
                    )
                    AND NOT fn_permission_is_verbal(spot_permission.permission_type)
            ) AS written
            , COUNT(*) FILTER
            (
                WHERE
                    spot_permission.revoked_at IS NULL
                    AND spot_permission.granted_on <= p_day
                    AND
                    (
                        spot_permission.expires_on IS NULL
                        OR spot_permission.expires_on >= p_day
                    )
                    AND fn_permission_is_verbal(spot_permission.permission_type)
            ) AS verbal
            , COUNT(*) AS any_record
        FROM spot_permission
        WHERE spot_permission.spot_id = p_spot
    ) live;
$$;

-- The badge every attendee sees (vw_event_decorum.permission_status). Same as 006 plus the verbal
-- status and the event's own time zone.
CREATE OR REPLACE FUNCTION private.fn_event_permission_status
(
    p_event UUID
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_spot   UUID;
    v_moving BOOLEAN;
BEGIN
    IF NOT fn_can_see_event(p_event, fn_me()) THEN
        RETURN NULL;
    END IF;
    SELECT event_type.is_moving
    INTO v_moving
    FROM
        event
        INNER JOIN event_type ON event_type.event_type_id = event.event_type_id
    WHERE event.event_id = p_event;
    IF v_moving THEN
        RETURN 'not_applicable';
    END IF;
    SELECT spot_id
    INTO v_spot
    FROM event_location
    WHERE event_id = p_event;
    IF v_spot IS NULL THEN
        RETURN 'unconfirmed';
    END IF;
    RETURN fn_spot_permission_status(v_spot, fn_event_local_date(p_event));
END $$;

-- Stats only (no caller check). Verbal counts as confirmed here: the event had the owner's OK.
CREATE OR REPLACE FUNCTION private.fn_permission_status_internal
(
    p_event UUID
)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_spot   UUID;
    v_moving BOOLEAN;
BEGIN
    SELECT event_type.is_moving
    INTO v_moving
    FROM
        event
        INNER JOIN event_type ON event_type.event_type_id = event.event_type_id
    WHERE event.event_id = p_event;
    IF v_moving THEN
        RETURN 'not_applicable';
    END IF;
    SELECT spot_id
    INTO v_spot
    FROM event_location
    WHERE event_id = p_event;
    IF fn_spot_permission_status(v_spot, fn_event_local_date(p_event)) IN ('confirmed', 'confirmed_verbal') THEN
        RETURN 'confirmed';
    END IF;
    RETURN 'unconfirmed';
END $$;

-- What a spot's screen shows about its permission today: status plus the record behind it.
-- Contact details are left out on purpose (the owner reads them from spot_permission).
CREATE OR REPLACE FUNCTION private.fn_spot_current_permission
(
    p_spot UUID
)
RETURNS TABLE
(
    status TEXT
    , permission_type TEXT
    , granted_on DATE
    , expires_on DATE
    , scope_notes TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        fn_spot_permission_status(p_spot, CURRENT_DATE)
        , best.permission_type
        , best.granted_on
        , best.expires_on
        , best.scope_notes
    FROM
        (SELECT 1) one
        LEFT JOIN LATERAL
        (
            SELECT
                spot_permission.permission_type
                , spot_permission.granted_on
                , spot_permission.expires_on
                , spot_permission.scope_notes
            FROM spot_permission
            WHERE
                spot_permission.spot_id = p_spot
                AND spot_permission.revoked_at IS NULL
                AND spot_permission.granted_on <= CURRENT_DATE
                AND
                (
                    spot_permission.expires_on IS NULL
                    OR spot_permission.expires_on >= CURRENT_DATE
                )
            ORDER BY
                fn_permission_is_verbal(spot_permission.permission_type)
                , spot_permission.expires_on DESC NULLS FIRST
            LIMIT 1
        ) best ON TRUE
    WHERE fn_can_see_spot(p_spot, fn_me());
$$;

REVOKE EXECUTE ON FUNCTION
    private.fn_event_local_date(UUID)
    , private.fn_can_manage_spot(UUID, UUID)
    , private.fn_can_use_spot(UUID, UUID, UUID)
    , private.fn_can_see_spot(UUID, UUID)
    , private.fn_permission_is_verbal(TEXT)
    , private.fn_spot_permission_status(UUID, DATE)
    , private.fn_spot_current_permission(UUID)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
    private.fn_event_local_date(UUID)
    , private.fn_can_manage_spot(UUID, UUID)
    , private.fn_can_use_spot(UUID, UUID, UUID)
    , private.fn_can_see_spot(UUID, UUID)
    , private.fn_permission_is_verbal(TEXT)
    , private.fn_spot_permission_status(UUID, DATE)
    , private.fn_spot_current_permission(UUID)
TO authenticated;

-- -----------------------------------------------------------------------------
-- 4. Access rules: reads by rule, writes only through the functions below
-- -----------------------------------------------------------------------------
DROP POLICY p_spot_owner ON public.spot;
CREATE POLICY p_spot_read ON public.spot
FOR SELECT
TO authenticated
USING
(
    private.fn_can_see_spot(spot_id, private.fn_me())
    OR private.fn_is_staff(private.fn_me(), 'moderator')
);
REVOKE INSERT, UPDATE, DELETE ON public.spot FROM authenticated;

DROP POLICY p_spot_permission_owner ON public.spot_permission;
CREATE POLICY p_spot_permission_read ON public.spot_permission
FOR SELECT
TO authenticated
USING (private.fn_can_manage_spot(spot_id, private.fn_me()));        -- moderators: p_spot_permission_staff (006)
REVOKE INSERT, UPDATE, DELETE ON public.spot_permission FROM authenticated;

ALTER TABLE public.spot_access ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_spot_access_read ON public.spot_access
FOR SELECT
TO authenticated
USING
(
    private.fn_can_manage_spot(spot_id, private.fn_me())
    OR rider_id = private.fn_me()
    OR
    (
        org_id IS NOT NULL
        AND private.fn_is_org_admin(org_id, private.fn_me())
    )
);
GRANT SELECT ON public.spot_access TO authenticated;

-- An event can only point at a saved spot its host may use, whichever way the row is written.
CREATE OR REPLACE FUNCTION private.fn_tr_event_location_spot()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    IF NEW.spot_id IS NOT NULL
        AND
        (
            TG_OP = 'INSERT'
            OR NEW.spot_id IS DISTINCT FROM OLD.spot_id
        )
        AND auth.uid() IS NOT NULL                                       -- the SQL editor is exempt
        AND NOT fn_can_use_spot(NEW.spot_id, fn_me(), (SELECT host_org_id FROM event WHERE event_id = NEW.event_id))
    THEN
        RAISE EXCEPTION 'Spot not found' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION private.fn_tr_event_location_spot() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER tr_event_location_spot BEFORE INSERT OR UPDATE OF spot_id ON public.event_location
    FOR EACH ROW EXECUTE FUNCTION private.fn_tr_event_location_spot();

-- -----------------------------------------------------------------------------
-- 5. Saved spots
-- -----------------------------------------------------------------------------

-- Add a spot (p_spot NULL) or edit one you manage. p_owner_org: a crew spot (crew owner only).
CREATE OR REPLACE FUNCTION public.fn_save_spot
(
    p_name          TEXT
    , p_spot_kind   TEXT DEFAULT 'lot'
    , p_address     TEXT DEFAULT NULL
    , p_latitude    NUMERIC DEFAULT NULL
    , p_longitude   NUMERIC DEFAULT NULL
    , p_notes       TEXT DEFAULT NULL
    , p_spot        UUID DEFAULT NULL
    , p_owner_org   UUID DEFAULT NULL
)
RETURNS public.spot
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
    s  spot;
BEGIN
    IF NULLIF ( BTRIM(p_name), '' ) IS NULL THEN
        RAISE EXCEPTION 'Give the spot a name';
    END IF;
    IF p_spot IS NULL THEN
        IF p_owner_org IS NOT NULL
            AND fn_org_role(p_owner_org, me) IS DISTINCT FROM 'owner'
        THEN
            RAISE EXCEPTION 'Only the crew owner can add crew spots' USING ERRCODE = '42501';
        END IF;
        INSERT INTO spot
        (
            owner_rider_id
            , owner_org_id
            , name
            , spot_kind
            , address
            , latitude
            , longitude
            , notes
        )
        VALUES
        (
            CASE
                WHEN p_owner_org IS NULL THEN me
            END
            , p_owner_org
            , BTRIM(p_name)
            , COALESCE ( p_spot_kind, 'lot' )
            , NULLIF ( BTRIM(p_address), '' )
            , p_latitude
            , p_longitude
            , NULLIF ( BTRIM(p_notes), '' )
        )
        RETURNING *
        INTO s;
        RETURN s;
    END IF;

    IF NOT fn_can_manage_spot(p_spot, me) THEN
        RAISE EXCEPTION 'Spot not found';
    END IF;
    UPDATE spot
    SET
        name = BTRIM(p_name)
        , spot_kind = COALESCE ( p_spot_kind, spot_kind )
        , address = NULLIF ( BTRIM(p_address), '' )
        , latitude = p_latitude
        , longitude = p_longitude
        , notes = NULLIF ( BTRIM(p_notes), '' )
    WHERE spot_id = p_spot
    RETURNING *
    INTO s;
    RETURN s;
END $$;

-- Archive (hide from pickers, keep the history) or bring back.
CREATE OR REPLACE FUNCTION public.fn_archive_spot
(
    p_spot UUID
    , p_archived BOOLEAN DEFAULT TRUE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    IF NOT fn_can_manage_spot(p_spot, fn_require_me()) THEN
        RAISE EXCEPTION 'Spot not found';
    END IF;
    UPDATE spot
    SET archived_at =
        CASE
            WHEN p_archived THEN COALESCE ( archived_at, NOW() )
        END
    WHERE spot_id = p_spot;
END $$;

-- Platform admins only: delete a spot outright (its records and access go with it; events keep
-- their place but lose the link). The reason is kept in audit_log.
CREATE OR REPLACE FUNCTION public.fn_delete_spot
(
    p_spot UUID
    , p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
BEGIN
    IF NOT fn_is_staff(me, 'app_admin') THEN
        RAISE EXCEPTION 'Platform admins only' USING ERRCODE = '42501';
    END IF;
    IF NULLIF ( BTRIM(p_reason), '' ) IS NULL THEN
        RAISE EXCEPTION 'Give a reason';
    END IF;
    DELETE FROM spot
    WHERE spot_id = p_spot;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Spot not found';
    END IF;
    INSERT INTO audit_log
    (
        table_name
        , row_pk
        , operation
        , changed_by
        , new_row
    )
    VALUES
    (
        'spot'
        , p_spot
        , 'DELETE'
        , auth.uid()
        , JSONB_BUILD_OBJECT('action', 'staff_delete', 'by', me, 'reason', p_reason)
    );
END $$;

-- -----------------------------------------------------------------------------
-- 6. Permission records
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_record_spot_permission
(
    p_spot                  UUID
    , p_permission_type     TEXT
    , p_granted_on          DATE DEFAULT CURRENT_DATE
    , p_expires_on          DATE DEFAULT NULL
    , p_granted_by_name     TEXT DEFAULT NULL
    , p_granted_by_contact  TEXT DEFAULT NULL
    , p_scope_notes         TEXT DEFAULT NULL
    , p_document_url        TEXT DEFAULT NULL
)
RETURNS public.spot_permission
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
    r  spot_permission;
BEGIN
    IF NOT fn_can_manage_spot(p_spot, me) THEN
        RAISE EXCEPTION 'Spot not found';
    END IF;
    INSERT INTO spot_permission
    (
        spot_id
        , permission_type
        , granted_by_name
        , granted_by_contact
        , granted_on
        , expires_on
        , scope_notes
        , document_url
        , recorded_by
    )
    VALUES
    (
        p_spot
        , p_permission_type
        , NULLIF ( BTRIM(p_granted_by_name), '' )
        , NULLIF ( BTRIM(p_granted_by_contact), '' )
        , COALESCE ( p_granted_on, CURRENT_DATE )
        , p_expires_on
        , NULLIF ( BTRIM(p_scope_notes), '' )
        , NULLIF ( BTRIM(p_document_url), '' )
        , me
    )
    RETURNING *
    INTO r;
    RETURN r;
END $$;

-- Edit a live record (new dates, updated proof, a typo). p_changes holds only the fields to change:
-- permission_type, granted_by_name, granted_by_contact, granted_on, expires_on, scope_notes, document_url.
-- Every edit is in audit_log. A revoked record is final: record a new one instead.
CREATE OR REPLACE FUNCTION public.fn_update_spot_permission
(
    p_permission UUID
    , p_changes JSONB
)
RETURNS public.spot_permission
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
    c  JSONB := COALESCE ( p_changes, CAST ( '{}' AS JSONB ) );
    r  spot_permission;
BEGIN
    SELECT *
    INTO r
    FROM spot_permission
    WHERE spot_permission_id = p_permission
    FOR UPDATE;
    IF NOT FOUND
        OR NOT fn_can_manage_spot(r.spot_id, me)
    THEN
        RAISE EXCEPTION 'Permission record not found';
    END IF;
    IF r.revoked_at IS NOT NULL THEN
        RAISE EXCEPTION 'This permission was revoked; record a new one instead';
    END IF;
    UPDATE spot_permission
    SET
        permission_type =
            CASE
                WHEN c ? 'permission_type' THEN c ->> 'permission_type'
                ELSE permission_type
            END
        , granted_by_name =
            CASE
                WHEN c ? 'granted_by_name' THEN NULLIF ( BTRIM(c ->> 'granted_by_name'), '' )
                ELSE granted_by_name
            END
        , granted_by_contact =
            CASE
                WHEN c ? 'granted_by_contact' THEN NULLIF ( BTRIM(c ->> 'granted_by_contact'), '' )
                ELSE granted_by_contact
            END
        , granted_on =
            CASE
                WHEN c ? 'granted_on' THEN CAST ( c ->> 'granted_on' AS DATE )
                ELSE granted_on
            END
        , expires_on =
            CASE
                WHEN c ? 'expires_on' THEN CAST ( c ->> 'expires_on' AS DATE )
                ELSE expires_on
            END
        , scope_notes =
            CASE
                WHEN c ? 'scope_notes' THEN NULLIF ( BTRIM(c ->> 'scope_notes'), '' )
                ELSE scope_notes
            END
        , document_url =
            CASE
                WHEN c ? 'document_url' THEN NULLIF ( BTRIM(c ->> 'document_url'), '' )
                ELSE document_url
            END
        , updated_by = me
    WHERE spot_permission_id = p_permission
    RETURNING *
    INTO r;
    RETURN r;
END $$;

-- The owner took it back (or it was entered wrong). Stays on file, counts as no permission.
CREATE OR REPLACE FUNCTION public.fn_revoke_spot_permission
(
    p_permission UUID
    , p_reason TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
BEGIN
    UPDATE spot_permission
    SET
        revoked_at = NOW()
        , revoked_reason = NULLIF ( BTRIM(p_reason), '' )
        , updated_by = me
    WHERE
        spot_permission_id = p_permission
        AND revoked_at IS NULL
        AND fn_can_manage_spot(spot_id, me);
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Permission record not found';
    END IF;
END $$;

-- Platform admins only. The deleted row and the reason stay in audit_log.
CREATE OR REPLACE FUNCTION public.fn_delete_spot_permission
(
    p_permission UUID
    , p_reason TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
BEGIN
    IF NOT fn_is_staff(me, 'app_admin') THEN
        RAISE EXCEPTION 'Platform admins only' USING ERRCODE = '42501';
    END IF;
    IF NULLIF ( BTRIM(p_reason), '' ) IS NULL THEN
        RAISE EXCEPTION 'Give a reason';
    END IF;
    DELETE FROM spot_permission
    WHERE spot_permission_id = p_permission;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Permission record not found';
    END IF;
    INSERT INTO audit_log
    (
        table_name
        , row_pk
        , operation
        , changed_by
        , new_row
    )
    VALUES
    (
        'spot_permission'
        , p_permission
        , 'DELETE'
        , auth.uid()
        , JSONB_BUILD_OBJECT('action', 'staff_delete', 'by', me, 'reason', p_reason)
    );
END $$;

-- -----------------------------------------------------------------------------
-- 7. Sharing a spot, and the crew owner's list of members who may host there
-- -----------------------------------------------------------------------------

-- Share with one rider or one crew. They see the spot and its permission status (never the
-- owner's contact details) and can use it for their events.
CREATE OR REPLACE FUNCTION public.fn_share_spot
(
    p_spot UUID
    , p_rider UUID DEFAULT NULL
    , p_org UUID DEFAULT NULL
    , p_note TEXT DEFAULT NULL
)
RETURNS public.spot_access
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
    s  spot;
    a  spot_access;
BEGIN
    IF NUM_NONNULLS(p_rider, p_org) <> 1 THEN
        RAISE EXCEPTION 'Share with exactly one rider or one crew';
    END IF;
    SELECT *
    INTO s
    FROM spot
    WHERE spot_id = p_spot;
    IF NOT FOUND
        OR NOT fn_can_manage_spot(p_spot, me)
    THEN
        RAISE EXCEPTION 'Spot not found';
    END IF;
    IF p_rider IS NOT NULL
        AND
        (
            p_rider = me
            OR p_rider IS NOT DISTINCT FROM s.owner_rider_id
            OR fn_is_blocked(me, p_rider)
            OR NOT EXISTS
            (
                SELECT 1
                FROM rider
                WHERE
                    rider_id = p_rider
                    AND status = 'active'
            )
        )
    THEN
        RAISE EXCEPTION 'Rider not found';
    END IF;
    IF p_org IS NOT NULL
        AND
        (
            p_org IS NOT DISTINCT FROM s.owner_org_id
            OR NOT EXISTS
            (
                SELECT 1
                FROM org
                WHERE
                    org_id = p_org
                    AND status = 'active'
            )
        )
    THEN
        RAISE EXCEPTION 'Crew not found';
    END IF;

    IF p_rider IS NOT NULL THEN
        INSERT INTO spot_access
        (
            spot_id
            , access_kind
            , rider_id
            , note
            , granted_by
        )
        VALUES
        (
            p_spot
            , 'shared'
            , p_rider
            , NULLIF ( BTRIM(p_note), '' )
            , me
        )
        ON CONFLICT (spot_id, rider_id) WHERE rider_id IS NOT NULL DO UPDATE
        SET
            access_kind = 'shared'
            , note = EXCLUDED.note
        RETURNING *
        INTO a;
        INSERT INTO notification
        (
            rider_id
            , kind
            , payload
        )
        VALUES
        (
            p_rider
            , 'spot_shared'
            , JSONB_BUILD_OBJECT('spot_id', p_spot, 'spot_name', s.name)
        );
    ELSE
        INSERT INTO spot_access
        (
            spot_id
            , access_kind
            , org_id
            , note
            , granted_by
        )
        VALUES
        (
            p_spot
            , 'shared'
            , p_org
            , NULLIF ( BTRIM(p_note), '' )
            , me
        )
        ON CONFLICT (spot_id, org_id) WHERE org_id IS NOT NULL DO UPDATE
        SET note = EXCLUDED.note
        RETURNING *
        INTO a;
        INSERT INTO notification
        (
            rider_id
            , kind
            , payload
        )
        SELECT
            org_member.rider_id
            , 'spot_shared'
            , JSONB_BUILD_OBJECT('spot_id', p_spot, 'spot_name', s.name, 'org_id', p_org)
        FROM org_member
        WHERE
            org_member.org_id = p_org
            AND org_member.status = 'active'
            AND org_member.role IN ('owner', 'admin');
    END IF;
    RETURN a;
END $$;

-- Crew spots: the crew owner allows (or stops allowing) a member to host events there.
CREATE OR REPLACE FUNCTION public.fn_set_spot_host
(
    p_spot UUID
    , p_rider UUID
    , p_allowed BOOLEAN DEFAULT TRUE
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
    s  spot;
BEGIN
    SELECT *
    INTO s
    FROM spot
    WHERE spot_id = p_spot;
    IF NOT FOUND
        OR s.owner_org_id IS NULL
        OR NOT fn_can_manage_spot(p_spot, me)
    THEN
        RAISE EXCEPTION 'Only the crew owner picks who can host at a crew spot' USING ERRCODE = '42501';
    END IF;
    IF NOT p_allowed THEN
        DELETE FROM spot_access
        WHERE
            spot_id = p_spot
            AND rider_id = p_rider
            AND access_kind = 'crew_host';
        RETURN;
    END IF;
    IF fn_org_role(s.owner_org_id, p_rider) IS NULL THEN
        RAISE EXCEPTION 'Only active crew members can host at a crew spot';
    END IF;
    INSERT INTO spot_access
    (
        spot_id
        , access_kind
        , rider_id
        , granted_by
    )
    VALUES
    (
        p_spot
        , 'crew_host'
        , p_rider
        , me
    )
    ON CONFLICT (spot_id, rider_id) WHERE rider_id IS NOT NULL DO UPDATE
    SET access_kind = 'crew_host';
END $$;

-- Take access back (the spot's manager), or give it up (the rider, or an admin of the crew).
CREATE OR REPLACE FUNCTION public.fn_remove_spot_access
(
    p_access UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me UUID := fn_require_me();
BEGIN
    DELETE FROM spot_access
    WHERE
        spot_access_id = p_access
        AND
        (
            fn_can_manage_spot(spot_id, me)
            OR rider_id = me
            OR
            (
                org_id IS NOT NULL
                AND fn_is_org_admin(org_id, me)
            )
        );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Not found';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 8. Reminders before a permission runs out (daily job; pg_cron where available)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.fn_run_permission_reminders()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    WITH due AS
    (
        SELECT
            spot_permission.spot_permission_id
            , spot_permission.expires_on
            , spot.spot_id
            , spot.name
            , CAST ( reminder_days.days AS INTEGER ) AS days
            , COALESCE ( spot.owner_rider_id, crew_owner.rider_id ) AS manager_id
        FROM
            spot_permission
            INNER JOIN spot ON spot.spot_id = spot_permission.spot_id
            CROSS JOIN JSONB_ARRAY_ELEMENTS_TEXT(fn_setting('permission_reminder_days')) reminder_days (days)
            LEFT JOIN org_member crew_owner ON crew_owner.org_id = spot.owner_org_id
                AND crew_owner.role = 'owner'
                AND crew_owner.status = 'active'
        WHERE
            spot_permission.revoked_at IS NULL
            AND spot.archived_at IS NULL
            AND spot_permission.expires_on = CURRENT_DATE + CAST ( reminder_days.days AS INTEGER )
    )
    , sent AS
    (
        INSERT INTO notification
        (
            rider_id
            , kind
            , payload
        )
        SELECT
            due.manager_id
            , 'spot_permission_expiring'
            , JSONB_BUILD_OBJECT('spot_id', due.spot_id, 'spot_name', due.name,
                                 'spot_permission_id', due.spot_permission_id,
                                 'expires_on', due.expires_on, 'days', due.days)
        FROM due
        WHERE
            due.manager_id IS NOT NULL
            AND NOT EXISTS
            (
                SELECT 1
                FROM notification
                WHERE
                    notification.rider_id = due.manager_id
                    AND notification.kind = 'spot_permission_expiring'
                    AND notification.payload ->> 'spot_permission_id' = CAST ( due.spot_permission_id AS TEXT )
                    AND notification.payload ->> 'days' = CAST ( due.days AS TEXT )
            )
        RETURNING 1
    )
    SELECT COUNT(*)
    INTO v_count
    FROM sent;
    RETURN v_count;
END $$;
REVOKE EXECUTE ON FUNCTION private.fn_run_permission_reminders() FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF EXISTS
    (
        SELECT 1
        FROM pg_available_extensions
        WHERE name = 'pg_cron'
    )
    THEN
        CREATE EXTENSION IF NOT EXISTS pg_cron;
        PERFORM cron.schedule('lotdaze-permission-reminders', '23 13 * * *', 'SELECT private.fn_run_permission_reminders()');
    ELSE
        RAISE NOTICE 'pg_cron not available here; schedule fn_run_permission_reminders() another way';
    END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 9. Views for the screens
-- -----------------------------------------------------------------------------

-- Every spot I can see: mine, my crew's (as its owner), ones a crew owner lets me host at, and
-- ones shared with me or a crew I run. Status and the record behind it, no contact details.
CREATE VIEW public.vw_my_spots WITH (security_invoker = TRUE) AS
SELECT
    spot.spot_id
    , spot.name
    , spot.spot_kind
    , spot.address
    , spot.latitude
    , spot.longitude
    , spot.notes
    , spot.owner_rider_id
    , owner_rider.handle AS owner_handle
    , spot.owner_org_id
    , owner_org.name AS owner_org_name
    , owner_org.slug AS owner_org_slug
    , spot.archived_at
    , private.fn_can_manage_spot(spot.spot_id, private.fn_me()) AS i_manage
    , private.fn_can_use_spot(spot.spot_id, private.fn_me(), NULL) AS i_can_host
    , ARRAY
    (
        SELECT spot_access.org_id
        FROM public.spot_access
        WHERE
            spot_access.spot_id = spot.spot_id
            AND spot_access.org_id IS NOT NULL
            AND private.fn_is_org_admin(spot_access.org_id, private.fn_me())
    ) AS shared_with_my_crews
    , current_permission.status AS permission_status
    , current_permission.permission_type
    , current_permission.granted_on
    , current_permission.expires_on
    , current_permission.scope_notes
FROM
    public.spot
    LEFT JOIN public.rider owner_rider ON owner_rider.rider_id = spot.owner_rider_id
    LEFT JOIN public.org owner_org ON owner_org.org_id = spot.owner_org_id
    CROSS JOIN LATERAL private.fn_spot_current_permission(spot.spot_id) current_permission
WHERE private.fn_can_see_spot(spot.spot_id, private.fn_me());

-- The handle or crew on an access row, for whoever can see that row (the manager typed it in;
-- the grantee is themselves). Profiles stay behind fn_can_see_rider.
CREATE OR REPLACE FUNCTION private.fn_spot_access_party
(
    p_access UUID
)
RETURNS TABLE
(
    rider_handle TEXT
    , org_name TEXT
    , org_slug TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        CAST ( rider.handle AS TEXT )
        , org.name
        , CAST ( org.slug AS TEXT )
    FROM
        spot_access
        LEFT JOIN rider ON rider.rider_id = spot_access.rider_id
        LEFT JOIN org ON org.org_id = spot_access.org_id
    WHERE
        spot_access.spot_access_id = p_access
        AND
        (
            fn_can_manage_spot(spot_access.spot_id, fn_me())
            OR spot_access.rider_id = fn_me()
            OR
            (
                spot_access.org_id IS NOT NULL
                AND fn_is_org_admin(spot_access.org_id, fn_me())
            )
        );
$$;
REVOKE EXECUTE ON FUNCTION private.fn_spot_access_party(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.fn_spot_access_party(UUID) TO authenticated;

-- Who a spot is shared with / who may host there (managers see all; others see their own row).
CREATE VIEW public.vw_spot_access WITH (security_invoker = TRUE) AS
SELECT
    spot_access.spot_access_id
    , spot_access.spot_id
    , spot_access.access_kind
    , spot_access.rider_id
    , party.rider_handle
    , spot_access.org_id
    , party.org_name
    , party.org_slug
    , spot_access.note
    , spot_access.created_at
FROM
    public.spot_access
    LEFT JOIN LATERAL private.fn_spot_access_party(spot_access.spot_access_id) party ON TRUE;

GRANT SELECT ON
    public.vw_my_spots
    , public.vw_spot_access
TO authenticated;

-- -----------------------------------------------------------------------------
-- 10. Events use saved spots
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_create_event
(
    p_event_type_code TEXT
    , p_title TEXT
    , p_starts_at TIMESTAMPTZ
    , p_general_area TEXT
    , p_visibility public.event_visibility DEFAULT 'invite_only'
    , p_host_org_id UUID DEFAULT NULL
    , p_ends_at TIMESTAMPTZ DEFAULT NULL
    , p_description TEXT DEFAULT NULL
    , p_house_rules TEXT DEFAULT NULL
    , p_location_reveal_at TIMESTAMPTZ DEFAULT NULL
    , p_location_requires_rsvp BOOLEAN DEFAULT TRUE
    , p_capacity SMALLINT DEFAULT NULL
    , p_rsvp_closes_at TIMESTAMPTZ DEFAULT NULL
    , p_place_name TEXT DEFAULT NULL
    , p_address TEXT DEFAULT NULL
    , p_latitude NUMERIC DEFAULT NULL
    , p_longitude NUMERIC DEFAULT NULL
    , p_meet_notes TEXT DEFAULT NULL
    , p_route_url TEXT DEFAULT NULL
    , p_spot_id UUID DEFAULT NULL
    , p_publish BOOLEAN DEFAULT TRUE
)
RETURNS public.event
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me     UUID := fn_require_me();
    v_type SMALLINT;
    s      spot;
    e      event;
BEGIN
    SELECT event_type_id
    INTO v_type
    FROM event_type
    WHERE code = p_event_type_code;
    IF v_type IS NULL THEN
        RAISE EXCEPTION 'Unknown event type %', p_event_type_code;
    END IF;

    IF p_host_org_id IS NOT NULL
        AND NOT fn_is_org_admin(p_host_org_id, me)
    THEN
        RAISE EXCEPTION 'Only org admins can host events for the org' USING ERRCODE = '42501';
    END IF;
    IF p_visibility = 'org'
        AND p_host_org_id IS NULL
    THEN
        RAISE EXCEPTION 'Crew-only events have to be hosted as a crew';
    END IF;
    IF p_starts_at < NOW() - INTERVAL '1 hour' THEN
        RAISE EXCEPTION 'Start time is in the past';
    END IF;

    -- Using a saved spot? It has to be one you may use (yours, your crew's as its owner or a picked
    -- host, or shared with you / the crew you're hosting as).
    IF p_spot_id IS NOT NULL THEN
        SELECT *
        INTO s
        FROM spot
        WHERE spot_id = p_spot_id;
        IF NOT FOUND
            OR NOT fn_can_use_spot(p_spot_id, me, p_host_org_id)
        THEN
            RAISE EXCEPTION 'Spot not found';
        END IF;
    END IF;

    INSERT INTO event
    (
        event_type_id
        , host_rider_id
        , host_org_id
        , title
        , description
        , house_rules
        , general_area
        , starts_at
        , ends_at
        , visibility
        , location_reveal_at
        , location_requires_rsvp
        , status
        , capacity
        , rsvp_closes_at
        , created_by
    )
    VALUES
    (
        v_type
        , CASE
            WHEN p_host_org_id IS NULL THEN me
          END
        , p_host_org_id
        , p_title
        , p_description
        , p_house_rules
        , p_general_area
        , p_starts_at
        , p_ends_at
        , p_visibility
        , p_location_reveal_at
        , p_location_requires_rsvp
        , CASE
            WHEN p_publish THEN CAST ( 'scheduled' AS event_status )
            ELSE 'draft'
          END
        , p_capacity
        , p_rsvp_closes_at
        , me
    )
    RETURNING *
    INTO e;

    IF p_spot_id IS NOT NULL
        OR p_place_name IS NOT NULL
    THEN
        INSERT INTO event_location
        (
            event_id
            , spot_id
            , place_name
            , address
            , latitude
            , longitude
            , meet_notes
            , route_url
        )
        VALUES
        (
            e.event_id
            , p_spot_id
            , COALESCE ( p_place_name, s.name )
            , COALESCE ( p_address, s.address )
            , COALESCE ( p_latitude, s.latitude )
            , COALESCE ( p_longitude, s.longitude )
            , p_meet_notes                                       -- spot notes stay private to the spot
            , p_route_url
        );
    END IF;

    INSERT INTO event_rsvp
    (
        event_id
        , rider_id
        , response
    )
    VALUES
    (
        e.event_id
        , me
        , 'going'
    );
    RETURN e;
END $$;

CREATE OR REPLACE FUNCTION public.fn_update_event
(
    p_event UUID
    , p_changes JSONB
)
RETURNS public.event
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
    me             UUID := fn_require_me();
    old            event;
    e              event;
    c              JSONB := COALESCE ( p_changes, CAST ( '{}' AS JSONB ) );
    loc            event_location;
    v_was          event_location;
    s              spot;
    v_spot_changed BOOLEAN := FALSE;
BEGIN
    SELECT *
    INTO old
    FROM event
    WHERE event_id = p_event
    FOR UPDATE;
    IF NOT FOUND
        OR NOT fn_can_manage_event(p_event, me)
    THEN
        RAISE EXCEPTION 'Event not found';
    END IF;
    IF old.status IN ('canceled', 'completed') THEN
        RAISE EXCEPTION 'This event is % and can''t be edited', old.status;
    END IF;
    IF COALESCE ( old.ends_at, old.starts_at + INTERVAL '12 hours' ) < NOW() THEN
        RAISE EXCEPTION 'This event is over and can''t be edited';
    END IF;

    e := old;
    IF c ? 'title' THEN
        e.title := c ->> 'title';
    END IF;
    IF c ? 'description' THEN
        e.description := NULLIF ( TRIM(c ->> 'description'), '' );
    END IF;
    IF c ? 'house_rules' THEN
        e.house_rules := NULLIF ( TRIM(c ->> 'house_rules'), '' );
    END IF;
    IF c ? 'general_area' THEN
        e.general_area := c ->> 'general_area';
    END IF;
    IF c ? 'area_place_id' THEN
        e.area_place_id := CAST ( c ->> 'area_place_id' AS INTEGER );
    END IF;
    IF c ? 'starts_at' THEN
        e.starts_at := CAST ( c ->> 'starts_at' AS TIMESTAMPTZ );
    END IF;
    IF c ? 'ends_at' THEN
        e.ends_at := CAST ( c ->> 'ends_at' AS TIMESTAMPTZ );
    END IF;
    IF c ? 'visibility' THEN
        e.visibility := CAST ( c ->> 'visibility' AS event_visibility );
    END IF;
    IF c ? 'location_reveal_at' THEN
        e.location_reveal_at := CAST ( c ->> 'location_reveal_at' AS TIMESTAMPTZ );
    END IF;
    IF c ? 'location_requires_rsvp' THEN
        e.location_requires_rsvp := COALESCE ( CAST ( c ->> 'location_requires_rsvp' AS BOOLEAN ), TRUE );
    END IF;
    IF c ? 'capacity' THEN
        e.capacity := CAST ( c ->> 'capacity' AS SMALLINT );
    END IF;
    IF c ? 'event_type_code' THEN
        SELECT event_type_id
        INTO e.event_type_id
        FROM event_type
        WHERE code = c ->> 'event_type_code';
        IF e.event_type_id IS NULL THEN
            RAISE EXCEPTION 'Unknown event type %', c ->> 'event_type_code';
        END IF;
    END IF;
    IF c ? 'publish'
        AND CAST ( c ->> 'publish' AS BOOLEAN )
        AND old.status = 'draft'
    THEN
        e.status := 'scheduled';
    END IF;

    IF e.visibility = 'org'
        AND e.host_org_id IS NULL
    THEN
        RAISE EXCEPTION 'Crew-only events have to be hosted as a crew';
    END IF;
    IF e.starts_at IS DISTINCT FROM old.starts_at
        AND e.starts_at < NOW() - INTERVAL '1 hour'
    THEN
        RAISE EXCEPTION 'Start time is in the past';
    END IF;

    UPDATE event
    SET
        title = e.title
        , description = e.description
        , house_rules = e.house_rules
        , general_area = e.general_area
        , area_place_id = e.area_place_id
        , event_type_id = e.event_type_id
        , starts_at = e.starts_at
        , ends_at = e.ends_at
        , visibility = e.visibility
        , location_reveal_at = e.location_reveal_at
        , location_requires_rsvp = e.location_requires_rsvp
        , capacity = e.capacity
        , status = e.status
    WHERE event_id = p_event
    RETURNING *
    INTO e;

    -- The spot.
    IF c ? 'spot'
        AND JSONB_TYPEOF(c -> 'spot') = 'null'
    THEN
        DELETE FROM event_location
        WHERE event_id = p_event;
        v_spot_changed := FOUND;
    ELSIF c ?| ARRAY['spot_id', 'place_name', 'address', 'latitude', 'longitude', 'meet_notes', 'route_url'] THEN
        SELECT *
        INTO loc
        FROM event_location
        WHERE event_id = p_event;
        IF NOT FOUND THEN
            loc.event_id := p_event;
        END IF;
        v_was := loc;
        IF c ? 'place_name' THEN
            loc.place_name := NULLIF ( TRIM(c ->> 'place_name'), '' );
        END IF;
        IF c ? 'address' THEN
            loc.address := NULLIF ( TRIM(c ->> 'address'), '' );
        END IF;
        IF c ? 'latitude' THEN
            loc.latitude := CAST ( c ->> 'latitude' AS NUMERIC );
        END IF;
        IF c ? 'longitude' THEN
            loc.longitude := CAST ( c ->> 'longitude' AS NUMERIC );
        END IF;
        IF c ? 'meet_notes' THEN
            loc.meet_notes := NULLIF ( TRIM(c ->> 'meet_notes'), '' );
        END IF;
        IF c ? 'route_url' THEN
            loc.route_url := NULLIF ( TRIM(c ->> 'route_url'), '' );
        END IF;

        -- A saved spot: one the host may use, and its place, address and pin come with it.
        -- Typing a different place unlinks the old spot (its permission no longer applies).
        IF c ? 'spot_id'
            AND JSONB_TYPEOF(c -> 'spot_id') <> 'null'
        THEN
            SELECT *
            INTO s
            FROM spot
            WHERE spot_id = CAST ( c ->> 'spot_id' AS UUID );
            IF NOT FOUND
                OR
                (
                    s.spot_id IS DISTINCT FROM v_was.spot_id
                    AND NOT fn_can_use_spot(s.spot_id, me, e.host_org_id)
                )
            THEN
                RAISE EXCEPTION 'Spot not found';
            END IF;
            loc.spot_id := s.spot_id;
            loc.place_name := s.name;
            loc.address := s.address;
            loc.latitude := s.latitude;
            loc.longitude := s.longitude;
        ELSIF c ? 'spot_id'
            OR (loc.place_name, loc.address, loc.latitude, loc.longitude)
                IS DISTINCT FROM
               (v_was.place_name, v_was.address, v_was.latitude, v_was.longitude)
        THEN
            loc.spot_id := NULL;
        END IF;
        loc.place_name := COALESCE ( loc.place_name, 'Spot' );

        INSERT INTO event_location
        (
            event_id
            , spot_id
            , place_name
            , address
            , latitude
            , longitude
            , meet_notes
            , route_url
        )
        VALUES
        (
            p_event
            , loc.spot_id
            , loc.place_name
            , loc.address
            , loc.latitude
            , loc.longitude
            , loc.meet_notes
            , loc.route_url
        )
        ON CONFLICT (event_id) DO UPDATE
        SET
            spot_id = EXCLUDED.spot_id
            , place_name = EXCLUDED.place_name
            , address = EXCLUDED.address
            , latitude = EXCLUDED.latitude
            , longitude = EXCLUDED.longitude
            , meet_notes = EXCLUDED.meet_notes
            , route_url = EXCLUDED.route_url
        WHERE
            (event_location.place_name, event_location.address, event_location.latitude,
             event_location.longitude, event_location.meet_notes)
                IS DISTINCT FROM
            (EXCLUDED.place_name, EXCLUDED.address, EXCLUDED.latitude, EXCLUDED.longitude, EXCLUDED.meet_notes)
            OR event_location.route_url IS DISTINCT FROM EXCLUDED.route_url
            OR event_location.spot_id IS DISTINCT FROM EXCLUDED.spot_id;
        v_spot_changed := FOUND;
    END IF;

    -- Side effects riders care about. Update text never contains the spot itself.
    IF e.starts_at IS DISTINCT FROM old.starts_at
        OR e.ends_at IS DISTINCT FROM old.ends_at
    THEN
        INSERT INTO event_update
        (
            event_id
            , posted_by
            , update_kind
            , body
        )
        VALUES
        (
            p_event
            , me
            , 'time_change'
            , 'The host changed the time — check the event for the new one.'
        );
    END IF;
    IF v_spot_changed
        AND old.status <> 'draft'
    THEN
        INSERT INTO event_update
        (
            event_id
            , posted_by
            , update_kind
            , body
        )
        VALUES
        (
            p_event
            , me
            , 'location_change'
            , 'The host changed the spot. If you can see it, check it again before you roll out.'
        );
    END IF;
    -- Tightening who can see it shouldn't kick out people already coming: they get invited.
    IF e.visibility IS DISTINCT FROM old.visibility THEN
        INSERT INTO event_invite
        (
            event_id
            , invited_rider_id
            , invited_by
        )
        SELECT
            p_event
            , event_rsvp.rider_id
            , me
        FROM event_rsvp
        WHERE
            event_rsvp.event_id = p_event
            AND event_rsvp.response IN ('going', 'maybe', 'waitlist')
            AND NOT fn_can_manage_event(p_event, event_rsvp.rider_id)
        ON CONFLICT (event_id, invited_rider_id) WHERE invited_rider_id IS NOT NULL
        DO UPDATE
        SET status = 'sent'
        WHERE event_invite.status = 'revoked';
    END IF;
    IF e.capacity IS DISTINCT FROM old.capacity THEN
        PERFORM fn_promote_waitlist(p_event);
    END IF;
    RETURN e;
END $$;

-- A rider a spot is shared with can see who shared it and who owns it (not the other way round:
-- sharing with someone doesn't open their profile to you).
CREATE OR REPLACE FUNCTION private.fn_can_see_rider
(
    p_target UUID
    , p_viewer UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private
AS $$
    SELECT
        CASE
            WHEN p_viewer IS NULL OR p_target IS NULL THEN FALSE
            WHEN p_target = p_viewer THEN TRUE
            WHEN fn_is_blocked(p_target, p_viewer) THEN FALSE
            ELSE
                -- friends, requests either way
                EXISTS
                (
                    SELECT 1
                    FROM connection
                    WHERE
                        connection.rider_low_id = LEAST(p_target, p_viewer)
                        AND connection.rider_high_id = GREATEST(p_target, p_viewer)
                )
                -- crew-mates / rode together
                OR fn_rode_with(p_target, p_viewer)
                -- in a conversation together
                OR EXISTS
                (
                    SELECT 1
                    FROM
                        conversation_member viewer
                        INNER JOIN conversation_member target USING (conversation_id)
                    WHERE
                        viewer.rider_id = p_viewer
                        AND target.rider_id = p_target
                )
                -- hosts an event I can see
                OR EXISTS
                (
                    SELECT 1
                    FROM event
                    WHERE
                        (
                            event.host_rider_id = p_target
                            OR event.created_by = p_target
                        )
                        AND fn_can_see_event(event.event_id, p_viewer)
                )
                -- on a guest list I'm allowed to see
                OR EXISTS
                (
                    SELECT 1
                    FROM event_rsvp
                    WHERE
                        event_rsvp.rider_id = p_target
                        AND fn_rsvp_visible(event_rsvp.event_id, p_target, p_viewer)
                )
                -- invited to an event I run
                OR EXISTS
                (
                    SELECT 1
                    FROM event_invite
                    WHERE
                        event_invite.invited_rider_id = p_target
                        AND fn_can_manage_event(event_invite.event_id, p_viewer)
                )
                -- on a crew roster I can see, or asking to join a crew I run
                OR EXISTS
                (
                    SELECT 1
                    FROM org_member
                    WHERE
                        org_member.rider_id = p_target
                        AND
                        (
                            (
                                org_member.status = 'active'
                                AND fn_org_roster_public(org_member.org_id)
                            )
                            OR fn_is_org_admin(org_member.org_id, p_viewer)
                        )
                )
                -- shared a saved spot with me (or owns one shared with me)
                OR EXISTS
                (
                    SELECT 1
                    FROM
                        spot_access
                        INNER JOIN spot ON spot.spot_id = spot_access.spot_id
                    WHERE
                        spot_access.rider_id = p_viewer
                        AND
                        (
                            spot_access.granted_by = p_target
                            OR spot.owner_rider_id = p_target
                        )
                )
        END;
$$;

-- -----------------------------------------------------------------------------
-- 11. Grants for the new API functions
-- -----------------------------------------------------------------------------
REVOKE EXECUTE ON FUNCTION
    public.fn_save_spot(TEXT, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, UUID, UUID)
    , public.fn_archive_spot(UUID, BOOLEAN)
    , public.fn_delete_spot(UUID, TEXT)
    , public.fn_record_spot_permission(UUID, TEXT, DATE, DATE, TEXT, TEXT, TEXT, TEXT)
    , public.fn_update_spot_permission(UUID, JSONB)
    , public.fn_revoke_spot_permission(UUID, TEXT)
    , public.fn_delete_spot_permission(UUID, TEXT)
    , public.fn_share_spot(UUID, UUID, UUID, TEXT)
    , public.fn_set_spot_host(UUID, UUID, BOOLEAN)
    , public.fn_remove_spot_access(UUID)
FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
    public.fn_save_spot(TEXT, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, UUID, UUID)
    , public.fn_archive_spot(UUID, BOOLEAN)
    , public.fn_delete_spot(UUID, TEXT)
    , public.fn_record_spot_permission(UUID, TEXT, DATE, DATE, TEXT, TEXT, TEXT, TEXT)
    , public.fn_update_spot_permission(UUID, JSONB)
    , public.fn_revoke_spot_permission(UUID, TEXT)
    , public.fn_delete_spot_permission(UUID, TEXT)
    , public.fn_share_spot(UUID, UUID, UUID, TEXT)
    , public.fn_set_spot_host(UUID, UUID, BOOLEAN)
    , public.fn_remove_spot_access(UUID)
TO authenticated;
