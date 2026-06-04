# Matsui Whisky — Product Master DB

> 松井酒造17銘柄の商品データを、AI・システムが確実に引ける正規化DB（SQLite / 3NF）に整えた **Single Source of Truth**。

A normalized SSOT for a real, messy public catalog — same expression in multiple volumes,
EN/JA name drift, ABV that changes over time. **This is the clean data layer; an AI agent / RAG sits *on top of* it, never inside.**

---

## Scale / Proof
`8 tables` · `3 views` · **17 products · 21 SKUs · 45 awards · 6 competitions · 34 translations · 23 ABV revisions** · **FK integrity: OK** (printed by `init_db.py`)
Whisky line is 100% public-data-grounded; the only synthetic rows (2 ABV revisions) are labelled in `seed.sql`.

## Tech Stack
`SQLite (3NF)` · `Python` (rebuild/seed) · `Streamlit` (read-only UI) — **no LLM, no ORM: plain SQL + views.**

## Key Design Decisions
1. **ABV is not a column on the SKU.** It lives in an **append-only `abv_revisions` table**; the current value is **derived via `v_sku_current_abv`** — a reformulation never overwrites history. *Verified: San-in keeps both 40.0 → 38.0.*
2. **`products` (abstract expression) and `skus` (sellable package) are split.** One expression maps to 700ml + 200ml + gift-box with zero duplication. *Verified: 4 products carry multiple SKUs.*
3. **Display names live only in `product_translations` (`product_id`, `locale`).** Adding `zh`/`ko`/`fr` is data, not a schema change.
4. **`awards` is an associative entity** (products ⨯ competitions, M:N) with a `UNIQUE` guard + year / rank / score payload.
5. **The UI reads only from 3 views** (`v_sku_current_abv`, `v_product_catalog`, `v_sku_detail`) — read model isolated; queries stay plain SELECTs.

> **Trade-off:** ABV is attached to the *most granular* entity (SKU) on purpose. A product-level reformulation just writes one revision per SKU (non-breaking); a future *package-specific* ABV would have **broken** a product-level design.

## Schema / Architecture
```mermaid
erDiagram
    categories   ||--o{ products             : classifies
    series       ||--o{ products             : groups
    products     ||--o{ product_translations : "localized by"
    products     ||--o{ skus                 : "packaged as"
    skus         ||--o{ abv_revisions        : "ABV history (append-only)"
    products     ||--o{ awards               : wins
    competitions ||--o{ awards               : "awarded at"
```

| Table | Responsibility | Key choice |
|---|---|---|
| `categories` | Whisky classification (Single Malt / Blended Malt / Blended) | Controlled vocab + `synonym_en/ja` (keeps "Pure Malt" searchable) |
| `series` | Brand line (Kurayoshi / Matsui / Tottori / San-in / Daisen) | Umbrella "Matsui Whisky" = documented logical layer (no table) |
| `products` | Abstract expression (cask, age, `is_peated`). No display name. | `slug` = language-neutral ID |
| `product_translations` | Per-locale name/description, PK `(product_id, locale)` | i18n = data, zero schema change |
| `skus` | Physical sellable unit (volume, JAN, price, lifecycle) | **No `abv` column** (see Decision 1) |
| `abv_revisions` | Append-only ABV history | Current value is *derived* |
| `competitions` | Recurring event (WWA, SFWSC…); year on the award | — |
| `awards` | products ⨯ competitions (M:N) | `UNIQUE` guard + year/rank/score |

**Scope note:** `categories` currently models *whisky* classification only. Extending to gin / shochu / umeshu needs a parent `product_class` level — deliberately deferred to v2.
**v1.1 (post-audit, non-breaking):** cask-vs-process split via `is_peated`, de-compounded categories + searchable synonyms, brand hierarchy as a logical layer. No new tables. → [docs/adr-001-post-audit-revision.md](docs/adr-001-post-audit-revision.md)

