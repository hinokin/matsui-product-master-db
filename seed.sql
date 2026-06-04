-- =============================================================================
-- Matsui Whisky Product Master — seed.sql
-- -----------------------------------------------------------------------------
-- Data provenance (all PUBLIC sources, retrieved 2026-06):
--   * Company profile : https://matsuiwhisky.com/company/corporate/
--   * Awards (full)   : https://matsuiwhisky.com/en/company/awards/
--   * Lineup & prices : https://matsuiwhisky-store.com/collections/whiskey
--
-- Data honesty rules applied here:
--   * Unknown JAN codes      -> NULL   (never fabricated)
--   * Unknown / variable price-> NULL
--   * ABV values are from public product listings and REQUIRE verification
--     against official spec sheets (see README "Assumptions").
--   * Two ABV revisions are explicitly labelled SYNTHETIC. They exist only to
--     demonstrate the append-only history mechanism and must not be treated as
--     fact (see README "Assumptions").
--   * Prices are public retail prices in JPY (tax-included) as published on the
--     official online store, 2026-06. Normalizing the tax basis is a documented
--     pending data-governance task (see README).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- categories — whisky type (style)
-- -----------------------------------------------------------------------------
-- v1.1 (post-audit): name_en/name_ja are now single canonical strings (no
-- parenthetical compounds, consistent 'Whisky' suffix); the "Pure Malt" alias
-- is preserved in synonym_en/ja so it stays searchable.
INSERT INTO categories (category_id, code, name_en, name_ja, synonym_en, synonym_ja, description) VALUES
 (1, 'single_malt',  'Single Malt Whisky',   'シングルモルトウイスキー',     NULL,        NULL,           'Malt whisky from a single distillery.'),
 (2, 'blended_malt', 'Blended Malt Whisky',  'ブレンデッドモルトウイスキー', 'Pure Malt', 'ピュアモルト', 'A blend of malt whiskies. Marketed by Matsui as "Pure Malt".'),
 (3, 'blended',      'Blended Whisky',       'ブレンデッドウイスキー',       NULL,        NULL,           'A blend of malt and grain whiskies.');

-- -----------------------------------------------------------------------------
-- series — brand lines
-- -----------------------------------------------------------------------------
INSERT INTO series (series_id, code, name_en, name_ja, description, established_year) VALUES
 (1, 'kurayoshi', 'The Kurayoshi', '倉吉', 'Flagship malt range named after the city of Kurayoshi, Tottori.', NULL),
 (2, 'matsui',    'The Matsui',    '松井', 'Single malt range distilled at the Kurayoshi Distillery.',        NULL),
 (3, 'tottori',   'The Tottori',   '鳥取', 'Blended whisky range named after Tottori Prefecture.',            NULL),
 (4, 'sanin',     'The San-in',    '山陰', 'Blended whisky range named after the San-in region.',             NULL),
 (5, 'daisen',    'The Daisen',    '大山', 'Cask-finished range named after Mt. Daisen.',                     NULL);

-- -----------------------------------------------------------------------------
-- competitions — recurring events (edition year lives on the award row)
-- -----------------------------------------------------------------------------
INSERT INTO competitions (competition_id, code, name, organizer, country) VALUES
 (1, 'wwa',   'World Whiskies Awards',                     'The Whisky Magazine',        'United Kingdom'),
 (2, 'sfwsc', 'San Francisco World Spirits Competition',   'The Tasting Alliance',       'United States'),
 (3, 'isc',   'International Spirits Challenge',            'ISC',                        'United Kingdom'),
 (4, 'iwsc',  'International Wine & Spirit Competition',    'IWSC',                       'United Kingdom'),
 (5, 'jmwb',  'Jim Murray''s Whisky Bible Awards',         'Jim Murray',                 'United Kingdom'),
 (6, 'usc',   'Ultimate Spirits Challenge',                'Ultimate Beverage Challenge','United States');

