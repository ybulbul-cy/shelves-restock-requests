# تقرير الاختبار (TEST REPORT)

**التاريخ:** 2026-12-12 · **الإصدار:** v1.0.0
**الشيفرة المختبرة:** commit `66d67b8` في نسخة `git clone` نظيفة (دون `var/` ودون caches)، ثم تعديل واحد بعده يخص أمر تثبيت التبعيات في CI والتوثيق فقط.

## البيئة

| البند | القيمة |
|---|---|
| النظام | Ubuntu 24.04، kernel 6.18، 4 vCPU Intel Xeon 2.10 GHz، 16 GB RAM |
| Python | 3.12.3، venv جديدة من `requirements.lock` + `requirements-dev.lock` بـ `--require-hashes` |
| PostgreSQL | 16.15 محلي عبر `scripts/devstack.py` (أسماء وكلمات مرور عشوائية) |
| Flutter / Dart | 3.50.3 / 3.14.3، `pub get --enforce-lockfile` |
| Android SDK | غير متوفر (dl.google.com محجوب) |

## محاكاة CI من checkout نظيف (TC-46)

| الخطوة | الأمر | رمز الخروج | النتيجة |
|---|---|---|---|
| تثبيت Python | `pip install --require-hashes -r backend/requirements.lock -r backend/requirements-dev.lock` | 0 | — |
| Lint backend + scripts | `ruff check .` و `ruff format --check . ../scripts` | 0 | 59 ملفاً منسقاً، لا ملاحظات |
| اختبارات backend | `pytest -q --cov=app --cov-fail-under=80 -rs` | 0 | **127 passed**، تغطية **98.35%** |
| OpenAPI | `python scripts/export_openapi.py --check` | 0 | مطابق للكود |
| تبعيات | `pip-audit --strict --require-hashes -r requirements.lock` | 0 | لا ثغرات |
| تثبيت Flutter | `flutter pub get --enforce-lockfile` | 0 | — |
| تنسيق Dart | `dart format --output=none --set-exit-if-changed lib test` | 0 | 29 ملفاً، 0 تغيير |
| تحليل | `flutter analyze` | 0 | No issues found |
| اختبارات Flutter | `flutter test --coverage --exclude-tags e2e` | 0 | **57 passed**، تغطية **91.7%** (1663/1813 سطراً) |
| بناء APK release | `flutter build apk --release` في GitHub CI | artifact `shelves-apk-ci` (24 MB) | **PASS** (البناء فقط؛ التثبيت على جهاز NOT EXECUTED) |

ملاحظة: هذه المحاكاة كشفت خطأ في ملف CI الأول: كان يثبت `requirements-dev.lock` وحده، وهو لا يحتوي تبعيات التشغيل.
أُصلح الأمر في `.github/workflows/ci.yml` و README و TESTING.md، وأعيد التشغيل بنجاح.

## e2e مقابل API حقيقي (بديل TC-45 دون APK)

| الاختبار | النتيجة |
|---|---|
| `scripts/smoke_e2e.py` (HTTP): مدير ينشئ عاملاً وكتالوجاً، العامل يغير الكلمة المؤقتة ويرسل ويعيد بنفس Idempotency-Key، المدير يعالج ويكمل (تحديث قديم = 409)، العامل يرى COMPLETED، الخروج يبطل الرمز | PASS (رمز 0) |
| `mobile/test/e2e/api_e2e_test.dart` | PASS |
| `mobile/test/e2e/ui_e2e_test.dart`: الواجهة الحقيقية من الإنشاء حتى «مكتمل» | PASS |

`flutter test --tags e2e`: 2 passed، دون أي Skip.

## توزيع اختبارات الـ backend

| المجموعة | الملف | المواضيع |
|---|---|---|
| auth | `tests/api/test_auth_api.py` | دخول، 401 عامة، رموز مزورة/منتهية، تغيير كلمة المرور، خروج، كلمة مؤقتة، حد المحاولات |
| catalog | `tests/api/test_catalog_api.py` | أصناف، رفوف، روابط، حدود الحالة، إخفاء المؤرشف |
| requests | `tests/api/test_requests_api.py` | إنشاء، رفض كامل، idempotency، عزل العمال، تصفية، دورة الحالة، 409، لوحة |
| users | `tests/api/test_users_api.py` | دورة العامل، تكرار، حقن الدور، 403، CLI |
| concurrency | `tests/integration/test_concurrency.py` | نفس المفتاح متزامناً، أرقام فريدة، سباق التعطيل، تغييرات حالة متزامنة، محاولات دخول متزامنة |
| database | `tests/integration/test_database_rules.py` | triggers، صلاحيات runtime، فشل وسط المعاملة، التنظيف، dev_seed |
| platform | `tests/integration/test_platform.py` | المخطط، ready/live، injection، mass assignment، حد الجسم، غلاف الأخطاء، docs، logs، صفحات، تبديل الحساب |
| unit | `tests/unit/*` | أدوات مشتركة، bcrypt، JWT، الإعدادات |

## فحوص أخرى منفذة

| الفحص | النتيجة | التقرير |
|---|---|---|
| الحمل NFR-13 | PASS | [PERFORMANCE_REPORT.md](PERFORMANCE_REPORT.md) |
| النسخ والاستعادة NFR-14 | PASS للتجربة | [RESTORE_REPORT.md](RESTORE_REPORT.md) |
| الأمان NFR-12 | الفحوص المتاحة PASS | [SECURITY_REPORT.md](SECURITY_REPORT.md) |
| `alembic upgrade head` ثم `downgrade base` ثم `upgrade` | PASS | — |
| `docker compose config` | PASS | — |
| `systemd-analyze verify` للوحدات | لا أخطاء سوى غياب `/opt/shelves` على مضيف البناء | — |

## ما لم يُنفذ

- بناء APK وتثبيته وتشغيل الرحلة على جهاز أو محاكي (NFR-16، TC-45).
- تشغيل CI على GitHub (TC-46 على GitHub).
- نشر TLS حقيقي و nginx (TC-40 جزئياً).

## تشغيل CI على GitHub (2026-12-12)

GitHub Actions run 48967306246 على المستودع الخاص، commit 65708c4: كل الوظائف success.

| الوظيفة | النتيجة |
|---|---|
| backend | ruff نظيف، 127 passed، coverage 98.63%، OpenAPI مطابق، pip-audit بلا ثغرات |
| mobile | format و analyze نظيفان، اختبارات الوحدة والواجهة PASS، APK release بُني وحُفظ |
| security | gitleaks: no leaks found (6 commits)؛ OSV: No issues found (135 حزمة) |
| e2e | smoke PASS، Flutter e2e مقابل API حقيقي 2 passed بلا Skip، السجل بلا أسرار |
