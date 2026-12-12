# مصفوفة القبول (Acceptance Matrix)

**الإصدار:** v1.0.0 · **التاريخ:** 2026-12-12 · المواصفة: [`SRS.md`](SRS.md)

## معنى النتائج

- **PASS**: نُفذ وتحقق باختبار آلي أو تشغيل فعلي، والدليل مذكور.
- **IMPLEMENTED**: الكود والإعداد موجودان ومختبران جزئياً، لكن جزءاً من شرط القبول يحتاج بيئة لم تتوفر.
- **NOT EXECUTED**: لم يمكن تشغيله في بيئة البناء؛ السبب مذكور.

## الملخص

| الفئة | العدد | PASS | IMPLEMENTED | NOT EXECUTED |
|---|---|---|---|---|
| Functional (FR) | 44 | 44 | 0 | 0 |
| Non-functional (NFR) | 18 | 14 | 3 | 1 |
| **المجموع** | **62** | **58 (93.5%)** | **3** | **1** |

اختبارات القبول TC-01..TC-48: 46 PASS، و TC-40 IMPLEMENTED (ينتظر TLS حقيقي)، و TC-45 NOT EXECUTED
(البديل الذي نُفذ: الرحلة الكاملة نفسها عبر واجهة التطبيق الحقيقية مقابل API حقيقي، PASS).

**بوابات لم تتحقق، لذلك لا يُدعى قبول 100%:** APK موقع ومثبت ومختبر على جهاز Android، نشر TLS حقيقي، تشغيل CI على GitHub،
Gitleaks وقاعدة ثغرات Flutter.

اختصارات المسارات: `B` = `backend/app`، `BT` = `backend/tests`، `M` = `mobile/lib`، `MT` = `mobile/test`.

## المتطلبات الوظيفية

