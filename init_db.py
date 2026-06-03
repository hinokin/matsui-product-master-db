"""Build data/matsui_master.db from schema.sql then seed.sql (idempotent)."""
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DB_PATH = ROOT / "data" / "matsui_master.db"

DB_PATH.parent.mkdir(parents=True, exist_ok=True)
DB_PATH.unlink(missing_ok=True)  # rebuild from scratch every run

conn = sqlite3.connect(DB_PATH)
conn.execute("PRAGMA foreign_keys = ON;")  # per-connection FK enforcement
for sql_file in ("schema.sql", "seed.sql"):
    conn.executescript((ROOT / sql_file).read_text(encoding="utf-8"))
conn.commit()

# Sanity check: report row counts and confirm FK integrity.
tables = ["categories", "series", "competitions", "products",
          "product_translations", "skus", "abv_revisions", "awards"]
counts = {t: conn.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0] for t in tables}
violations = conn.execute("PRAGMA foreign_key_check;").fetchall()
conn.close()

print(f"Built {DB_PATH.relative_to(ROOT)}")
for t, n in counts.items():
    print(f"  {t:<22} {n:>4} rows")
print("FK integrity:", "OK" if not violations else f"VIOLATIONS: {violations}")
