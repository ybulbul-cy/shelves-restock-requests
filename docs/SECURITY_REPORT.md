# تقرير الأمان (NFR-12 / TC-42 وفحوص مرتبطة)

**التاريخ:** 2026-12-12 · **النتيجة:** PASS — كل الفحوص نُفذت، منها gitleaks و OSV في GitHub Actions run 48967306246

| الفحص | الأداة | النتيجة | الدليل |
|---|---|---|---|
| ثغرات تبعيات Python (runtime) | pip-audit `--strict --require-hashes` على `requirements.lock` | 0 ثغرات | [`reports/pip-audit.txt`](reports/pip-audit.txt) |
| ثغرات تبعيات Python (dev) | pip-audit على `requirements-dev.lock` | 0 ثغرات | نفسه |
| الأسرار في الشجرة | detect-secrets 1.5.0 | كل النتائج false positive بعد المراجعة | [`reports/secret-scan.md`](reports/secret-scan.md) |
| الأسرار في السجل والتاريخ | بحث مباشر عن القيم الحقيقية المحلية في `git log -p --all` وسجل الـ API | لا شيء | نفسه |
| SAST للـ backend | bandit 1.8.6 | 0 high، 0 low، 1 medium (B104 false positive) | [`reports/bandit.txt`](reports/bandit.txt) |
| Lint أمني | ruff بقواعد `S` (flake8-bandit) على backend و scripts | نظيف؛ الاستثناءات في `scripts/ruff.toml` موثقة السبب | `ruff check` |
| تبعيات Flutter | `flutter pub outdated`؛ إزالة `cupertino_icons` غير المستخدمة؛ تحديث `vector_math` | لا تبعية مهجورة معروفة | `mobile/pubspec.lock` |
| ثغرات التبعيات (OSV) | osv-scanner 1.9.1 في CI | **PASS**: 24 + 40 حزمة Python و 71 حزمة Dart، No issues found | CI run 48967306246 |
| Gitleaks | gitleaks 8.21.2 على كل التاريخ (محلياً وفي CI) | **PASS**: no leaks found؛ 3 نتائج راجعتها يدوياً كلها بيانات اختبار وهمية ومدرجة في `.gitleaksignore` | CI run 48967306246 |

## اختبارات أمنية آلية (كلها PASS)

| الموضوع | الاختبارات |
|---|---|
| رموز مزورة أو منتهية أو `alg=none` أو خوارزمية أخرى أو issuer/audience خاطئ | `test_tc05_*`, `test_decode_rejects_*` |
| إبطال الرموز بعد الخروج وتغيير كلمة المرور | `test_tc07_*`, `test_tc08_*` |
| حد المحاولات (متتابع ومتزامن، نافذة، مفاتيح HMAC) | `test_tc37_*` (3)، `test_rate_limit_keys_are_hashed` |
| RBAC و object-level | `test_tc06_*`, `test_tc26_*` |
| SQL injection و mass assignment | `test_tc38_*` |
| لا أسرار في logs أو الردود؛ bcrypt في DB | `test_tc39_*`, `test_password_hash_is_bcrypt_in_db`, `test_redact_hides_secrets` |
| حد الجسم، JSON تالف، الصفحات، طول البحث، UUID | `test_tc41_*`, `test_pagination_bounds`, `test_search_term_length_limit`, `test_uuid_path_validation` |
| docs مغلقة، أخطاء عامة دون تفاصيل داخلية | `test_docs_disabled_unless_enabled`, `test_unexpected_error_is_generic_500`, `test_validation_details_never_echo_input` |
| إعدادات غير آمنة ترفض البدء | `test_settings_rejects_unsafe`, `test_settings_rejects_identical_keys` |
| دور runtime محدود | `test_runtime_role_cannot_change_schema`, `test_runtime_role_is_not_superuser_or_owner` |
| X-Forwarded-For من مصدر غير موثوق | `test_client_ip_ignores_xff_from_untrusted_peer`, `test_client_ip_uses_rightmost_untrusted_hop` |
| التطبيق: release يرفض http، الرمز لا يرسل مع login | `config_test.dart`, `api_client_test.dart` |

## قرارات قبول مخاطر

| البند | القرار |
|---|---|
| لا Refresh Token، رمز 60 دقيقة | مطابق للمواصفة؛ الإبطال عبر `jti` و `token_version` |
| لا certificate pinning | المواصفة تمنع pin غير موثق؛ يعتمد على TLS ونظام الثقة في Android |
| فحص OSV و Gitleaks | أُغلق: يعملان في كل تشغيل CI ويفشلان البناء عند أي نتيجة جديدة |