| ID | التنفيذ | الاختبارات | النتيجة | الدليل |
|---|---|---|---|---|
| FR-A01 | `B/modules/auth/router.py`, `service.py`; `M/state/session.dart` | TC-03 `test_tc03_login_each_role_and_me`; `session_test`, `app_test` (login) | PASS | TEST_REPORT |
| FR-A02 | `B/modules/auth/service.py` (رسالة عامة، bcrypt وهمي) | TC-04 `test_tc04_*`; `test_burn_password_check_runs_for_empty_and_long` | PASS | TEST_REPORT |
| FR-A03 | `GET /auth/me` | TC-03 | PASS | TEST_REPORT |
| FR-A04 | `B/core/security.py` (exp 60 min) | TC-05 `test_tc05_*`, `test_decode_rejects_bad_claims`; `session_test` (401 ينهي الجلسة) | PASS | TEST_REPORT |
| FR-A05 | `POST /auth/change-password`, `token_version` | TC-07 `test_tc07_*`; `app_test` (password change) | PASS | TEST_REPORT |
| FR-A06 | `revoked_tokens`; `M/state/session.dart` | TC-08 `test_tc08_*`, TC-48; `session_test` (logout، دون شبكة) | PASS | TEST_REPORT |
| FR-A07 | `B/cli/create_manager.py` | TC-09 `test_tc09_*`, `test_cli_interactive_ok`, `test_cli_interactive_password_mismatch` | PASS | TEST_REPORT |
| FR-A08 | `B/modules/auth/deps.py`; شاشة التغيير الإجباري | TC-10 `test_tc10_*`; `app_test` (temporary password) | PASS | TEST_REPORT |
| FR-U01 | `B/modules/users/router.py`; `M/ui/screens/manager_screens.dart` | TC-11, TC-12 `test_tc12_duplicate_username_*`, `test_create_worker_rejects_role_injection`; `manager_admin_test` (workers) | PASS | TEST_REPORT |
| FR-U02 | `GET/PATCH /users` | TC-11, `test_users_list_*`, `test_users_patch_rules`; `manager_admin_test` | PASS | TEST_REPORT |
| FR-U03 | `POST /users/{id}/reset-password` | TC-11; `manager_admin_test` (reset مع تأكيد) | PASS | TEST_REPORT |
| FR-P01 | `B/modules/catalog/router.py` | TC-12 `test_tc12_duplicate_sku_*`, `test_product_validation`; `manager_admin_test` (products) | PASS | TEST_REPORT |
| FR-P02 | `PATCH /products/{id}` | TC-13 `test_tc13_*`; `manager_admin_test` (archive, edit) | PASS | TEST_REPORT |
| FR-P03 | `GET /products?q&is_active&page` | TC-13; `manager_admin_test` (archived filter) | PASS | TEST_REPORT |
| FR-S01 | `POST /shelves` | TC-12, TC-14 `test_tc14_*`; `manager_admin_test` (shelves) | PASS | TEST_REPORT |
| FR-S02 | `PATCH /shelves/{id}` | TC-14 | PASS | TEST_REPORT |
| FR-S03 | فلترة الدور في `GET /shelves` | TC-14 (العامل لا يرى المؤرشف)، `test_shelves_pagination_order` | PASS | TEST_REPORT |
| FR-L01 | `POST /shelves/{id}/products`، قيد `(shelf_id, product_id)` | TC-15 `test_tc15_*` | PASS | TEST_REPORT |
| FR-L02 | schemas + DB check constraints | TC-16, TC-17 `test_tc17_*`; `manager_admin_test` (low ≤ critical) | PASS | TEST_REPORT |
| FR-L03 | `B/core/common.py` `stock_status` | TC-16 `test_tc16_*`, `test_stock_status_boundaries`; `models_test` | PASS | TEST_REPORT |
| FR-L04 | `PATCH /shelves/{id}/products/{link_id}` (Manager) | TC-18 `test_tc18_*`; `manager_admin_test` (edit link + Switch) | PASS | TEST_REPORT |
| FR-L05 | فلترة العامل + تحقق الإنشاء | TC-18, TC-21, `test_creates_race_with_link_deactivation` | PASS | TEST_REPORT |
| FR-R01 | `POST /requests`, `RequestCreate` | TC-19, TC-20 | PASS | TEST_REPORT |
| FR-R02 | `M/state/cart.dart` | TC-33 `cart_test` (+/−، لا سالب)، `app_test` | PASS | TEST_REPORT |
| FR-R03 | `cart.dart` | TC-33 `cart_test` (صفر يحذف البند) | PASS | TEST_REPORT |
| FR-R04 | شاشة المراجعة `worker_screens.dart` | TC-33 `app_test`، `ui_e2e_test` | PASS | TEST_REPORT |
| FR-R05 | `request_number_seq`، حالة PENDING | TC-19, `test_parallel_creates_get_unique_numbers` | PASS | TEST_REPORT |
| FR-R06 | snapshots و history في `B/modules/requests/service.py` | TC-19, TC-13 (snapshot لا يتغير), TC-22 | PASS | TEST_REPORT |
| FR-R07 | Idempotency-Key + قيد فريد | TC-23 (متتابع ومتزامن), TC-24, TC-34 `cart_test` (نفس المفتاح بعد timeout) | PASS | TEST_REPORT |
| FR-R08 | التحقق داخل معاملة واحدة | TC-20, TC-21, TC-22 | PASS | TEST_REPORT |
| FR-R09 | لا مسارات تعديل/حذف + triggers | TC-25, `test_history_items_and_request_facts_are_immutable` | PASS | TEST_REPORT |
| FR-R10 | فلترة المالك، 404 لطلب غيره | TC-26; `app_test` (تفاصيل العامل بلا أزرار حالة) | PASS | TEST_REPORT |
| FR-R11 | `GET /requests` filters | TC-27; `manager_admin_test` (status, number, shelf, worker) | PASS | TEST_REPORT |
| FR-R12 | `TRANSITIONS` في `B/core/common.py` | TC-28, TC-29, `test_transition_matrix_is_exactly_section_5`, TC-06; `models_test` | PASS | TEST_REPORT |
| FR-R13 | سبب إلزامي للإلغاء | TC-30 (API و UI) | PASS | TEST_REPORT |
| FR-R14 | `expected_version` + `FOR UPDATE` + trigger version | TC-31 (متتابع ومتزامن)؛ `app_test` (409 يعيد التحميل) | PASS | TEST_REPORT |
| FR-R15 | `request_status_history` | TC-28 | PASS | TEST_REPORT |
| FR-R16 | لا حركة مخزون | TC-32 `test_tc28_tc32_*` | PASS | TEST_REPORT |
| FR-R17 | شاشة النجاح بعد تأكيد الخادم فقط | TC-34 `cart_test` (UC-02.8/9)، `app_test`، `ui_e2e_test` | PASS | TEST_REPORT |
| FR-D01 | `GET /dashboard/summary` | TC-35 `test_tc35_*`; `app_test` (dashboard) | PASS | TEST_REPORT |
| FR-D02 | تحديث يدوي وإعادة تحميل بعد الانتقال | `paged_test`, `app_test`, `ui_e2e_test` | PASS | TEST_REPORT |
| FR-D03 | `Paging` في `B/core/common.py`; `M/state/paged.dart` | TC-27, `test_pagination_bounds`; `paged_test` | PASS | TEST_REPORT |
| FR-X01 | حالات Loading/Empty/Error/Retry/Success | TC-36 `app_test` (restore retry, errors)، `paged_test` | PASS | TEST_REPORT |
| FR-X02 | شجرة شاشات حسب الدور + رفض الخادم | TC-06, TC-48 `test_tc48_account_switch_isolated`; `app_test` (401 on manager screen) | PASS | TEST_REPORT |

