# Secret scan

Run: 2026-12-12T08:28:24Z, on the release tree (before tagging v1.0.0).

- Tool: detect-secrets 1.5.0, `scan --all-files`, excluding `var/`, build output, caches, coverage and lock files.
- gitleaks: NOT EXECUTED (no gitleaks binary reachable from the build environment).
- Extra check (earlier run, same day): every real secret in the local, gitignored `var/` files was searched for in
  `git log -p --all` and in the API log. Found in neither. The API log holds no `Bearer` header and no JWT-shaped string.

## Findings (all reviewed, all false positives)

| File | Line | Type | Why it is not a secret |
|---|---|---|---|
| `backend/alembic/versions/7c1e4a9b2d30_initial_schema.py` | 13 | Hex High Entropy String | Alembic revision id |
| `mobile/.metadata` | 7 | Hex High Entropy String | Flutter SDK commit hash |
| `backend/tests/api/test_auth_api.py` | 114, 122, 187 | Secret Keyword | throwaway wrong/short passwords against a test database |
| `backend/tests/api/test_users_api.py` | 93 | Secret Keyword | too-short password used to prove rejection |
| `backend/tests/integration/test_platform.py` | 51 | Basic Auth Credentials | URL to a closed port, used to prove ready=503 when the DB is down |
| `backend/tests/integration/test_platform.py` | 173, 178 | Secret Keyword | test passwords that must never appear in logs |
| `backend/tests/unit/test_common_unit.py` | 91, 93 | JSON Web Token, Secret Keyword | fake JWT and password used to prove log redaction |
| `backend/tests/unit/test_security_unit.py` | 124, 126 | Secret Keyword | placeholder values that settings must reject |
| `mobile/test/support/fake_server.dart` | 17 | Secret Keyword | fake server's test password |
| `mobile/test/unit/config_test.dart` | 26 | Basic Auth Credentials | URL with userinfo used to prove the app rejects it |
| `mobile/test/widget/manager_admin_test.dart` | 147, 161 | Secret Keyword | test temporary passwords |
| `mobile/test/e2e/ui_e2e_test.dart` | 31 | Base64 High Entropy String | alphabet for random test usernames |
| `scripts/devstack.py` | 135 | Secret Keyword | the PostgreSQL setting `password_encryption = 'scram-sha-256'` |
| `docs/reports/secret-scan.md` | — | Secret Keyword | this report quoting the line above |

## SAST

bandit 1.8.6 on `backend/app`: 0 high, 0 low, 1 medium (B104 at `app/core/common.py:83`): a placeholder peer
address string used when the client address is unknown, not a socket bind. See `bandit.txt`.
