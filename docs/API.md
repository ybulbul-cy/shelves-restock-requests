# واجهة البرمجة (API)

- البادئة: `/api/v1` · الصيغة: JSON · الوقت: ISO 8601 بتوقيت UTC.
- العقد الكامل المولد من الكود: [`openapi.json`](openapi.json) (يُحدَّث بـ `python scripts/export_openapi.py` ويُفحص في CI بـ `--check`).
- `/api/v1/docs` و `/api/v1/openapi.json` معطلان إلا عند `ENABLE_API_DOCS=true`، والخادم يرفض هذا الإعداد في `APP_ENV=production` (NFR-11).

## المصادقة

`Authorization: Bearer <access_token>` لكل المسارات ما عدا `auth/login` و `health/*`.
الرمز JWT HS256 صالح 60 دقيقة، ولا Refresh Token. عند 401 يعيد التطبيق المستخدم إلى شاشة الدخول.
صاحب كلمة المرور المؤقتة يستطيع فقط: `me`، `change-password`، `logout` (غير ذلك 403 `PASSWORD_CHANGE_REQUIRED`).

## المسارات

| الطريقة والمسار | الدور | الوصف |
|---|---|---|
| `POST /auth/login` | عام | `{username, password}` ← `{access_token, token_type, expires_in, user}` |
| `GET /auth/me` | أي مستخدم | الحساب والدور و `must_change_password` |
| `POST /auth/change-password` | أي مستخدم | `{current_password, new_password}`؛ يبطل كل الرموز السابقة |
| `POST /auth/logout` | أي مستخدم | يبطل `jti` الحالي؛ 204 |
| `GET /users` · `POST /users` | Manager | قائمة العمال (`q`, `is_active`, صفحات) · إنشاء `{username, display_name, temporary_password}` |
| `GET/PATCH /users/{id}` | Manager | عرض · تعديل `display_name` و `is_active` |
| `POST /users/{id}/reset-password` | Manager | `{temporary_password}`؛ يبطل رموز العامل ويفرض التغيير |
| `GET /products` · `POST /products` | Manager | بحث بالاسم أو SKU، تصفية `is_active` · إنشاء `{sku, name, unit}` |
| `GET/PATCH /products/{id}` | Manager | تعديل الاسم و SKU والوحدة، أرشفة واستعادة بـ `is_active` |
| `GET /shelves` · `POST /shelves` | الجميع للقراءة (العامل يرى النشط فقط) · Manager للإنشاء | `{code, name, location?}` |
| `GET/PATCH /shelves/{id}` | كذلك | العامل يحصل على 404 للرف المؤرشف |
| `GET /shelves/{id}/products` | الجميع (العامل يرى الروابط النشطة لأصناف نشطة فقط) | `q`, `stock_status` (CRITICAL/LOW/AVAILABLE), `is_active` |
| `POST /shelves/{id}/products` | Manager | `{product_id, current_quantity, critical_threshold, low_threshold}` |
| `PATCH /shelves/{id}/products/{link_id}` | Manager | تعديل الرصيد والحدود و `is_active` |
| `POST /requests` | Worker | ترويسة `Idempotency-Key: <UUID>` إلزامية؛ `{shelf_id, items:[{product_on_shelf_id, quantity}], note?}` ← 201 (جديد) أو 200 (إعادة لنفس الطلب) |
| `GET /requests` | Worker (طلباته فقط) · Manager (الكل) | `status`, `shelf_id`, `worker_id` (Manager), `from`, `to`, `q` (رقم الطلب)، صفحات |
| `GET /requests/{id}` | المالك أو Manager | العناصر والسجل؛ طلب عامل آخر يعيد 404 |
| `PATCH /requests/{id}/status` | Manager | `{status, expected_version, note?}`؛ `note` إلزامية عند CANCELLED |
| `GET /dashboard/summary` | Manager | عدادات حالات الطلب |
| `GET /health/live` · `GET /health/ready` | عام | live = العملية تعمل · ready = DB متاحة والترحيل في آخر نسخة (وإلا 503) |

الصفحات: `page ≥ 1`، `page_size` من 1 إلى 100 (الافتراضي 20)، والرد `{items, page, page_size, total}`.
البحث `q` حتى 120 حرفاً، وأحرف `%` و `_` تعامل كنص عادي.

## مصفوفة الحالات (SRS §5)

| من \ إلى | PROCESSING | COMPLETED | CANCELLED |
|---|---|---|---|
| PENDING | ✓ | ✗ (409) | ✓ مع سبب |
| PROCESSING | ✗ | ✓ | ✓ مع سبب |
| COMPLETED / CANCELLED | ✗ | ✗ | ✗ |

`expected_version` يجب أن يساوي `version` الحالي، وإلا 409 دون أي تغيير. كل انتقال ناجح يزيد `version` بواحد ويضيف حدثاً في السجل.

## الأخطاء

كل خطأ بالشكل نفسه:

```json
{"error": {"code": "CONFLICT", "message": "…", "details": [{"field": "expected_version", "reason": "stale"}], "request_id": "…"}}
```

| HTTP | `code` | متى |
|---|---|---|
| 401 | `UNAUTHORIZED` / `INVALID_CREDENTIALS` | رمز مفقود أو غير صالح أو مبطل · دخول فاشل (رسالة عامة واحدة) |
| 403 | `FORBIDDEN` / `PASSWORD_CHANGE_REQUIRED` | دور غير مسموح · كلمة مؤقتة |
| 404 | `NOT_FOUND` | غير موجود أو غير مسموح برؤيته |
| 405 | `METHOD_NOT_ALLOWED` | طريقة غير مدعومة (لا يوجد تعديل أو حذف للطلبات) |
| 409 | `CONFLICT` | تكرار بعد التطبيع، انتقال غير مسموح، `expected_version` قديم، نفس Idempotency-Key بمحتوى مختلف |
| 413 | `PAYLOAD_TOO_LARGE` | الجسم أكبر من 64 KiB |
| 422 | `VALIDATION_ERROR` | JSON تالف، حقول غير صالحة، أو حقول غير معروفة (mass assignment) |
| 429 | `TOO_MANY_ATTEMPTS` | تجاوز حد محاولات الدخول؛ مع `Retry-After` |
| 500 | `INTERNAL_ERROR` | رسالة عامة دون تفاصيل داخلية |
| 503 | `NOT_READY` | قاعدة البيانات غير متاحة أو الترحيل متأخر |

`details` لا تعيد قيمة الإدخال نفسها (`test_validation_details_never_echo_input`). كل رد يحمل `X-Request-ID`.

## مثال: إرسال طلب وإعادة المحاولة بأمان

```bash
KEY=$(python3 -c 'import uuid; print(uuid.uuid4())')
curl -sS https://api.example.invalid/api/v1/requests \
  -H "Authorization: Bearer $TOKEN" -H "Idempotency-Key: $KEY" -H 'Content-Type: application/json' \
  -d '{"shelf_id":"…","items":[{"product_on_shelf_id":"…","quantity":3}],"note":"قبل الظهر"}'
# عند timeout: أعد الإرسال بنفس KEY ونفس المحتوى ← 200 بالطلب نفسه، لا تكرار.
```
