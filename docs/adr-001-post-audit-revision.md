# ADR-001 — Post-audit schema revision (v1.1)

**Date:** 2026-06 · **Status:** Accepted · **Scope:** minimal, non-breaking

A data-quality audit of the exported product master surfaced four genuine content
issues. This record explains the **minimal** changes made to fix them, and —
just as importantly — what was **deliberately not** changed, to avoid
over-normalization and table explosion.

> Guiding constraint: **operability + future extensibility > theoretical perfection.**
> No new tables. `init_db.py` and the structure of `seed.sql` stay intact
> (additive columns + one `UPDATE` + display-text normalization only).

---

## Decision 1 — Cask vs Process multivalence → one flag, no table

**Problem.** `products.cask_type` mixed three concepts: real casks (`Sherry Cask`),
base wood (`White Oak`), and a **process** (`Peated`). Filtering "by cask" returned
a process value.

**Decision.** Keep the single `cask_type` text column for cask/wood, and add **one
nullable-style boolean attribute** `products.is_peated` (`NOT NULL DEFAULT 0`).
`The Matsui Peated` now has `cask_type = NULL, is_peated = 1`.

**Why not a `casks` lookup / EAV attribute table.** Over-normalization for a
17-row catalog. The "`cask_type` + typed attribute column" shape keeps it
queryable (`WHERE is_peated = 1`) with zero joins. Future process attributes
(cask strength, non-chill-filtered) follow the **same pattern** — add a typed
column, not a generic key-value table (which would destroy queryability).

## Decision 2 — Category compound string → canonical name + synonym

**Problem.** `categories.name_en = 'Blended Malt (Pure Malt)'` packed two labels
into one field and dropped the `Whisky` suffix the other rows had.

**Decision.** Canonical, suffix-consistent names (`Blended Malt Whisky`) plus two
nullable columns `synonym_en` / `synonym_ja` holding `Pure Malt` / `ピュアモルト`.
The alias stays **searchable** (the UI search now matches it) instead of being
buried in prose.

**Why not a `category_synonyms` table.** A 3-row controlled vocabulary does not
justify a child table. Columns on the existing lookup are sufficient and simpler.

## Decision 3 — Brand hierarchy as a logical layer (no `brands` table)

**Problem.** The same product led with **different brands** per language
(EN `The Kurayoshi …` vs JA `マツイ … 倉吉`), and "Matsui" plays a **dual role**:
the umbrella maker brand *and* the single-malt range name.

**Decision.** Keep the flat `series` table. Define the umbrella brand as a
**documented logical layer**, and normalize display names to a single rule:

> **Naming rule:** the stored display name (`product_translations.name`) leads with
> the **range** (EN `The Kurayoshi`, JA `倉吉`/`松井` matching `series.name_ja`).
> The umbrella brand **"Matsui Whisky / マツイウイスキー"** is applied at
> presentation, not stored in the name. EN and JA now lead with the same range.

```
Umbrella brand (logical):  Matsui Whisky / マツイウイスキー
  └─ series (table):  The Kurayoshi(倉吉) · The Matsui(松井) · The Tottori(鳥取)
                      · The San-in(山陰) · The Daisen(大山)
```

**Why not a `brands` parent table.** Every product shares one umbrella brand
today — a parent table would hold a single row and add a join for no information
gain. If a second umbrella brand ever appears, promoting `series.brand_id` is a
non-breaking change.

## Decision 4 — "Single malt in two series" is intended, not a bug

`The Kurayoshi Single Malt` (series=Kurayoshi) and `The Matsui` (the single-malt
range) both exist. **`series` (marketing range) and `category` (whisky type) are
intentionally orthogonal** — a range may contain multiple types. This is a
feature of the model, documented rather than "fixed".

---

## Changes applied

| File | Change | Breaking? |
|---|---|---|
| `schema.sql` | `+ products.is_peated`; `+ categories.synonym_en/ja`; view exposes them | No (additive) |
| `seed.sql` | category names de-compounded + synonyms; `cask_type` `Peated`→`NULL` + `UPDATE is_peated`; display names normalized to the range-led rule; `The Matsui The Peated`→`The Matsui Peated`; dropped `(Blended)` from EN names | No (data only; all FKs are id-based) |
| `src/app.py` | List shows `Peated`; Search matches `Pure Malt`; Detail shows peated badge | No |

Row counts are unchanged (17 products / 21 SKUs / 45 awards). `PRAGMA foreign_key_check` clean.

## Explicitly NOT done (anti-over-engineering)

- ❌ `brands`, `casks`, `processes`, `category_synonyms` tables
- ❌ splitting `cask_type` into wood/finish columns
- ❌ stripping age/cask words out of display names (whisky names conventionally
  include them; the **attribute columns remain the single source of truth**, the
  name is display-only)