## المتطلبات غير الوظيفية

| ID | التنفيذ | الاختبارات | النتيجة | الدليل / السبب |
|---|---|---|---|---|
| NFR-01 | `M/core/config.dart` (release يرفض http)، `usesCleartextTraffic=false`، `network_security_config.xml`، مثال `deploy/nginx/shelves.conf` | `config_test` (release rejects http) | **IMPLEMENTED** | لم يُنشر خادم بشهادة TLS حقيقية ولم يُبنَ APK release |
| NFR-02 | bcrypt cost 12 (قياس 308 ms)، حد 72 بايت | `test_hash_and_verify_roundtrip_and_no_truncation`, `test_password_policy_reasons`, `test_password_hash_is_bcrypt_in_db`, TC-39 | PASS | SECURITY.md |
| NFR-03 | `B/core/security.py` | TC-05, `test_issue_and_decode`, `test_decode_rejects_*` | PASS | TEST_REPORT |
| NFR-04 | dependencies لكل مسار، الدور من DB | TC-06, TC-26, TC-38 | PASS | TEST_REPORT |
| NFR-05 | `M/core/token_store.dart` (flutter_secure_storage)، `allowBackup=false`، `data_extraction_rules.xml` | `session_test`, `api_client_test` | **IMPLEMENTED** | التخزين الآمن لم يُشغل على جهاز Android حقيقي |
| NFR-06 | `B/modules/auth/ratelimit.py` | TC-37 (3 اختبارات)، `test_rate_limit_keys_are_hashed`، `test_client_ip_*` | PASS | TEST_REPORT |
| NFR-07 | ORM، escaping لـ LIKE، validation | TC-38, `test_like_pattern_escapes_wildcards`، bandit | PASS | SECURITY_REPORT |
| NFR-08 | أدوار migrator/runtime، شبكة داخلية، `.env.example` فارغ | `test_runtime_role_*`؛ `docker compose config` | PASS | DATABASE.md |
| NFR-09 | `B/core/logging.py`، triggers للسجل | TC-39, `test_redact_hides_secrets`, `test_history_items_and_request_facts_are_immutable` | PASS | TEST_REPORT |
| NFR-10 | حد 64 KiB، صفحات ≤ 100، `statement_timeout`، مهل dio 10s/30s | TC-41, `test_pagination_bounds`, `test_search_term_length_limit` | PASS | TEST_REPORT |
| NFR-11 | لا CORS، docs مغلقة ومحظورة في production | `test_docs_disabled_unless_enabled`, `test_settings_rejects_unsafe` | PASS | TEST_REPORT |
| NFR-12 | pip-audit، detect-secrets، bandit، gitleaks 8.21.2، osv-scanner 1.9.1 (وظيفة `security` في CI) | TC-42 | **PASS** | GitHub Actions run 48967306246: gitleaks على كل التاريخ بلا تسريبات، OSV على 3 lockfiles (135 حزمة) بلا ثغرات — SECURITY_REPORT |
| NFR-13 | فهارس، معاملات قصيرة | TC-43 `scripts/perf/load.py` | PASS | PERFORMANCE_REPORT (p95: 275/357/276 ms، 0% 5xx)؛ انحراف البيئة موثق |
| NFR-14 | `deploy/backup/*`، `scripts/restore_drill.py` | TC-44 | **IMPLEMENTED** | تجربة الاستعادة PASS (RTO 3.6 s، تطابق كامل)؛ الجدولة اليومية و RPO/RTO في الإنتاج لم تُنفذ — RESTORE_REPORT |
| NFR-15 | `B/core/config.py` | `test_settings_rejects_unsafe`, `test_settings_rejects_identical_keys`، فحص الأسرار | PASS | SECURITY_REPORT |
| NFR-16 | `minSdk` = 24 (`flutter.minSdkVersion`، و `flutter_secure_storage` يطلب 24)، RTL، text scaling، أهداف لمس 48 px | `app_test` (200% text، 48 px)، TC-36 | **NOT EXECUTED** | بُني APK release في GitHub CI (artifact `shelves-apk-ci`)، لكنه لم يُثبت على جهاز Android حقيقي. API 23 غير مدعوم لأن التبعيات تتطلب 24 |
| NFR-17 | ruff، dart format/analyze، Alembic، OpenAPI، `.github/workflows/ci.yml`، التوثيق | TC-46 | **PASS** | GitHub Actions run 48967306246 على مستودع خاص: backend و mobile و security و e2e كلها success |
| NFR-18 | `B/cli/cleanup.py`، `deploy/cleanup/*.timer` | TC-47 `test_tc47_cleanup_only_removes_expired` | PASS | TEST_REPORT |

