"""Build data/matsui_master.db from schema.sql then seed.sql.

Ephemeral-DB / single-source-of-truth architecture:

    schema.sql + seed.sql  ->  the ONLY source of truth
    data/matsui_master.db  ->  a disposable build artifact (never edited by hand)

Every run DELETES any existing DB and rebuilds from scratch, then VALIDATES that
the built schema matches the contract the app depends on. A drifted or partial DB
is invalid by definition — the only valid response is a full rebuild, never a
defensive "if column exists" patch in the UI layer.

    python init_db.py
"""
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DB_PATH = ROOT / "data" / "matsui_master.db"

# The schema contract app.py relies on. If the freshly built DB is missing any of
# these, the build fails loudly HERE instead of letting Streamlit crash at query
# time (e.g. "no such column: category_synonym_en", or KeyError: 'is_peated').
# These two columns are the exact drift points that previously broke the UI.
REQUIRED_VIEW_COLUMNS: dict[str, set[str]] = {
    "v_product_catalog": {"category_synonym_en", "is_peated"},
}


def validate_schema(conn: sqlite3.Connection) -> None:
    """Fail loudly if the built DB does not match REQUIRED_VIEW_COLUMNS.

    Drift between the DB artifact and schema.sql is unrecoverable by patching —
    it can only be fixed by a full rebuild. So we raise rather than warn.
    """
    for view, required in REQUIRED_VIEW_COLUMNS.items():
        exists = conn.execute(
            "SELECT 1 FROM sqlite_master WHERE type = 'view' AND name = ?", (view,)
        ).fetchone()
        if exists is None:
            raise Exception(f"DB schema mismatch - rebuild required (missing view: {view})")

        # PRAGMA table_info resolves a view's actual output columns, so this also
        # catches a view that exists but references a column that no longer does.
        columns = {row[1] for row in conn.execute(f"PRAGMA table_info({view})")}
        missing = required - columns
        if missing:
            raise Exception(
                f"DB schema mismatch - rebuild required "
                f"({view} missing columns: {sorted(missing)})"
            )


def main() -> None:
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    DB_PATH.unlink(missing_ok=True)  # ephemeral: ALWAYS delete, then rebuild from source

    conn = sqlite3.connect(DB_PATH)
    conn.execute("PRAGMA foreign_keys = ON;")  # per-connection FK enforcement
    for sql_file in ("schema.sql", "seed.sql"):
        conn.executescript((ROOT / sql_file).read_text(encoding="utf-8"))
    conn.commit()

    validate_schema(conn)  # fail loudly before anything is allowed to trust this artifact

    # Sanity check: report row counts and confirm FK integrity.
    tables = ["categories", "series", "competitions", "products",
              "product_translations", "skus", "abv_revisions", "awards"]
    counts = {t: conn.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0] for t in tables}
    violations = conn.execute("PRAGMA foreign_key_check;").fetchall()

    # The ACTUAL view definitions, read back from the built DB (not schema.sql),
    # so the build log proves what the app will see at runtime.
    view_defs = conn.execute(
        "SELECT name, sql FROM sqlite_master WHERE type = 'view' ORDER BY name"
    ).fetchall()
    conn.close()

    print(f"Built {DB_PATH.relative_to(ROOT)}")
    for t, n in counts.items():
        print(f"  {t:<22} {n:>4} rows")
    print("FK integrity:", "OK" if not violations else f"VIOLATIONS: {violations}")
    print("Schema validation: OK (v_product_catalog has category_synonym_en, is_peated)")
    print("\nLive view definitions (from sqlite_master):")
    for name, sql in view_defs:
        print(f"\n-- {name} --\n{sql}")


if __name__ == "__main__":
    main()
