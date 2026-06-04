-- =============================================================================
-- Matsui Whisky Product Master — schema.sql
-- -----------------------------------------------------------------------------
-- Target  : SQLite 3.x (no external dependencies)
-- Purpose : A normalized (3NF) product master that can serve as a reliable
--           single source of truth (SSOT) for downstream consumers — including,
--           in the FUTURE, an AI agent. AI/RAG/LLM features are intentionally
--           OUT OF SCOPE here; this layer is the clean data foundation only.
--
-- Design principles
--   1. 3NF: every non-key column depends on the key, the whole key, and nothing
--      but the key. No transitive dependencies, no repeating groups.
--   2. products vs skus: `products` is the abstract expression (the "what");
--      `skus` is the physically sellable unit (the "how it is packaged").
--   3. ABV history is append-only: `skus` has NO abv column on purpose so that
--      a revision can never silently overwrite the previous value. The current
--      ABV is DERIVED (see view v_sku_current_abv).
--   4. Awards are a true many-to-many association between products and
--      competitions, carried by the `awards` associative entity.
--   5. i18n: human-facing product text lives in `product_translations`
--      (keyed by product + locale), never duplicated on `products`.
--   6. NULL is allowed for genuinely unknown facts (JAN code, price, ABV) so
--      the model never forces a fabricated value.
--
-- FK enforcement: SQLite requires `PRAGMA foreign_keys = ON;` PER CONNECTION.
-- init_db.py and src/app.py both set it. (A PRAGMA stored in the schema file
-- would not persist across connections, so it is set in application code.)
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. categories — controlled vocabulary for whisky TYPE (style)
--    e.g. Single Malt / Blended Malt (Pure Malt) / Blended.
--    Bilingual columns are intentional and 3NF-compliant: name_en and name_ja
--    each depend solely on category_id. A separate translation table would be
--    table-bloat for a tiny static lookup (see README "Scope decisions").
-- -----------------------------------------------------------------------------
CREATE TABLE categories (
    category_id   INTEGER PRIMARY KEY,
    code          TEXT    NOT NULL UNIQUE,          -- machine key, e.g. 'single_malt'
    name_en       TEXT    NOT NULL,                 -- canonical name, e.g. 'Single Malt Whisky' (v1.1: no compound strings)
    name_ja       TEXT,                             -- e.g. 'シングルモルトウイスキー'
    synonym_en    TEXT,                             -- searchable alias, e.g. 'Pure Malt' (v1.1: de-compounded from name)
    synonym_ja    TEXT,                             -- e.g. 'ピュアモルト'
    description   TEXT,
    created_at    TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- -----------------------------------------------------------------------------
-- 2. series — brand line / range master
--    e.g. The Kurayoshi (倉吉), The Matsui (松井), The Tottori (鳥取),
--         The San-in (山陰), The Daisen (大山).
-- -----------------------------------------------------------------------------
CREATE TABLE series (
    series_id        INTEGER PRIMARY KEY,
    code             TEXT    NOT NULL UNIQUE,       -- e.g. 'kurayoshi'
    name_en          TEXT    NOT NULL,             -- e.g. 'The Kurayoshi'
    name_ja          TEXT,                          -- e.g. '倉吉'
    description      TEXT,
    established_year INTEGER,                        -- nullable: unknown for some lines
    created_at       TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- -----------------------------------------------------------------------------
-- 3. competitions — recurring competition/event master (the EVENT, not a result)
--    The edition year lives on the award, because an event recurs annually.
--    e.g. World Whiskies Awards, San Francisco World Spirits Competition.
-- -----------------------------------------------------------------------------
CREATE TABLE competitions (
    competition_id INTEGER PRIMARY KEY,
    code           TEXT    NOT NULL UNIQUE,         -- e.g. 'wwa', 'sfwsc'
    name           TEXT    NOT NULL,                -- full official name
    organizer      TEXT,                            -- nullable
    country        TEXT,                            -- nullable
    description    TEXT,
    created_at     TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- -----------------------------------------------------------------------------
-- 4. products — the ABSTRACT product expression (language-neutral facts only)
--    Holds: brand line (series), whisky type (category), and intrinsic,
--    non-packaging attributes (cask type, age statement, status, flags).
--    Display NAMES are NOT stored here; they live in product_translations.
--    `slug` is the stable, language-neutral internal identifier.
-- -----------------------------------------------------------------------------
CREATE TABLE products (
    product_id   INTEGER PRIMARY KEY,
    series_id    INTEGER NOT NULL,
    category_id  INTEGER NOT NULL,
    slug         TEXT    NOT NULL UNIQUE,           -- e.g. 'the-kurayoshi-pure-malt'
    cask_type    TEXT,                              -- finishing cask / base wood ONLY (e.g. 'Sherry Cask','White Oak'). Nullable. (v1.1: process values removed)
    is_peated    INTEGER NOT NULL DEFAULT 0 CHECK (is_peated IN (0, 1)), -- process attribute (v1.1: extracted from cask_type). Lightweight "cask_type + attribute" pattern, not a new table.
    age_years    INTEGER,                           -- age statement; NULL = NAS (No Age Statement)
    is_limited   INTEGER NOT NULL DEFAULT 0 CHECK (is_limited IN (0, 1)),
    status       TEXT    NOT NULL DEFAULT 'active'
                         CHECK (status IN ('active', 'discontinued', 'sold_out')),
    created_at   TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at   TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (series_id)   REFERENCES series (series_id)       ON DELETE RESTRICT,
    FOREIGN KEY (category_id) REFERENCES categories (category_id) ON DELETE RESTRICT,
    CHECK (age_years IS NULL OR age_years > 0)
);

-- -----------------------------------------------------------------------------
-- 5. product_translations — per-locale, human-facing text for a product.
--    References products (NOT itself). Composite PK (product_id, locale)
--    guarantees exactly one row per language and makes locales extensible
--    (add 'zh', 'fr', ... without schema change).
-- -----------------------------------------------------------------------------
CREATE TABLE product_translations (
    product_id    INTEGER NOT NULL,
    locale        TEXT    NOT NULL,                 -- BCP-47-ish, e.g. 'en', 'ja'
    name          TEXT    NOT NULL,                 -- display name in this locale
    description   TEXT,
    tasting_notes TEXT,
    created_at    TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (product_id, locale),
    FOREIGN KEY (product_id) REFERENCES products (product_id) ON DELETE CASCADE
);

-- -----------------------------------------------------------------------------
-- 6. skus — the physically sellable unit (package) of a product.
--    One product → many SKUs (e.g. 700ml, 200ml mini, gift box).
--    Holds packaging-level facts: volume, JAN code, price, lifecycle.
--    NOTE: there is deliberately NO abv column here — see abv_revisions.
--    jan_code / list_price_jpy are NULLable: unknown facts stay NULL, never faked.
-- -----------------------------------------------------------------------------
CREATE TABLE skus (
    sku_id         INTEGER PRIMARY KEY,
    product_id     INTEGER NOT NULL,
    sku_code       TEXT    UNIQUE,                  -- internal SKU code (nullable, unique when present)
    jan_code       TEXT    UNIQUE,                  -- JAN/EAN barcode (nullable; unknown -> NULL)
    package_type   TEXT    NOT NULL DEFAULT 'Bottle', -- 'Bottle' | 'Mini' | 'Gift Box' ...
    volume_ml      INTEGER,                         -- e.g. 700, 200 (nullable if unknown)
    list_price_jpy INTEGER,                         -- reference price in JPY; tax basis documented in README (nullable; unknown -> NULL)
    is_active      INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
    released_on    TEXT,                            -- ISO date (nullable)
    created_at     TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at     TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (product_id) REFERENCES products (product_id) ON DELETE CASCADE,
    CHECK (volume_ml      IS NULL OR volume_ml      > 0),
    CHECK (list_price_jpy IS NULL OR list_price_jpy >= 0)
);

-- -----------------------------------------------------------------------------
-- 7. abv_revisions — APPEND-ONLY history of a SKU's alcohol-by-volume (ABV).
--    Every change inserts a new row; nothing is ever updated/overwritten.
--    The CURRENT ABV is the row with the latest effective_date (see view below).
--    Tied to SKU (not product) so a package-specific spec can never force a
--    breaking schema change later — the most future-proof placement.
--    UNIQUE (sku_id, effective_date): one ABV value per effective date per SKU.
-- -----------------------------------------------------------------------------
CREATE TABLE abv_revisions (
    revision_id    INTEGER PRIMARY KEY,
    sku_id         INTEGER NOT NULL,
    abv            REAL    NOT NULL CHECK (abv > 0 AND abv <= 100), -- percent, e.g. 43.0
    effective_date TEXT    NOT NULL,                -- ISO date this ABV took effect
    reason         TEXT,                            -- e.g. 'Initial release', 'Reformulation'
    created_at     TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (sku_id, effective_date),
    FOREIGN KEY (sku_id) REFERENCES skus (sku_id) ON DELETE CASCADE
);

-- -----------------------------------------------------------------------------
-- 8. awards — associative entity for the products <-> competitions M:N relation.
--    A product wins a result (rank) at a competition in a given edition year.
--    Awards attach to the PRODUCT (the expression that was judged), not a SKU.
--    UNIQUE guard prevents accidental duplicate entries.
-- -----------------------------------------------------------------------------
CREATE TABLE awards (
    award_id       INTEGER PRIMARY KEY,
    product_id     INTEGER NOT NULL,
    competition_id INTEGER NOT NULL,
    award_year     INTEGER NOT NULL CHECK (award_year BETWEEN 1900 AND 2100),
    rank           TEXT    NOT NULL,                -- 'Gold','Double Gold','Silver','Bronze','Category Winner',...
    score          INTEGER,                         -- nullable points (e.g. 95)
    note           TEXT,                            -- e.g. 'Country Winner', 'Chairman's Trophy'
    created_at     TEXT    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (product_id, competition_id, award_year, rank),
    FOREIGN KEY (product_id)     REFERENCES products (product_id)         ON DELETE CASCADE,
    FOREIGN KEY (competition_id) REFERENCES competitions (competition_id) ON DELETE RESTRICT
);

-- =============================================================================
-- Indexes — support the FK joins and the typical access paths used by the UI.
-- (PK and UNIQUE columns are already indexed by SQLite automatically.)
-- =============================================================================
CREATE INDEX idx_products_series     ON products (series_id);
CREATE INDEX idx_products_category   ON products (category_id);
CREATE INDEX idx_skus_product        ON skus (product_id);
CREATE INDEX idx_abv_rev_sku         ON abv_revisions (sku_id);
CREATE INDEX idx_abv_rev_sku_date    ON abv_revisions (sku_id, effective_date);
CREATE INDEX idx_awards_product      ON awards (product_id);
CREATE INDEX idx_awards_competition  ON awards (competition_id);
CREATE INDEX idx_awards_year         ON awards (award_year);
CREATE INDEX idx_ptrans_locale       ON product_translations (locale);

-- =============================================================================
-- Views — convenience read models. They make the "current ABV is DERIVED, not
-- stored" rule concrete and keep the Streamlit UI to simple SELECTs.
--
-- Drop-then-create so this file is IDEMPOTENT: the view definitions always match
-- this source of truth, even if schema.sql is re-applied to an existing DB
-- (SQLite has no CREATE OR REPLACE VIEW). Drop in reverse-dependency order —
-- v_sku_detail depends on v_sku_current_abv.
-- =============================================================================
DROP VIEW IF EXISTS v_sku_detail;
DROP VIEW IF EXISTS v_product_catalog;
DROP VIEW IF EXISTS v_sku_current_abv;

-- Current ABV per SKU = the latest revision by effective_date (append-only).
CREATE VIEW v_sku_current_abv AS
SELECT ar.sku_id,
       ar.abv            AS current_abv,
       ar.effective_date AS abv_effective_date
FROM abv_revisions ar
JOIN (
    SELECT sku_id, MAX(effective_date) AS max_date
    FROM abv_revisions
    GROUP BY sku_id
) latest
  ON latest.sku_id = ar.sku_id
 AND latest.max_date = ar.effective_date;

-- Product catalog: product joined to its series, category, and EN/JA names.
CREATE VIEW v_product_catalog AS
SELECT p.product_id,
       p.slug,
       p.cask_type,
       p.is_peated,
       p.age_years,
       p.is_limited,
       p.status,
       s.code    AS series_code,
       s.name_en AS series_en,
       s.name_ja AS series_ja,
       c.code    AS category_code,
       c.name_en AS category_en,
       c.name_ja AS category_ja,
       c.synonym_en AS category_synonym_en,
       c.synonym_ja AS category_synonym_ja,
       te.name   AS name_en,
       tj.name   AS name_ja
FROM products p
JOIN series s            ON s.series_id   = p.series_id
JOIN categories c        ON c.category_id = p.category_id
LEFT JOIN product_translations te ON te.product_id = p.product_id AND te.locale = 'en'
LEFT JOIN product_translations tj ON tj.product_id = p.product_id AND tj.locale = 'ja';

-- SKU detail: packaging facts + the derived current ABV (LEFT JOIN -> NULL if
-- no ABV history exists yet, which is the correct "unknown" representation).
CREATE VIEW v_sku_detail AS
SELECT k.sku_id,
       k.product_id,
       k.sku_code,
       k.jan_code,
       k.package_type,
       k.volume_ml,
       k.list_price_jpy,
       k.is_active,
       k.released_on,
       ca.current_abv,
       ca.abv_effective_date
FROM skus k
LEFT JOIN v_sku_current_abv ca ON ca.sku_id = k.sku_id;
