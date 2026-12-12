# الاختبار (TESTING)

## أنواع الاختبارات

| النوع | المكان | يحتاج |
|---|---|---|
| Backend unit | `backend/tests/unit` | Python فقط |
| Backend API / integration / concurrency | `backend/tests/api`, `backend/tests/integration` | PostgreSQL 16 (من `scripts/devstack.py`) |
| Flutter unit و widget | `mobile/test/unit`, `mobile/test/widget` (خادم وهمي في `mobile/test/support/fake_server.dart`) | Flutter فقط |
| Flutter e2e (`@Tags(['e2e'])`) | `mobile/test/e2e` | API حقيقي يعمل وحساب Manager |
| Smoke e2e عبر HTTP | `scripts/smoke_e2e.py` | API حقيقي وملف بيانات Manager |
| الحمل | `scripts/perf/seed.py`, `scripts/perf/load.py` | قاعدة قياس منفصلة |
| النسخ والاستعادة | `scripts/restore_drill.py` | `age`, `pg_dump`, `pg_restore` |

## Backend

```bash
sudo python3 scripts/devstack.py up          # مرة؛ يكتب var/.env.test بقاعدة اختبار عشوائية الاسم
python3.12 -m venv .venv && . .venv/bin/activate
pip install --require-hashes -r backend/requirements.lock -r backend/requirements-dev.lock
cd backend
set -a; . ../var/.env.test; set +a
ruff check . ../scripts && ruff format --check . ../scripts
pytest -q --cov=app --cov-report=term-missing --cov-fail-under=80 -rs
python ../scripts/export_openapi.py --check    # docs/openapi.json يطابق الكود
pip-audit --strict --require-hashes --disable-pip -r requirements.lock
```

الاختبارات تنشئ كل المستخدمين والبيانات بأسماء عشوائية وتنظفها. `APP_ENV=test` وحده يسمح بـ `BCRYPT_ROUNDS=4` لتسريع الاختبار.

## Flutter

```bash
cd mobile
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test --coverage --exclude-tags e2e
```

## e2e مقابل API حقيقي

```bash
# 1) شغل الـ API (مثال محلي) وأنشئ Manager بكلمة مرور عشوائية تحفظ في var/ (0600) ولا تُعرض:
cd backend && set -a; . ../var/.env; set +a
alembic upgrade head
umask 077
python3 - > ../var/e2e-manager.json <<'PY'
import json, secrets
print(json.dumps({"username": "m" + secrets.token_hex(4), "password": secrets.token_urlsafe(18)}))
PY
python3 -c 'import json;print(json.load(open("../var/e2e-manager.json"))["password"])' | \
  python -m app.cli.create_manager --password-stdin --display-name "مدير الاختبار" \
  --username "$(python3 -c 'import json;print(json.load(open("../var/e2e-manager.json"))["username"])')"
uvicorn app.main:app --host 127.0.0.1 --port 8765 &
cd ..

# 2) الرحلة عبر HTTP
python3 scripts/smoke_e2e.py --base http://127.0.0.1:8765/api/v1 --manager-file var/e2e-manager.json

# 3) التطبيق الحقيقي (واجهة + HTTP) مقابل الـ API
cd mobile
SHELVES_E2E_BASE_URL=http://127.0.0.1:8765/api/v1 \
SHELVES_E2E_MANAGER_USER=<username> SHELVES_E2E_MANAGER_PASS=<password> \
flutter test --tags e2e
```

احفظ كلمة مرور المدير في ملف بصلاحية 0600 داخل `var/` (gitignored) ولا تضعها في سجل الأوامر أو في CI logs؛
ملف CI يستخدم `::add-mask::`. دون المتغيرات الثلاثة تُتخطى اختبارات e2e (وفي CI يفشل الـ job إن ظهرت كلمة `Skip:`).

ما يغطيه `ui_e2e_test`: المدير ينشئ عاملاً من الواجهة ← العامل يغير كلمة المرور المؤقتة ← يبحث عن الرف ← يضيف 3 ← يراجع ويكتب ملاحظة ← يرسل ويرى رقم الطلب ←
المدير يبحث بالرقم ← PROCESSING ← COMPLETED ← العامل يرى «مكتمل» ← خروج.

## الحمل (NFR-13)

انظر [PERFORMANCE_REPORT.md](PERFORMANCE_REPORT.md). البذر ينشئ قاعدة منفصلة وبيانات اعتماد عشوائية في `var/perf.json` (0600).

## الاستعادة (NFR-14)

```bash
python3 scripts/restore_drill.py <source_db>     # على devstack المحلي فقط
```

انظر [RESTORE_REPORT.md](RESTORE_REPORT.md).

## CI

`.github/workflows/ci.yml`: ثلاثة jobs (backend، mobile مع بناء APK release بعنوان `https://api.invalid`، e2e). صلاحيات `contents: read`،
تبعيات بـ hashes و `--enforce-lockfile`. لم يُشغّل على GitHub في هذا الإصدار.
