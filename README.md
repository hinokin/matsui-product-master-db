# 🥃 Matsui Whisky — Product Master DB

> A normalized SQLite **product master** for Matsui Shuzo (松井酒造) whiskies.
> Built as a portfolio asset for the *AI Agent* role — but the deliverable here is the **data foundation**, not the AI.

## 💡 Why this project exists
An AI agent is only as reliable as the data beneath it. **This project builds that foundation first**:
a clean, 3NF‑normalized product master (products, SKUs, append‑only ABV history, and many‑to‑many awards)
that any future agent could query for *correct* answers. **The AI layer is deliberately out of scope** (see [Future vision](#-future-vision-out-of-scope)).

---

## 🎯 What this is / is not

| ✅ This IS | ❌ This is NOT |
|---|---|
| A normalized relational **data model** (SQLite, 3NF) | A RAG / LangChain / vector‑DB / LLM project |
| A queryable single source of truth (SSOT) for product specs & awards | A chatbot |
| A reproducible, inspectable foundation (`git clone` → 3 commands) | A finished production system |
| Honest about what is **fact** vs **hypothesis** | A claim about Matsui's actual internal operations |

The role is "AI Agent". The hard part of any agent is not the model — it is **trustworthy structured data**.
This repo demonstrates that I can design that layer rigorously before a single token is generated.

---

## 🚀 Quickstart (reproducible in 3 commands)

```bash
pip install -r requirements.txt   # streamlit + pandas (sqlite3 is stdlib)
python init_db.py                 # builds data/matsui_master.db from schema.sql + seed.sql
streamlit run src/app.py          # opens the 3-screen UI: List / Search / Detail
```

`init_db.py` rebuilds the DB from scratch each run and prints row counts + an FK‑integrity check.
Expected output:

```
Built data/matsui_master.db
  categories                3 rows
  series                    5 rows
  competitions              6 rows
  products                 17 rows
  product_translations     34 rows
  skus                     21 rows
  abv_revisions            23 rows
  awards                   45 rows
FK integrity: OK
```

> If `python` maps to Python 2 on your machine, use `python3 init_db.py`.

---

## 🗂️ Data model

```mermaid
erDiagram
    categories          ||--o{ products             : classifies
    series              ||--o{ products             : groups
    products            ||--o{ product_translations : "localized by"
    products            ||--o{ skus                 : "packaged as"
    skus                ||--o{ abv_revisions        : "ABV history (append-only)"
    products            ||--o{ awards               : wins
    competitions        ||--o{ awards               : "awarded at"
```

| Table | Responsibility | Key design choice |
|---|---|---|
| `categories` | Whisky **type** (Single Malt / Blended Malt / Blended) | Small controlled vocabulary |
| `series` | **Brand line** (Kurayoshi / Matsui / Tottori / San‑in / Daisen) | — |
| `products` | The **abstract expression** (cask, age, status). **No display name here.** | `slug` = language‑neutral ID |
| `product_translations` | Per‑locale **display text** (name/description), keyed `(product_id, locale)` | i18n is extensible (add `zh`, `fr`… with zero schema change) |
| `skus` | The **physically sellable unit** (volume, JAN, price, lifecycle) | **No `abv` column** — see below |
| `abv_revisions` | **Append‑only** ABV history per SKU | Current ABV is *derived*, never overwritten |
| `competitions` | The recurring **event** (WWA, SFWSC…) | Edition year lives on the award |
| `awards` | **Associative entity**: products ↔ competitions (M:N) | Carries year / rank / score |

Three convenience **views** keep the UI to plain SELECTs and make the derivations explicit:
`v_sku_current_abv` (latest ABV per SKU), `v_product_catalog` (product + series + category + EN/JA names),
`v_sku_detail` (packaging facts + current ABV).

---

## 🔍 Phase 1 self-review (DDL quality gate)

Before writing any seed/UI, the schema was reviewed against six criteria. Summary:

| # | Review question | Verdict | How it is satisfied |
|---|---|---|---|
| 1 | Does it stay within **3NF**? | ✅ | No transitive deps / repeating groups. (Bilingual `name_en`/`name_ja` on lookups is 3NF‑compliant: each depends solely on the PK.) |
| 2 | Are **products vs skus** responsibilities separated? | ✅ | `products` = abstract expression; `skus` = physical package. Verified: 4 products carry multiple SKUs (700ml + 200ml / Gift Box). |
| 3 | Is **ABV history** protected from overwrite? | ✅ | `skus` has **no** abv column; `abv_revisions` is append‑only; current value is derived via `v_sku_current_abv`. Verified: San‑in keeps both 40.0 → 38.0. |
| 4 | Are **awards** modeled as many‑to‑many? | ✅ | `awards` is the associative entity between `products` and `competitions`, with a `UNIQUE` guard and year/rank/score payload. |
| 5 | Does `product_translations` reference **products** (not itself)? | ✅ | FK → `products`, composite PK `(product_id, locale)`. Never self‑references. |
| 6 | Is it **resilient to future change**? | ✅ | ABV tied to the *most granular* entity (SKU) to avoid a future breaking move; locales/casks/ranks promotable to lookups; views isolate the read model. |

**Key trade‑off decided here:** ABV is attached to **SKU**, not product. A product‑level reformulation simply
writes one revision per SKU (non‑breaking duplication), whereas a future *package‑specific* ABV would have
**broken** a product‑level design. Choosing the granular side honors criterion #6.

---

## ✅ Facts (grounded in public data)

All sourced from public pages, retrieved **2026‑06**:

- **Company:** 松井酒造合名会社 (Matsui Shuzo). Founded **1910** (Meiji 43). HQ: Kurayoshi City, Tottori. Operates the **Kurayoshi Distillery**. — [corporate](https://matsuiwhisky.com/company/corporate/)
- **Products & prices:** 17 whisky expressions across 5 brand lines, with public retail prices. — [official store](https://matsuiwhisky-store.com/collections/whiskey)
- **Awards:** 45 seeded results across 6 international competitions (WWA, SFWSC, ISC, IWSC, Jim Murray's, USC), 2019–2026 — a curated, whisky‑only subset of the published list. — [awards](https://matsuiwhisky.com/en/company/awards/)

## 🔬 Hypotheses (inferred — NOT verified)

> ⚠️ The following describe a **plausible** operational context inferred from the public job posting and
> a typical SME beverage maker. They are **hypotheses, not statements of fact** about Matsui Shuzo.

- **(Hypothesis)** Product specs (ABV, SKU/price, awards, JAN) are likely managed across **scattered Excel files, emails, and the website**, with no single queryable master.
- **(Hypothesis)** Staff likely **re‑look‑up the same facts repeatedly** when answering retailer/EC/customer inquiries, building product pages, or preparing award PR.
- **(Hypothesis)** Inconsistencies between sources likely cause **occasional spec/award errors** in listings.

→ These motivate a **single source of truth**. They are the *problem statement*, deliberately separated from the *facts* above.

---

## ⏱️ Estimated time saved (illustrative — based on the hypotheses above)

> Every input below is a **hypothesis requiring validation**, not a measured figure.
> The point is the *method*, not the precise number.

```
Spec look-ups per day        : 15   (inquiries + EC updates + PR + label checks)   [hypothesis]
Time saved per look-up       :  3 min (scattered files/email  →  one search)        [hypothesis]
Working days per month       : 20                                                   [assumption]

15 look-ups × 3 min × 20 days = 900 min/month = 15 hours/month
                              ≈ 180 hours/year ≈ 22.5 person-days/year
```

A second, harder‑to‑quantify benefit: a normalized SSOT removes the *source‑of‑disagreement* between
channels, reducing spec/award errors at the root. **Validating the 15/day and 3‑min inputs with the team
would be the first step** before claiming any savings.

---

## 📋 Assumptions (data caveats that need verification)

Per the "don't stop on missing data" rule, gaps were filled transparently rather than blocking design:

| Field / area | What was done | Why it's safe |
|---|---|---|
| **JAN codes** | All `NULL` (not public) | Honest gap; `UNIQUE` constraint ready for backfill |
| **Prices** | Public store prices (JPY, **tax‑included retail**) | Tax‑basis normalization is a flagged data‑governance TODO |
| **ABV values** | From public product listings | ⚠️ **Verify against official spec sheets** before any real use |
| **2 ABV revisions** | **SYNTHETIC** rows (San‑in), clearly labelled in `seed.sql` | Exist only to *demonstrate* append‑only history — **not fact** |
| **`effective_date` (initial)** | Approximate release years | Placeholder; replace with real release dates |
| **Daisen classification** | Modeled as `blended` | Inferred from entry‑level pricing — verify |
| **Volumes** | 700ml core / 500ml Daisen / 200ml minis | Standard‑pack assumption — verify |

---

## 🔭 Future vision (OUT OF SCOPE for this MVP)

Explicitly **not built here** — listed only to show the foundation was designed *toward* it:

1. **AI agent / RAG layer** — this clean master becomes the agent's retrieval source. A normalized DB means
   the agent answers from **structured truth** (e.g. "current ABV of Kurayoshi 18?" → one deterministic query),
   not fuzzy text. Vector search / LLM / LangChain belong **here**, on top of this layer — never inside it.
2. **`price_revisions`** — mirror the `abv_revisions` append‑only pattern for price history.
3. **`casks` / `award_ranks` lookups** — promote the current text columns to controlled vocabularies.
4. **Inventory / channel / non‑whisky categories** (gin, shochu, umeshu) — the `categories`/`series` split already accommodates them.

---

## 🧱 Scope decisions (why the model is small on purpose)

This is a **48‑hour "good‑enough that communicates"** build, not the optimal system. Guiding rules:
*when in doubt, don't add a table; when in doubt, push it to the README; don't implement requirements that don't yet exist.*
That is why casks, price history, and ranks are **deliberately** plain columns / future work rather than tables today.

---

## 📁 Project structure

```
matsui-product-master-db/
├── README.md            # this file
├── requirements.txt     # streamlit, pandas
├── schema.sql           # DDL — 8 tables + 3 views (the 40% deliverable)
├── seed.sql             # real public data + clearly-labelled synthetic ABV rows
├── init_db.py           # schema.sql + seed.sql  ->  data/matsui_master.db
├── data/                # generated (gitignored); created by init_db.py
└── src/
    └── app.py           # Streamlit UI: List / Search / Detail (no LLM)
```

## 📚 Sources
- Job posting: https://crowdworks.jp/public/jobs/13191658
- Company: https://matsuiwhisky.com/company/corporate/
- Products: https://matsuiwhisky.com/whisky/ · https://matsuiwhisky-store.com/collections/whiskey
- Awards: https://matsuiwhisky.com/en/company/awards/
