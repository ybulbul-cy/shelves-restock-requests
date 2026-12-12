"""Typed settings loaded from the environment.

Every setting without a safe default is required; startup fails with a clear
message when one is missing or unsuitable (NFR-15).
"""

from __future__ import annotations

import ipaddress
from functools import lru_cache
from typing import Literal

from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

_WEAK_SECRETS = {"changeme", "secret", "password", "jwt_secret", "change-me", "example"}


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=None, extra="ignore", case_sensitive=True)

    APP_ENV: Literal["development", "test", "production"]
    DATABASE_URL: str = Field(min_length=10)
    JWT_SECRET: str
    JWT_ISSUER: str = Field(min_length=3, max_length=200)
    JWT_AUDIENCE: str = Field(min_length=3, max_length=200)
    JWT_EXP_MINUTES: int = Field(default=60, ge=1, le=60)
    RATE_LIMIT_HMAC_KEY: str
    TRUSTED_PROXY_IPS: str = ""
    LOG_LEVEL: Literal["DEBUG", "INFO", "WARNING", "ERROR"] = "INFO"
    BCRYPT_ROUNDS: int = Field(default=12, ge=4, le=16)
    DB_STATEMENT_TIMEOUT_MS: int = Field(default=10_000, ge=100, le=120_000)
    DB_POOL_SIZE: int = Field(default=10, ge=1, le=100)
    MAX_BODY_BYTES: int = Field(default=64 * 1024, ge=1024, le=1024 * 1024)
    LOGIN_USER_IP_LIMIT: int = Field(default=5, ge=1, le=1000)
    LOGIN_IP_LIMIT: int = Field(default=30, ge=1, le=10_000)
    LOGIN_WINDOW_SECONDS: int = Field(default=15 * 60, ge=1, le=24 * 3600)
    ENABLE_API_DOCS: bool = False

    @field_validator("JWT_SECRET", "RATE_LIMIT_HMAC_KEY")
    @classmethod
    def _strong_secret(cls, value: str) -> str:
        if len(value.encode("utf-8")) < 32:
            raise ValueError("must be at least 32 bytes (256 bit) of random data")
        if value.strip().lower() in _WEAK_SECRETS or len(set(value)) < 10:
            raise ValueError("looks like a placeholder, generate a random value")
        return value

    @field_validator("DATABASE_URL")
    @classmethod
    def _postgres_only(cls, value: str) -> str:
        if not value.startswith("postgresql+psycopg://"):
            raise ValueError("must use the postgresql+psycopg:// driver")
        return value

    @model_validator(mode="after")
    def _environment_rules(self) -> Settings:
        if self.JWT_SECRET == self.RATE_LIMIT_HMAC_KEY:
            raise ValueError("JWT_SECRET and RATE_LIMIT_HMAC_KEY must differ")
        if self.APP_ENV == "production":
            if self.BCRYPT_ROUNDS < 12:
                raise ValueError("BCRYPT_ROUNDS must be at least 12 in production")
            if self.ENABLE_API_DOCS:
                raise ValueError("API docs must stay disabled in production")
        elif self.APP_ENV == "development" and self.BCRYPT_ROUNDS < 12:
            raise ValueError("BCRYPT_ROUNDS below 12 is only allowed with APP_ENV=test")
        self.trusted_proxies()  # validate early
        return self

    def trusted_proxies(self) -> list[ipaddress.IPv4Network | ipaddress.IPv6Network]:
        nets = []
        for part in self.TRUSTED_PROXY_IPS.split(","):
            part = part.strip()
            if part:
                nets.append(ipaddress.ip_network(part, strict=False))
        return nets


@lru_cache
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]
