# قاعدة البيانات (DATABASE)

PostgreSQL 16. الترحيل الوحيد في v1.0.0: `backend/alembic/versions/7c1e4a9b2d30_initial_schema.py`
(upgrade و downgrade مختبران على قاعدة نظيفة).

## الأدوار (NFR-08)

| الدور | الصلاحيات | الاستخدام |
|---|---|---|
| superuser الحاوية | كامل | تهيئة أول مرة فقط (`deploy/db-init/10-roles.sh`) |
| migrator | يملك المخطط وقاعدة البيانات، DDL | `alembic upgrade head` فقط (`MIGRATION_DATABASE_URL`) |
| runtime | `SELECT, INSERT, UPDATE, DELETE` على الجداول، `USAGE, SELECT` على التسلسلات، دون DDL ودون superuser | الـ API (`DATABASE_URL`) |

الأسماء وكلمات المرور يحددها المشغل في `.env` ولا قيم افتراضية لها. اختبارات
`test_runtime_role_cannot_change_schema` و `test_runtime_role_is_not_superuser_or_owner` تثبت ذلك.

## الجداول

| الجدول | أهم الأعمدة | القيود |
|---|---|---|
| `users` | `username`, `display_name`, `password_hash`, `role` (WORKER/MANAGER), `is_active`, `must_change_password`, `token_version` | username فريد ومطبع `lower(btrim())` وطوله 3–64؛ `token_version ≥ 1` |
| `products` | `sku`, `name`, `unit`, `is_active` | `sku` فريد ويطابق `^[a-z0-9_-]{1,64}$`؛ الاسم 1–120؛ الوحدة 1–30 |
| `shelves` | `code`, `name`, `location`, `is_active` | `code` فريد بنفس صيغة SKU؛ الموقع اختياري ≤ 200 |
| `product_on_shelves` | `shelf_id`, `product_id`, `current_quantity`, `critical_threshold`, `low_threshold`, `is_active` | `(shelf_id, product_id)` فريد؛ `0 ≤ critical < low ≤ 999999`؛ `0 ≤ current ≤ 999999` |
| `requests` | `request_number`, `worker_id`, `shelf_id`, snapshots للعامل والرف، `status`, `note`, `version`, `idempotency_key`, `payload_hash` | `request_number` فريد `^SH-[0-9]{8,}$`؛ `(worker_id, idempotency_key)` فريد؛ `version ≥ 1` |
| `request_items` | `request_id`, `product_on_shelf_id`, `product_id`, snapshots (sku, name, unit), `quantity` | `quantity` 1–9999؛ `(request_id, product_id)` فريد |
| `request_status_history` | `request_id`, `sequence`, `from_status`, `to_status`, `actor_id`, `actor_name_snapshot`, `note` | `(request_id, sequence)` فريد؛ الحدث الأول بلا `from_status` |
| `revoked_tokens` | `jti`, `user_id`, `expires_at` | فهرس على `expires_at` للتنظيف |
| `login_rate_limits` | `key_hash` (HMAC)، `window_started_at`, `attempts`, `blocked_until` | لا يخزن username أو IP كنص صريح |

كل المفاتيح الأجنبية `ON DELETE RESTRICT`؛ لا حذف فعلي للأصناف والرفوف والعمال، بل `is_active = false`.

## الفهارس

`requests` مفهرس على `(created_at DESC, id)` ومع كل من `status` و `shelf_id` و `worker_id`
لدعم القوائم المرتبة بالأحدث والتصفية مع keyset/offset pagination. الروابط مفهرسة على `shelf_id` و `product_id`.

## الحماية داخل قاعدة البيانات

- `request_number_seq`: تسلسل مستقل (فجوات مسموحة، لا `MAX+1`).
- `trg_request_items_append_only` و `trg_request_status_history_append_only`: أي UPDATE أو DELETE يرفع خطأ `42501`.
- `trg_requests_guard`: يمنع حذف الطلب ويمنع تعديل الحقائق الثابتة (الرقم، العامل، الرف، snapshots، الملاحظة، المفتاح، hash، وقت الإنشاء)، ويفرض أن `version` يزيد بواحد في كل تحديث.

هذه الحماية تعمل حتى لو حاول كود خاطئ أو حساب runtime التعديل مباشرة (`test_history_items_and_request_facts_are_immutable`).

## حالة المخزون (FR-L03)

لا تخزن الحالة؛ تحسب عند القراءة:

| الشرط | الحالة |
|---|---|
| `q ≤ critical` | `CRITICAL` |
| `critical < q ≤ low` | `LOW` |
| `q > low` | `AVAILABLE` |

## التنظيف (NFR-18)

`python -m app.cli.cleanup` يحذف فقط `revoked_tokens` التي انتهى رمزها و `login_rate_limits` المنتهية،
ولا يلمس الطلبات أو العناصر أو السجل (`test_tc47_cleanup_only_removes_expired`). مثال جدولة كل ساعة:
`deploy/cleanup/shelves-cleanup.timer`.

## الترحيل والتراجع

```bash
alembic upgrade head      # بحساب migrator
alembic downgrade -1      # يحذف كل الجداول والـ triggers والتسلسل؛ للتطوير فقط
```

قبل أي ترحيل في الإنتاج: نسخة احتياطية مشفرة (`deploy/backup/backup.sh`)، ثم الترحيل، ثم `GET /api/v1/health/ready`.