-- -----------------------------------------------------------------------------
-- products — abstract expressions (names live in product_translations)
--   age_years: NULL = No Age Statement (NAS)
-- -----------------------------------------------------------------------------
INSERT INTO products (product_id, series_id, category_id, slug, cask_type, age_years, is_limited, status) VALUES
 (1,  1, 2, 'the-kurayoshi-pure-malt',        'White Oak',          NULL, 0, 'active'),
 (2,  1, 2, 'the-kurayoshi-sherry-cask',      'Sherry Cask',        NULL, 0, 'active'),
 (3,  1, 2, 'the-kurayoshi-8y',               'White Oak',          8,    0, 'active'),
 (4,  1, 2, 'the-kurayoshi-12y',              'White Oak',          12,   0, 'sold_out'),
 (5,  1, 2, 'the-kurayoshi-18y',              'White Oak',          18,   0, 'active'),
 (6,  1, 1, 'the-kurayoshi-single-malt',      'White Oak',          NULL, 1, 'active'),
 (7,  2, 1, 'the-matsui-sakura-cask',         'Sakura Cask',        NULL, 0, 'active'),
 (8,  2, 1, 'the-matsui-mizunara-cask',       'Mizunara Cask',      NULL, 0, 'active'),
 (9,  2, 1, 'the-matsui-the-peated',          NULL,                 NULL, 0, 'active'),  -- v1.1: 'Peated' moved to is_peated (see UPDATE below)
 (10, 3, 3, 'the-tottori',                    NULL,                 NULL, 0, 'active'),
 (11, 3, 3, 'the-tottori-ex-bourbon-barrel',  'Ex-Bourbon Barrel',  NULL, 0, 'active'),
 (12, 4, 3, 'the-sanin',                      NULL,                 NULL, 0, 'active'),
 (13, 4, 3, 'the-sanin-ex-bourbon-barrel',    'Ex-Bourbon Barrel',  NULL, 0, 'active'),
 (14, 5, 3, 'the-daisen-mizunara-cask',       'Mizunara Cask',      NULL, 0, 'active'),
 (15, 5, 3, 'the-daisen-sakura-cask',         'Sakura Cask',        NULL, 0, 'active'),
 (16, 5, 3, 'the-daisen-red-wine-cask',       'Red Wine Cask',      NULL, 0, 'active'),
 (17, 5, 3, 'the-daisen-sherry-cask',         'Sherry Cask',        NULL, 0, 'active');

-- v1.1 (post-audit): 'Peated' is a PROCESS, not a cask. It was removed from
-- cask_type above and is recorded here via the is_peated flag. Done as a single
-- UPDATE so the INSERT block above stays untouched (default is_peated = 0).
UPDATE products SET is_peated = 1 WHERE slug = 'the-matsui-the-peated';

