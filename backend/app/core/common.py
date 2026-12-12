"""Shared API helpers: pagination, text normalisation, client address, schemas."""

from __future__ import annotations

import ipaddress
import re
import unicodedata
from typing import Annotated, Generic, TypeVar

from fastapi import Depends, Query, Request
from pydantic import BaseModel, ConfigDict, StringConstraints

from app.core.config import get_settings

T = TypeVar("T")

CODE_PATTERN = r"^[A-Za-z0-9_-]{1,64}$"
USERNAME_PATTERN = r"^[A-Za-z0-9._-]{3,64}$"


class WriteModel(BaseModel):
    """Every write schema rejects unknown fields (mass assignment, TC-38)."""

    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class Page(BaseModel, Generic[T]):
    items: list[T]
    page: int
    page_size: int
    total: int


class PageParams:
    def __init__(
        self,
        page: Annotated[int, Query(ge=1, le=1_000_000)] = 1,
        page_size: Annotated[int, Query(ge=1, le=100)] = 20,
    ) -> None:
        self.page = page
        self.page_size = page_size

    @property
    def offset(self) -> int:
        return (self.page - 1) * self.page_size


def clean_text(value: str | None) -> str | None:
    """Trim and normalise to NFC; empty becomes None. Content is plain text, never HTML."""
    if value is None:
        return None
    value = unicodedata.normalize("NFC", value).strip()
    return value or None


def normalize_code(value: str) -> str:
    return value.strip().lower()


def like_pattern(term: str) -> str:
    """Escape LIKE wildcards so user text is matched literally."""
    escaped = term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return f"%{escaped}%"


_CONTROL = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")


def has_control_chars(value: str) -> bool:
    return bool(_CONTROL.search(value))


Name120 = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
Unit30 = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=30)]
Location200 = Annotated[str, StringConstraints(strip_whitespace=True, max_length=200)]
Code64 = Annotated[str, StringConstraints(strip_whitespace=True, pattern=CODE_PATTERN)]
Username = Annotated[str, StringConstraints(strip_whitespace=True, pattern=USERNAME_PATTERN)]
SearchTerm = Annotated[str, StringConstraints(strip_whitespace=True, max_length=120)]


def client_ip(request: Request) -> str:
    """Use X-Forwarded-For only when the direct peer is a configured trusted proxy."""
    peer = request.client.host if request.client else "0.0.0.0"  # noqa: S104 - placeholder, not a bind
    trusted = get_settings().trusted_proxies()
    try:
        peer_ip = ipaddress.ip_address(peer)
    except ValueError:
        return peer
    if not trusted or not any(peer_ip in net for net in trusted):
        return str(peer_ip)
    forwarded = request.headers.get("x-forwarded-for", "")
    hops = [h.strip() for h in forwarded.split(",") if h.strip()]
    for hop in reversed(hops):
        try:
            hop_ip = ipaddress.ip_address(hop)
        except ValueError:
            return str(peer_ip)
        if not any(hop_ip in net for net in trusted):
            return str(hop_ip)
    return str(peer_ip)


Paging = Annotated[PageParams, Depends()]
