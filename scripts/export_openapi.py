"""Write docs/openapi.json from the running code, or check it is up to date.

    python scripts/export_openapi.py          # write
    python scripts/export_openapi.py --check  # exit 1 if docs/openapi.json is stale

Needs the same environment variables as the API (APP_ENV=test is enough).
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))

from app.main import create_app  # noqa: E402

TARGET = ROOT / "docs" / "openapi.json"


def main() -> int:
    text = json.dumps(create_app().openapi(), ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    if "--check" in sys.argv:
        if not TARGET.exists() or TARGET.read_text() != text:
            print("docs/openapi.json is out of date; run scripts/export_openapi.py", file=sys.stderr)
            return 1
        print("docs/openapi.json is up to date")
        return 0
    TARGET.write_text(text)
    print(f"wrote {TARGET.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
