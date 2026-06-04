"""
Matsui Whisky Product Master — minimal Streamlit UI.

Scope (intentionally small): 3 screens — List / Search / Detail.
NO LLM, NO RAG. Just SQLite + JOINs against the normalized schema, so the
data model itself is what the reviewer sees. Run after `python init_db.py`:

    streamlit run src/app.py

Statelessness contract: this UI is a pure renderer that caches NOTHING. Every
query opens a FRESH SQLite connection to the current DB file and closes it, so a
DB rebuild is always reflected on the very next rerun — the app can never hold a
handle to a stale (unlinked) database inode.
"""
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path
import hashlib
import sqlite3

import pandas as pd
import streamlit as st

ROOT = Path(__file__).resolve().parent.parent
DB_PATH = ROOT / "data" / "matsui_master.db"
SCHEMA_PATH = ROOT / "schema.sql"


# --- data access (NO caching — fresh connection per query) -------------------
def _connect() -> sqlite3.Connection:
    conn = sqlite3.connect(DB_PATH)
    conn.execute("PRAGMA foreign_keys = ON;")
    conn.row_factory = sqlite3.Row
    return conn


def q(sql: str, params=()) -> pd.DataFrame:
    with closing(_connect()) as conn:
        return pd.read_sql_query(sql, conn, params=params)


def require_columns(df: pd.DataFrame, required: list[str], *, source: str) -> None:
    """Fail loudly if a live result is missing expected columns.

    This is a LOUD assertion, not defensive fallback: a missing column means the
    DB drifted from schema.sql, and the only valid fix is a rebuild — never a
    silent workaround in this renderer. Raises with the full live-column dump.
    """
    missing = [c for c in required if c not in df.columns]
    if missing:
        raise RuntimeError(
            f"Schema drift in '{source}': missing columns {missing}. "
            f"Live columns present: {list(df.columns)}. "
            "The DB artifact is stale — rebuild with `python init_db.py`."
        )


def assert_view_schema() -> None:
    """Startup gate: confirm v_product_catalog exposes every column the UI needs.

    Runs a real LIMIT 0 probe against the view, so SQLite resolves all column
    references without scanning rows. Any missing/renamed column (drift from
    schema.sql) or a bad alias raises loudly HERE, instead of letting a screen
    crash mid-render (e.g. the `no such column: p.is_peated` List-screen bug).
    """
    try:
        q(
            """
            SELECT product_id, slug, name_en, name_ja, series_en, category_en,
                   category_synonym_en, cask_type, is_peated, age_years, status
            FROM v_product_catalog
            LIMIT 0
            """
        )
    except Exception as e:  # surface the underlying "no such column: X" as the cause
        raise RuntimeError("Schema mismatch in v_product_catalog") from e


# --- screens -----------------------------------------------------------------
def screen_list() -> None:
    st.header("📋 一覧 / Product List")
    df = q(
        """
        SELECT c.name_en AS "Product (EN)", c.name_ja AS "商品名 (JA)",
               c.series_en AS "Series", c.category_en AS "Category",
               COALESCE(c.cask_type, CASE WHEN c.is_peated = 1 THEN 'Peated' ELSE '—' END) AS "Cask",
               COALESCE(CAST(c.age_years AS TEXT), 'NAS') AS "Age",
               c.status AS "Status",
               (SELECT COUNT(*) FROM skus s WHERE s.product_id = c.product_id) AS "SKUs",
               (SELECT COUNT(*) FROM awards a WHERE a.product_id = c.product_id) AS "Awards"
        FROM v_product_catalog c
        ORDER BY c.series_en, c.product_id
        """
    )
    st.caption(f"{len(df)} products across {df['Series'].nunique()} series.")
    st.dataframe(df, use_container_width=True, hide_index=True)


def screen_search() -> None:
    st.header("🔍 検索 / Search")
    term = st.text_input("Keyword (name in EN/JA, or slug)", placeholder="e.g. Sakura, 倉吉, peated")
    col1, col2 = st.columns(2)
    series_opts = ["(all)"] + q("SELECT name_en FROM series ORDER BY name_en")["name_en"].tolist()
    cat_opts = ["(all)"] + q("SELECT name_en FROM categories ORDER BY name_en")["name_en"].tolist()
    series_sel = col1.selectbox("Series", series_opts)
    cat_sel = col2.selectbox("Category", cat_opts)

    sql = """
        SELECT product_id, name_en AS "Product (EN)", name_ja AS "商品名 (JA)",
               series_en AS "Series", category_en AS "Category",
               COALESCE(cask_type, '—') AS "Cask"
        FROM v_product_catalog
        WHERE (name_en LIKE :kw OR name_ja LIKE :kw OR slug LIKE :kw
               OR category_synonym_en LIKE :kw)   -- v1.1: 'Pure Malt' alias is searchable
    """
    params: dict = {"kw": f"%{term}%"}
    if series_sel != "(all)":
        sql += " AND series_en = :series"
        params["series"] = series_sel
    if cat_sel != "(all)":
        sql += " AND category_en = :cat"
        params["cat"] = cat_sel
    sql += " ORDER BY series_en, product_id"

    df = q(sql, params)
    st.caption(f"{len(df)} match(es).")
    st.dataframe(df.drop(columns=["product_id"]), use_container_width=True, hide_index=True)