-- -----------------------------------------------------------------------------
-- product_translations — EN + JA display text (descriptions from public info)
-- -----------------------------------------------------------------------------
INSERT INTO product_translations (product_id, locale, name, description) VALUES
 (1,  'en', 'The Kurayoshi Pure Malt',          'Pure malt (blended malt) whisky matured in white oak casks.'),
 (1,  'ja', '倉吉 ピュアモルト',                  '倉吉蒸溜所のモルト原酒をブレンドしたピュアモルト。ホワイトオーク樽熟成。'),
 (2,  'en', 'The Kurayoshi Sherry Cask',        'Pure malt whisky finished in sherry casks.'),
 (2,  'ja', '倉吉 シェリーカスク',               'シェリー樽で仕上げたピュアモルトウイスキー。'),
 (3,  'en', 'The Kurayoshi 8 Years Old',        'Pure malt whisky with an 8-year age statement.'),
 (3,  'ja', '倉吉 8年',                          '8年熟成のピュアモルトウイスキー。'),
 (4,  'en', 'The Kurayoshi 12 Years Old',       'Pure malt whisky with a 12-year age statement.'),
 (4,  'ja', '倉吉 12年',                         '12年熟成のピュアモルトウイスキー。'),
 (5,  'en', 'The Kurayoshi 18 Years Old',       'Pure malt whisky with an 18-year age statement.'),
 (5,  'ja', '倉吉 18年',                         '18年熟成のピュアモルトウイスキー。'),
 (6,  'en', 'The Kurayoshi Single Malt',        'Single malt whisky distilled at the Kurayoshi Distillery (limited distribution).'),
 (6,  'ja', '倉吉 シングルモルト',                '倉吉蒸溜所で蒸溜されたシングルモルト（限定流通）。'),
 (7,  'en', 'The Matsui Sakura Cask',           'Single malt finished in Japanese cherry (sakura) wood casks.'),
 (7,  'ja', '松井 シングルモルト 桜カスク',       '桜の木樽で仕上げたシングルモルトウイスキー。'),
 (8,  'en', 'The Matsui Mizunara Cask',         'Single malt finished in Japanese oak (mizunara) casks.'),
 (8,  'ja', '松井 シングルモルト ミズナラカスク', 'ミズナラ樽で仕上げたシングルモルトウイスキー。'),
 (9,  'en', 'The Matsui Peated',                'Peated single malt whisky.'),
 (9,  'ja', '松井 シングルモルト ピーテッド',     'ピートを効かせたシングルモルトウイスキー。'),
 (10, 'en', 'The Tottori',                      'Blended whisky (Gold Label).'),
 (10, 'ja', '鳥取 ブレンデッドウイスキー ゴールドラベル', 'ブレンデッドウイスキー（ゴールドラベル）。'),
 (11, 'en', 'The Tottori Ex-Bourbon Barrel',    'Blended whisky matured in ex-bourbon barrels (Silver Label).'),
 (11, 'ja', '鳥取 バーボンバレル',              'バーボン樽で熟成したブレンデッドウイスキー（シルバーラベル）。'),
 (12, 'en', 'The San-in',                       'Blended whisky named after the San-in region.'),
 (12, 'ja', '山陰 ブレンデッドウイスキー',       '山陰地方の名を冠したブレンデッドウイスキー。'),
 (13, 'en', 'The San-in Ex-Bourbon Barrel',     'Blended whisky matured in ex-bourbon barrels.'),
 (13, 'ja', '山陰 バーボンバレル',              'バーボン樽で熟成したブレンデッドウイスキー。'),
 (14, 'en', 'The Daisen Mizunara Cask',         'Cask-finished whisky (mizunara).'),
 (14, 'ja', '大山 ミズナラカスク',              'ミズナラ樽で仕上げたウイスキー。'),
 (15, 'en', 'The Daisen Sakura Cask',           'Cask-finished whisky (sakura).'),
 (15, 'ja', '大山 桜カスク',                    '桜樽で仕上げたウイスキー。'),
 (16, 'en', 'The Daisen Red Wine Cask',         'Cask-finished whisky (red wine).'),
 (16, 'ja', '大山 赤ワインカスク',              '赤ワイン樽で仕上げたウイスキー。'),
 (17, 'en', 'The Daisen Sherry Cask',           'Cask-finished whisky (sherry).'),
 (17, 'ja', '大山 シェリーカスク',              'シェリー樽で仕上げたウイスキー。');

-- -----------------------------------------------------------------------------
-- skus — physically sellable units. One product can have many SKUs.
--   jan_code: NULL for all rows (not publicly available — pending acquisition).
--   list_price_jpy: NULL where price is not publicly fixed (limited/premium).
--   Multi-SKU products demonstrate the products↔skus 1:N separation:
--     product 1 (700ml + 200ml), 3 (700ml + 200ml), 5 (700ml + Gift Box),
--     10 (700ml + 200ml).
-- -----------------------------------------------------------------------------
INSERT INTO skus (sku_id, product_id, sku_code, jan_code, package_type, volume_ml, list_price_jpy, is_active, released_on) VALUES
 (1,  1,  'KUR-PM-700',    NULL, 'Bottle',   700,  3960, 1, NULL),
 (2,  1,  'KUR-PM-200',    NULL, 'Mini',     200,  NULL, 1, NULL),
 (3,  2,  'KUR-SC-700',    NULL, 'Bottle',   700,  4400, 1, NULL),
 (4,  3,  'KUR-08-700',    NULL, 'Bottle',   700,  8250, 1, NULL),
 (5,  3,  'KUR-08-200',    NULL, 'Mini',     200,  NULL, 1, NULL),
 (6,  4,  'KUR-12-700',    NULL, 'Bottle',   700, 11000, 0, NULL),  -- sold out
 (7,  5,  'KUR-18-700',    NULL, 'Bottle',   700, 27500, 1, NULL),
 (8,  5,  'KUR-18-700-GB', NULL, 'Gift Box', 700,  NULL, 1, NULL),
 (9,  6,  'KUR-SM-700',    NULL, 'Bottle',   700,  NULL, 1, NULL),  -- limited distribution
 (10, 7,  'MAT-SAK-700',   NULL, 'Bottle',   700,  NULL, 1, NULL),
 (11, 8,  'MAT-MIZ-700',   NULL, 'Bottle',   700,  NULL, 1, NULL),
 (12, 9,  'MAT-PEA-700',   NULL, 'Bottle',   700,  NULL, 1, NULL),
 (13, 10, 'TOT-GD-700',    NULL, 'Bottle',   700,  2530, 1, NULL),
 (14, 10, 'TOT-GD-200',    NULL, 'Mini',     200,  NULL, 1, NULL),
 (15, 11, 'TOT-EB-700',    NULL, 'Bottle',   700,  2310, 1, NULL),
 (16, 12, 'SAN-BL-700',    NULL, 'Bottle',   700,  1595, 1, NULL),
 (17, 13, 'SAN-EB-700',    NULL, 'Bottle',   700,  2530, 1, NULL),
 (18, 14, 'DAI-MIZ-500',   NULL, 'Bottle',   500,  1980, 1, NULL),
 (19, 15, 'DAI-SAK-500',   NULL, 'Bottle',   500,  1980, 1, NULL),
 (20, 16, 'DAI-RW-500',    NULL, 'Bottle',   500,  1980, 1, NULL),
 (21, 17, 'DAI-SH-500',    NULL, 'Bottle',   500,  2750, 1, NULL);

