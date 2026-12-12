import uuid

import pytest
from starlette.requests import Request

from app.core import common
from app.core.config import get_settings
from app.core.logging import redact
from app.db.base import RequestStatus
from app.modules.catalog.models import stock_status
from app.modules.requests import service
from app.modules.requests.schemas import RequestCreate


def test_clean_text_and_codes():
    assert common.clean_text("  é ") == "é"
    assert common.clean_text("   ") is None
    assert common.clean_text(None) is None
    assert common.normalize_code(" A-01 ") == "a-01"


def test_like_pattern_escapes_wildcards():
    assert common.like_pattern("50%_a\\b") == "%50\\%\\_a\\\\b%"


def test_control_chars():
    assert common.has_control_chars("a\x07b")
    assert not common.has_control_chars("line\nnext\ttab")


@pytest.mark.parametrize(
    ("q", "crit", "low", "expected"),
    [
        (0, 2, 8, "CRITICAL"),
        (2, 2, 8, "CRITICAL"),
        (3, 2, 8, "LOW"),
        (8, 2, 8, "LOW"),
        (9, 2, 8, "AVAILABLE"),
        (0, 0, 1, "CRITICAL"),
        (1, 0, 1, "LOW"),
    ],
)
def test_stock_status_boundaries(q, crit, low, expected):
    assert stock_status(q, crit, low).value == expected


def test_transition_matrix_is_exactly_section_5():
    S = RequestStatus
    allowed = {(a, b) for a in S for b in S if service.allowed(a, b)}
    assert allowed == {
        (S.PENDING, S.PROCESSING),
        (S.PENDING, S.CANCELLED),
        (S.PROCESSING, S.COMPLETED),
        (S.PROCESSING, S.CANCELLED),
    }


def _body(items, note=None):
    return RequestCreate(shelf_id=uuid.UUID(int=1), items=items, note=note)


def test_payload_hash_is_order_independent_and_note_sensitive():
    a, b = str(uuid.UUID(int=2)), str(uuid.UUID(int=3))
    one = _body([{"product_on_shelf_id": a, "quantity": 1}, {"product_on_shelf_id": b, "quantity": 2}])
    two = _body([{"product_on_shelf_id": b, "quantity": 2}, {"product_on_shelf_id": a, "quantity": 1}])
    assert service.payload_hash(one, "x") == service.payload_hash(two, "x")
    assert service.payload_hash(one, "x") != service.payload_hash(one, "y")
    assert service.payload_hash(one, None) != service.payload_hash(
        _body([{"product_on_shelf_id": a, "quantity": 9}, {"product_on_shelf_id": b, "quantity": 2}]), None
    )


def test_normalize_note_rules():
    assert service.normalize_note("  hi  ") == "hi"
    assert service.normalize_note("   ") is None
    with pytest.raises(Exception):  # noqa: B017
        service.normalize_note("x" * 501)
    with pytest.raises(Exception):  # noqa: B017
        service.normalize_note("bad\x01")


def test_parse_idempotency_key():
    k = uuid.uuid4()
    assert service.parse_idempotency_key(f" {k} ") == k
    for bad in (None, "", "not-a-uuid"):
        with pytest.raises(Exception):  # noqa: B017
            service.parse_idempotency_key(bad)


def test_redact_hides_secrets():
    token = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abcDEF123_-xyz"
    out = redact(
        {"password": "p@ss", "nested": {"new_password": "x"}, "msg": f"Bearer {token} done", "raw": token}
    )
    text = str(out)
    assert "p@ss" not in text and token not in text and "new_password': 'x'" not in text


def _req(peer, xff=None):
    headers = [(b"x-forwarded-for", xff.encode())] if xff else []
    return Request({"type": "http", "client": (peer, 1), "headers": headers})


def test_client_ip_ignores_xff_from_untrusted_peer(monkeypatch):
    monkeypatch.setattr(get_settings(), "TRUSTED_PROXY_IPS", "")
    assert common.client_ip(_req("203.0.113.5", "1.1.1.1")) == "203.0.113.5"


def test_client_ip_uses_rightmost_untrusted_hop(monkeypatch):
    monkeypatch.setattr(get_settings(), "TRUSTED_PROXY_IPS", "10.0.0.0/8")
    assert common.client_ip(_req("10.0.0.2", "6.6.6.6, 198.51.100.9, 10.0.0.9")) == "198.51.100.9"
    assert common.client_ip(_req("10.0.0.2", "garbage")) == "10.0.0.2"
    assert common.client_ip(_req("10.0.0.2")) == "10.0.0.2"
    assert common.client_ip(_req("not-an-ip")) == "not-an-ip"