def screen_detail() -> None:
    st.header("🔎 詳細 / Product Detail")
    catalog = q("SELECT product_id, name_en, name_ja FROM v_product_catalog ORDER BY name_en")
    labels = {f'{r.name_en}  /  {r.name_ja}': int(r.product_id) for r in catalog.itertuples()}
    choice = st.selectbox("Select a product", list(labels.keys()))
    pid = labels[choice]

    info_df = q("SELECT * FROM v_product_catalog WHERE product_id = ?", (pid,))
    # Loud guard at the SELECT * -> dict-access boundary (the prior KeyError site).
    require_columns(
        info_df,
        ["name_en", "name_ja", "series_en", "category_en", "cask_type", "age_years", "is_peated"],
        source="v_product_catalog",
    )
    info = info_df.iloc[0]
    st.subheader(f"{info['name_en']}  /  {info['name_ja']}")
    c1, c2, c3, c4 = st.columns(4)
    c1.metric("Series", info["series_en"])
    c2.metric("Category", info["category_en"])
    c3.metric("Cask", info["cask_type"] or "—")
    c4.metric("Age", "NAS" if pd.isna(info["age_years"]) else f'{int(info["age_years"])}y')
    if int(info["is_peated"]) == 1:
        st.caption("🔥 Peated expression (process attribute, not a cask)")

    desc = q(
        "SELECT locale, description FROM product_translations WHERE product_id = ? ORDER BY locale",
        (pid,),
    )
    for r in desc.itertuples():
        if r.description:
            st.write(f"**{r.locale}**: {r.description}")

    st.markdown("#### 📦 SKUs &nbsp;·&nbsp; current ABV (derived from latest revision)")
    skus = q(
        """
        SELECT sku_code AS "SKU", package_type AS "Package", volume_ml AS "ml",
               list_price_jpy AS "Price (JPY)",
               current_abv AS "ABV %",
               CASE is_active WHEN 1 THEN 'active' ELSE 'inactive' END AS "State"
        FROM v_sku_detail WHERE product_id = ? ORDER BY volume_ml DESC
        """,
        (pid,),
    )
    st.dataframe(skus, use_container_width=True, hide_index=True)

    st.markdown("#### 🕓 ABV revision history (append-only — nothing is overwritten)")
    hist = q(
        """
        SELECT s.sku_code AS "SKU", r.effective_date AS "Effective", r.abv AS "ABV %", r.reason AS "Reason"
        FROM abv_revisions r JOIN skus s ON s.sku_id = r.sku_id
        WHERE s.product_id = ? ORDER BY s.sku_code, r.effective_date
        """,
        (pid,),
    )
    st.dataframe(hist, use_container_width=True, hide_index=True)

    st.markdown("#### 🏅 Awards (products ↔ competitions, many-to-many)")
    awards = q(
        """
        SELECT a.award_year AS "Year", comp.name AS "Competition", a.rank AS "Result",
               a.score AS "Score", COALESCE(a.note, '') AS "Note"
        FROM awards a JOIN competitions comp ON comp.competition_id = a.competition_id
        WHERE a.product_id = ? ORDER BY a.award_year DESC, comp.name
        """,
        (pid,),
    )
    if awards.empty:
        st.caption("No awards recorded.")
    else:
        st.dataframe(awards, use_container_width=True, hide_index=True)


# --- temporary debug panel ---------------------------------------------------
def render_debug_dump() -> None:
    """TEMPORARY (task requirement): prove WHICH layer is stale.

    Shows the live DB fingerprint, schema.sql-vs-DB mtimes, and the ACTUAL view
    definitions read from sqlite_master at runtime (not from schema.sql). Remove
    this panel once schema-drift triage is complete.
    """
    with st.expander("🔧 debug — schema / staleness dump (temporary)", expanded=False):
        def _mtime(p: Path) -> str:
            if not p.exists():
                return "(missing)"
            return datetime.fromtimestamp(p.stat().st_mtime, tz=timezone.utc).isoformat(timespec="seconds")

        db_bytes = DB_PATH.read_bytes()
        db_hash = hashlib.sha256(db_bytes).hexdigest()[:12]
        st.write(f"**DB path:** `{DB_PATH}`")
        st.write(f"**DB content hash (sha256[:12]):** `{db_hash}`  ·  **size:** {len(db_bytes):,} bytes")
        st.write(f"**DB mtime (UTC):** {_mtime(DB_PATH)}")
        st.write(f"**schema.sql mtime (UTC):** {_mtime(SCHEMA_PATH)}")
        if SCHEMA_PATH.exists() and SCHEMA_PATH.stat().st_mtime > DB_PATH.stat().st_mtime:
            st.warning("schema.sql is NEWER than the DB — rebuild: `python init_db.py`")

        st.markdown("**Live view definitions (from sqlite_master):**")
        for r in q("SELECT name, sql FROM sqlite_master WHERE type='view' ORDER BY name").itertuples():
            st.code(r.sql, language="sql")


# --- app shell ---------------------------------------------------------------
def main() -> None:
    st.set_page_config(page_title="Matsui Whisky Product Master", page_icon="🥃", layout="wide")
    st.title("🥃 Matsui Whisky — Product Master")
    st.caption("Normalized SQLite product master (data foundation). No AI/LLM — JOINs only.")

    if not DB_PATH.exists():
        st.error("Database not found. Run `python init_db.py` first.")
        st.stop()

    assert_view_schema()  # startup gate: fail loudly before any screen renders

    render_debug_dump()  # TEMPORARY — remove after schema-drift triage

    screen = st.sidebar.radio("Screen", ["📋 一覧 / List", "🔍 検索 / Search", "🔎 詳細 / Detail"])
    st.sidebar.markdown("---")
    st.sidebar.caption("Source: public data from matsuiwhisky.com (2026-06).")

    if screen.startswith("📋"):
        screen_list()
    elif screen.startswith("🔍"):
        screen_search()
    else:
        screen_detail()


if __name__ == "__main__":
    main()