## Quick Proof
```bash
pip install -r requirements.txt
python init_db.py        # rebuilds DB from scratch, prints row counts + FK check
streamlit run src/app.py
```

Built data/matsui_master.db

✔ Build: SUCCESS
✔ Tables: 8
✔ Views: 3
✔ FK integrity: OK (0 violations via PRAGMA foreign_key_check)

FK integrity: OK
> If `python` maps to Python 2, use `python3`.

## Verified Read Model: UI Screens
The read-only Streamlit UI runs entirely on the 3 views (Decision 5) — List / Search / Detail, bilingual EN/JA.

**一覧 / Product List**
![Product List](01_ui_list.png)

**検索 / Search** (keyword `倉吉`)
![Search View](02_ui_search_kurayoshi.png)

**詳細 / Detail** (The Kurayoshi 18 Years Old)
![Detail View](03ui_detail_kurayoshi_18yo.png)

## Use Case
- Deterministic product lookup (ABV, SKU, awards)
- Multilingual catalog retrieval (EN/JA)
- Structured dataset for downstream AI systems (RAG / agents)
- Audit-friendly product history (ABV revisions, awards)

---

<details>
<summary><b>Facts vs. Hypotheses (problem framing — kept honest)</b></summary>

**Facts (public, retrieved 2026-06):**
- 松井酒造合名会社, founded 1910, HQ Kurayoshi (Tottori), operates Kurayoshi Distillery — [corporate](https://matsuiwhisky.com/company/corporate/)
- 17 whisky expressions / 5 brand lines, public retail prices — [store](https://matsuiwhisky-store.com/collections/whiskey)
- 45 award results / 6 competitions (WWA, SFWSC, ISC, IWSC, Jim Murray's, USC), 2019–2026 — [awards](https://matsuiwhisky.com/en/company/awards/)

**Hypotheses (inferred from the job posting — NOT verified):** specs likely live across scattered Excel/email/site with no queryable master; staff likely re-look-up the same facts repeatedly; source mismatches likely cause occasional listing errors. → motivates an SSOT.

**Time saved (illustrative — every input needs validation):**
`15 look-ups/day × 3 min × 20 days = 15 h/month ≈ 22.5 person-days/year.` Validating the 15/day and 3-min inputs with the team is step one before claiming savings.
</details>

<details>
<summary><b>Design self-review (6-criteria DDL quality gate)</b></summary>

3NF (no transitive deps; bilingual lookup columns depend solely on PK) · products/skus separated · ABV overwrite-proof (append-only + derived view) · awards M:N with UNIQUE guard · `product_translations` FK→products (composite PK, never self-ref) · future-resilient (ABV on most-granular entity; locales/casks/ranks promotable to lookups; views isolate read model).
</details>

<details>
<summary><b>Assumptions / caveats</b></summary>

Critical: **JAN = all NULL** (not public; `UNIQUE` ready for backfill) · **2 ABV revisions are SYNTHETIC**, labelled in `seed.sql` · **prices = tax-included retail** (basis normalization is a flagged TODO).
Other: ABV from public listings (verify vs official spec sheets) · `effective_date` = approximate release years · Daisen modeled `blended` (verify) · volumes 700ml core / 500ml Daisen / 200ml minis (verify).
</details>

## Project structure
matsui-product-master-db/
├── README.md
├── requirements.txt     # streamlit, pandas
├── schema.sql           # DDL — 8 tables + 3 views (the core deliverable)
├── seed.sql             # public data + labelled synthetic ABV rows
├── init_db.py           # schema.sql + seed.sql -> data/matsui_master.db
├── data/                # generated (gitignored)
└── src/app.py           # Streamlit UI: List / Search / Detail (no LLM)

## Sources
[Job posting](https://crowdworks.jp/public/jobs/13191658) · [Company](https://matsuiwhisky.com/company/corporate/) · [Products](https://matsuiwhisky-store.com/collections/whiskey) · [Awards](https://matsuiwhisky.com/en/company/awards/)