## اختبارات القبول TC-01..TC-48

| TC | الاختبار الآلي | النتيجة |
|---|---|---|
| TC-01 | `test_tc01_schema_and_ready` | PASS |
| TC-02 | `test_tc02_db_down_ready_503_live_200`, `test_ready_503_when_migrations_behind` | PASS |
| TC-03 | `test_tc03_login_each_role_and_me`; `session_test` | PASS |
| TC-04 | `test_tc04_generic_401_for_wrong_password_unknown_and_disabled` | PASS |
| TC-05 | `test_tc05_missing_forged_expired_bad_issuer` | PASS |
| TC-06 | `test_tc06_worker_cannot_use_manager_endpoints` | PASS |
| TC-07 | `test_tc07_change_password_invalidates_old_tokens` | PASS |
| TC-08 | `test_tc08_logout_revokes_only_that_jti` | PASS |
| TC-09 | `test_tc09_cli_creates_manager_without_defaults` | PASS |
| TC-10 | `test_tc10_temporary_password_gate`; `app_test` | PASS |
| TC-11 | `test_tc11_worker_lifecycle`; `manager_admin_test` | PASS |
| TC-12 | `test_tc12_duplicate_sku_and_shelf_code_after_normalisation`, `test_tc12_duplicate_username_after_normalisation` | PASS |
| TC-13 | `test_tc13_product_crud_search_archive_restore` | PASS |
| TC-14 | `test_tc14_shelf_crud_and_worker_visibility` | PASS |
| TC-15 | `test_tc15_link_duplicates_and_invalid_targets` | PASS |
| TC-16 | `test_tc16_stock_status_boundaries` | PASS |
| TC-17 | `test_tc17_invalid_thresholds_rejected_without_change` | PASS |
| TC-18 | `test_tc18_disabled_link_or_archived_product_hidden_from_worker` | PASS |
| TC-19 | `test_tc19_valid_multi_item_request` | PASS |
| TC-20 | `test_tc20_invalid_quantities_and_item_counts` | PASS |
| TC-21 | `test_tc21_foreign_or_inactive_items_roll_back_everything` | PASS |
| TC-22 | `test_tc22_failure_mid_transaction_leaves_nothing` | PASS |
| TC-23 | `test_tc23_tc34_idempotent_retry_returns_original`, `test_tc23_same_key_concurrently_creates_one` | PASS |
| TC-24 | `test_tc24_same_key_different_payload_conflicts` | PASS |
| TC-25 | `test_tc25_no_api_edits_or_deletes_requests` | PASS |
| TC-26 | `test_tc26_workers_only_see_their_own` | PASS |
| TC-27 | `test_tc27_manager_filters_search_and_paging`; `manager_admin_test` | PASS |
| TC-28 | `test_tc28_tc32_full_lifecycle_does_not_touch_stock` | PASS |
| TC-29 | `test_tc29_illegal_transitions_conflict_without_event` | PASS |
| TC-30 | `test_tc30_cancel_needs_reason`; `app_test` | PASS |
| TC-31 | `test_tc31_stale_version_conflict`, `test_tc31_concurrent_status_changes_one_wins`; `app_test` | PASS |
| TC-32 | `test_tc28_tc32_full_lifecycle_does_not_touch_stock` | PASS |
| TC-33 | `cart_test`; `app_test` (worker builds a cart) | PASS |
| TC-34 | `test_tc23_tc34_*`; `cart_test` (timeout keeps cart and key) | PASS |
| TC-35 | `test_tc35_dashboard_matches_database`; `app_test` | PASS |
| TC-36 | `app_test` (RTL، أخطاء، retry، 200% text، 48 px) | PASS (widget tests؛ لا جهاز) |
| TC-37 | `test_tc37_*` (3) | PASS |
| TC-38 | `test_tc38_injection_strings_are_data`, `test_tc38_mass_assignment_rejected` | PASS |
| TC-39 | `test_tc39_logs_and_responses_hold_no_secrets`; فحص الأسرار | PASS |
| TC-40 | `config_test`, `test_docs_disabled_unless_enabled`, `test_runtime_role_*`, compose | IMPLEMENTED (TLS حقيقي لم يُنشر) |
| TC-41 | `test_tc41_body_limit_and_malformed_json`, `test_pagination_bounds` | PASS |
| TC-42 | pip-audit، detect-secrets، bandit، gitleaks، OSV | PASS (CI run 48967306246) |
| TC-43 | `scripts/perf/load.py` | PASS |
| TC-44 | `scripts/restore_drill.py` | PASS |
| TC-45 | — (APK)؛ البديل `ui_e2e_test` + `api_e2e_test` + `scripts/smoke_e2e.py` مقابل API حقيقي | NOT EXECUTED (البديل PASS) |
| TC-46 | `.github/workflows/ci.yml` على GitHub Actions | PASS (CI run 48967306246) |
| TC-47 | `test_tc47_cleanup_only_removes_expired` | PASS |
| TC-48 | `test_tc48_account_switch_isolated`; `session_test`, `app_test` (logout يمسح السلة) | PASS |
