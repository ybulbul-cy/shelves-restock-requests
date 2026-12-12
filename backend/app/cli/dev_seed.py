"""Demo data for development only. Refuses to run when APP_ENV=production.

Creates a few products, shelves and links, plus one WORKER whose username and temporary
password are random and printed once. The worker must change the password at first login.
"""

from __future__ import annotations

import secrets
import sys

from sqlalchemy import select

from app.core.config import get_settings
from app.db.base import Role
from app.db.session import get_sessionmaker
from app.modules.auth.service import create_account
from app.modules.catalog.models import Product, ProductOnShelf, Shelf

PRODUCTS = [
    ("bev-water-15", "مياه معدنية 1.5 لتر", "عبوة"),
    ("bev-juice-orange", "عصير برتقال 1 لتر", "عبوة"),
    ("dry-rice-5", "أرز 5 كغ", "كيس"),
    ("dry-sugar-2", "سكر 2 كغ", "كيس"),
    ("cln-soap-bar", "صابون قطع", "قطعة"),
]
SHELVES = [("a-07", "المشروبات", "الممر A"), ("c-12", "المواد الجافة", "الممر C")]
LINKS = [(0, 0, 4, 3, 10), (0, 1, 15, 5, 12), (1, 2, 0, 2, 6), (1, 3, 9, 4, 8), (1, 4, 30, 5, 10)]


def main() -> int:
    if get_settings().APP_ENV == "production":
        print("dev_seed refuses to run in production", file=sys.stderr)
        return 3
    with get_sessionmaker()() as db:
        if db.scalar(select(Product.id).limit(1)) is not None:
            print("catalog already has data; nothing seeded")
            return 0
        products = [Product(sku=s, name=n, unit=u) for s, n, u in PRODUCTS]
        shelves = [Shelf(code=c, name=n, location=loc) for c, n, loc in SHELVES]
        db.add_all(products + shelves)
        db.flush()
        for si, pi, q, crit, low in LINKS:
            db.add(
                ProductOnShelf(
                    shelf_id=shelves[si].id,
                    product_id=products[pi].id,
                    current_quantity=q,
                    critical_threshold=crit,
                    low_threshold=low,
                )
            )
        db.commit()
        username = f"w{secrets.token_hex(5)}"
        password = secrets.token_urlsafe(18)
        create_account(db, username, "عامل تجريبي", password, Role.WORKER, must_change=True)
        db.commit()
    print(f"seeded {len(PRODUCTS)} products, {len(SHELVES)} shelves, {len(LINKS)} links")
    print(f"demo worker username: {username}")
    print(f"demo worker temporary password (shown once): {password}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