-- -----------------------------------------------------------------------------
-- abv_revisions — APPEND-ONLY ABV history (current ABV = latest effective_date).
--   One "Initial release" revision per SKU (ABV from public listings; verify).
--   effective_date for the initial revision is approximate (see README).
--   Mini/Gift-Box SKUs share the parent ABV and get their own initial row.
-- -----------------------------------------------------------------------------
INSERT INTO abv_revisions (sku_id, abv, effective_date, reason) VALUES
 (1,  43.0, '2017-01-01', 'Initial release'),
 (2,  43.0, '2017-01-01', 'Initial release'),
 (3,  43.0, '2017-01-01', 'Initial release'),
 (4,  43.0, '2017-01-01', 'Initial release'),
 (5,  43.0, '2017-01-01', 'Initial release'),
 (6,  43.0, '2017-01-01', 'Initial release'),
 (7,  50.0, '2017-01-01', 'Initial release'),
 (8,  50.0, '2017-01-01', 'Initial release'),
 (9,  43.0, '2017-01-01', 'Initial release'),
 (10, 48.0, '2018-01-01', 'Initial release'),
 (11, 48.0, '2018-01-01', 'Initial release'),
 (12, 48.0, '2018-01-01', 'Initial release'),
 (13, 43.0, '2018-01-01', 'Initial release'),
 (14, 43.0, '2018-01-01', 'Initial release'),
 (15, 43.0, '2018-01-01', 'Initial release'),
 (16, 40.0, '2018-01-01', 'Initial release'),
 (17, 43.0, '2018-01-01', 'Initial release'),
 (18, 48.0, '2021-01-01', 'Initial release'),
 (19, 48.0, '2021-01-01', 'Initial release'),
 (20, 48.0, '2021-01-01', 'Initial release'),
 (21, 48.0, '2021-01-01', 'Initial release');

-- --- SYNTHETIC revisions (NOT FACT) ------------------------------------------
-- The two rows below are illustrative only. They demonstrate that a later
-- revision is APPENDED (never overwrites the earlier value) and that the
-- "current ABV" view returns the latest one while history is preserved.
-- Verify/remove before using this data for any real purpose. (See README.)
INSERT INTO abv_revisions (sku_id, abv, effective_date, reason) VALUES
 (16, 38.0, '2022-04-01', 'SYNTHETIC reformulation example (not fact) — demonstrates append-only history'),
 (17, 40.0, '2022-04-01', 'SYNTHETIC reformulation example (not fact) — demonstrates append-only history');

