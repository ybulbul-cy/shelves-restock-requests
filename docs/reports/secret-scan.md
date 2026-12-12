# Secret scan

- Tool: detect-secrets 1.5.0, `--all-files`, excluding `var/`, build output, caches and lock files.
- gitleaks: NOT EXECUTED (no gitleaks binary reachable from the build environment).
- Extra check: every real secret in `var/.env`, `var/admin.json` and `var/dev-manager.json` was searched for in `git log -p --all` and in the API log `var/api.log`. Found in neither.
- API log: no `Bearer` header and no JWT-shaped string.

## Findings (all reviewed, all false positives)

| File | Line | Type |
|---|---|---|
| `backend/.pytest_cache/CACHEDIR.TAG` | 1 | Hex High Entropy String |
| `backend/.ruff_cache/CACHEDIR.TAG` | 1 | Hex High Entropy String |
| `backend/alembic/versions/7c1e4a9b2d30_initial_schema.py` | 13 | Hex High Entropy String |
| `backend/tests/api/test_auth_api.py` | 93 | Secret Keyword |
| `backend/tests/api/test_auth_api.py` | 147 | Secret Keyword |
| `backend/tests/api/test_users_api.py` | 71 | Secret Keyword |
| `backend/tests/integration/test_concurrency.py` | 80 | Secret Keyword |
| `backend/tests/integration/test_platform.py` | 140 | Secret Keyword |
| `backend/tests/integration/test_platform.py` | 143 | Secret Keyword |
| `backend/tests/unit/test_common_unit.py` | 79 | JSON Web Token |
| `backend/tests/unit/test_common_unit.py` | 80 | Secret Keyword |
| `backend/tests/unit/test_security_unit.py` | 115 | Secret Keyword |
| `backend/tests/unit/test_security_unit.py` | 117 | Secret Keyword |
| `mobile/.metadata` | 7 | Hex High Entropy String |
| `mobile/test/support/fake_server.dart` | 17 | Secret Keyword |
| `mobile/test/unit/config_test.dart` | 26 | Basic Auth Credentials |
| `mobile/test/widget/manager_admin_test.dart` | 141 | Secret Keyword |
| `mobile/test/widget/manager_admin_test.dart` | 154 | Secret Keyword |
| `scripts/devstack.py` | 106 | Secret Keyword |

Reasons: Alembic revision id and Flutter `.metadata` revision are commit hashes; test files contain throwaway passwords used only against a test database; `test_common_unit.py` holds a fake JWT used to prove log redaction; `config_test.dart` holds a URL with userinfo to prove the app rejects it; `devstack.py` writes the PostgreSQL setting `password_encryption = 'scram-sha-256'`; `.pytest_cache`/`.ruff_cache` tags are tool markers (not tracked).

## SAST

bandit 1.8.6 on `backend/app`: 0 high, 0 low, 1 medium (B104 at `app/core/common.py:83`), a placeholder peer address string, not a socket bind. See `bandit.txt`.
