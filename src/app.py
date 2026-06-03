"""
Matsui Whisky Product Master — minimal Streamlit UI.

Scope (intentionally small): 3 screens — List / Search / Detail.
NO LLM, NO RAG. Just SQLite + JOINs against the normalized schema, so the
data model itself is what the reviewer sees. Run after `python init_db.py`:

    streamlit run src/app.py
"""
from pathlib import Path
import sqlite3

import pandas as pd
import streamlit as st

DB_PATH = Path(__file__).resolve().parent.parent / "data" / "matsui_master.db"


@st.cache_resource
def get_conn() -> sqlite3.Connection:
    conn = sqlite3.connect(DB_PATH, check_same_thread=False)
    conn.execute("PRAGMA foreign_keys = ON;")
    conn.row_factory = sqlite3.Row
    return conn


def q(sql: str, params: tuple = ()) -> pd.DataFrame:
    return pd.read_sql_query(sql, get_conn(), params=params)


# --- screens -----------------------------------------------------------------
def screen_list() -> None:
    st.header("📋 一覧 / Product List")
    df = q(
        """
        SELECT c.name_en AS "Product (EN)", c.name_ja AS "商品名 (JA)",
               c.series_en AS "Series", c.category_en AS "Category",
               COALESCE(c.cask_type, '—') AS "Cask",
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
        WHERE (name_en LIKE :kw OR name_ja LIKE :kw OR slug LIKE :kw)
    """
    params: dict = {"kw": f"%{term}%"}
    if series_sel != "(all)":
        sql += " AND series_en = :series"
        params["series"] = series_sel
    if cat_sel != "(all)":
        sql += " AND category_en = :cat"
        params["cat"] = cat_sel
    sql += " ORDER BY series_en, product_id"

    df = pd.read_sql_query(sql, get_conn(), params=params)
    st.caption(f"{len(df)} match(es).")
    st.dataframe(df.drop(columns=["product_id"]), use_container_width=True, hide_index=True)


def screen_detail() -> None:
    st.header("🔎 詳細 / Product Detail")
    catalog = q("SELECT product_id, name_en, name_ja FROM v_product_catalog ORDER BY name_en")
    labels = {f'{r.name_en}  /  {r.name_ja}': int(r.product_id) for r in catalog.itertuples()}
    choice = st.selectbox("Select a product", list(labels.keys()))
    pid = labels[choice]

    info = q("SELECT * FROM v_product_catalog WHERE product_id = ?", (pid,)).iloc[0]
    st.subheader(f"{info['name_en']}  /  {info['name_ja']}")
    c1, c2, c3, c4 = st.columns(4)
    c1.metric("Series", info["series_en"])
    c2.metric("Category", info["category_en"])
    c3.metric("Cask", info["cask_type"] or "—")
    c4.metric("Age", "NAS" if pd.isna(info["age_years"]) else f'{int(info["age_years"])}y')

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


# --- app shell ---------------------------------------------------------------
def main() -> None:
    st.set_page_config(page_title="Matsui Whisky Product Master", page_icon="🥃", layout="wide")
    st.title("🥃 Matsui Whisky — Product Master")
    st.caption("Normalized SQLite product master (data foundation). No AI/LLM — JOINs only.")

    if not DB_PATH.exists():
        st.error("Database not found. Run `python init_db.py` first.")
        st.stop()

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