-- -----------------------------------------------------------------------------
-- awards — products <-> competitions (M:N). Curated subset of the public
-- awards list (whisky products only). Every product has >=1 award; all 6
-- competitions and years 2019–2026 are represented.
--   competition_id: 1=WWA 2=SFWSC 3=ISC 4=IWSC 5=Jim Murray 6=USC
-- -----------------------------------------------------------------------------
INSERT INTO awards (product_id, competition_id, award_year, rank, score, note) VALUES
 -- The Kurayoshi 18 Years (5)
 (5,  2, 2023, 'Double Gold',                  NULL, NULL),
 (5,  2, 2024, 'Double Gold',                  NULL, NULL),
 (5,  1, 2021, 'Category Winner',              NULL, 'Country Winner'),
 (5,  5, 2022, 'Japanese Whisky of the Year',  NULL, NULL),
 (5,  1, 2026, 'Gold',                         NULL, NULL),
 (5,  4, 2021, 'Gold',                         95,   NULL),
 -- The Kurayoshi 12 Years (4)
 (4,  1, 2024, 'Silver',                       NULL, NULL),
 (4,  1, 2021, 'Category Winner',              NULL, NULL),
 (4,  1, 2026, 'Gold',                         NULL, NULL),
 (4,  2, 2022, 'Double Gold',                  NULL, NULL),
 -- The Kurayoshi 8 Years (3)
 (3,  1, 2019, 'Category Winner',              NULL, NULL),
 (3,  2, 2022, 'Double Gold',                  NULL, NULL),
 (3,  1, 2026, 'Bronze',                       NULL, NULL),
 -- The Kurayoshi Pure Malt = "The Kurayoshi" (1)
 (1,  1, 2024, 'Gold',                         NULL, 'Category Winner'),
 (1,  2, 2022, 'Double Gold',                  NULL, NULL),
 (1,  4, 2021, 'Gold',                         96,   NULL),
 (1,  3, 2023, 'Silver',                       NULL, NULL),
 -- The Kurayoshi Sherry Cask (2)
 (2,  2, 2022, 'Double Gold',                  NULL, NULL),
 (2,  2, 2023, 'Gold',                         NULL, NULL),
 (2,  1, 2024, 'Bronze',                       NULL, NULL),
 -- The Kurayoshi Single Malt (6)
 (6,  3, 2024, 'Silver',                       NULL, NULL),
 (6,  4, 2024, 'Gold',                         95,   NULL),
 -- The Matsui Sakura Cask (7)
 (7,  1, 2023, 'Gold',                         NULL, 'Category Winner'),
 (7,  2, 2024, 'Double Gold',                  NULL, NULL),
 (7,  5, 2022, 'Japanese Single Malt of the Year', NULL, NULL),
 (7,  6, 2022, 'Chairman''s Trophy',           97,   NULL),
 -- The Matsui Mizunara Cask (8)
 (8,  2, 2023, 'Gold',                         NULL, NULL),
 (8,  2, 2024, 'Gold',                         NULL, NULL),
 (8,  5, 2020, 'Japanese Single Malt of the Year', NULL, NULL),
 (8,  6, 2020, 'Chairman''s Trophy',           97,   NULL),
 -- The Matsui The Peated (9)
 (9,  2, 2020, 'Gold',                         NULL, NULL),
 (9,  2, 2022, 'Double Gold',                  NULL, NULL),
 -- The Tottori (10)
 (10, 2, 2022, 'Double Gold',                  NULL, NULL),
 (10, 2, 2024, 'Gold',                         NULL, NULL),
 -- The Tottori Ex-Bourbon Barrel (11)
 (11, 2, 2022, 'Gold',                         NULL, NULL),
 (11, 2, 2024, 'Silver',                       NULL, NULL),
 -- The San-in (12)
 (12, 3, 2020, 'Gold',                         NULL, NULL),
 (12, 3, 2023, 'Gold',                         NULL, NULL),
 (12, 2, 2025, 'Gold',                         NULL, NULL),
 -- The San-in Ex-Bourbon Barrel (13)
 (13, 3, 2021, 'Gold',                         NULL, NULL),
 -- The Daisen Mizunara Cask (14)
 (14, 1, 2025, 'Gold',                         NULL, NULL),
 -- The Daisen Sakura Cask (15)
 (15, 3, 2026, 'Silver',                       NULL, NULL),
 -- The Daisen Red Wine Cask (16)
 (16, 4, 2024, 'Silver',                       93,   NULL),
 (16, 3, 2025, 'Silver',                       NULL, NULL),
 -- The Daisen Sherry Cask (17)
 (17, 3, 2026, 'Gold',                         NULL, NULL);
