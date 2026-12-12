# البنية (Architecture)

## الصورة العامة

```
 تطبيق Android (Flutter)  ──HTTPS──▶  reverse proxy (TLS, limit_req, 64 KiB)  ──▶  FastAPI (uvicorn)
                                                                                        │
                                                                         runtime role (DML فقط)
                                                                                        ▼
                                                                                PostgreSQL 16
                                                          migrator role (DDL) ◀── alembic upgrade head
```

- لا واجهة ويب، ولا CORS، ولا رفع ملفات.
- قاعدة البيانات على شبكة Docker داخلية (`internal: true`) دون منفذ منشور.
- الـ API يستمع على loopback فقط (`127.0.0.1:${API_PORT}`)، والهاتف يصل عبر proxy بـ TLS.

## Backend (`backend/app`)

| الوحدة | المسؤولية |
|---|---|
| `core/config.py` | `Settings` من متغيرات البيئة فقط (`env_file=None`)، ورفض البدء عند إعداد ناقص أو غير آمن (NFR-15). |
| `core/security.py` | bcrypt، سياسة كلمة المرور، إصدار/تحقق JWT HS256، مفاتيح HMAC. |
| `core/errors.py` | غلاف الأخطاء الموحد `{"error":{code,message,details,request_id}}` وmiddleware حد الحجم وrequest_id. |
| `core/logging.py` | structured JSON logs مع حجب الأسرار. |
| `core/common.py` | تنظيف النصوص، escaping لأنماط LIKE، حساب حالة المخزون، مصفوفة الانتقالات، hash المحتوى للـ idempotency، عنوان العميل من trusted proxy. |
| `db/` | النماذج (SQLAlchemy 2)، الـ session مع `statement_timeout`. |
| `modules/auth` | login, me, logout, change-password، rate limit دائم في PostgreSQL، التحقق من الرمز والدور وحالة الحساب من DB في كل طلب. |
| `modules/users` | إدارة العمال (Manager فقط). |
| `modules/catalog` | الأصناف، الرفوف، روابط الصنف بالرف وحدود المخزون، لوحة المدير. |
| `modules/requests` | إنشاء الطلب بمعاملة واحدة مع Idempotency-Key، القوائم، التفاصيل، انتقال الحالة بـ `expected_version` و `SELECT … FOR UPDATE`. |
| `modules/health` | `/health/live` و `/health/ready` (تفحص الاتصال وأن الترحيل في آخر نسخة). |
| `cli/` | `create_manager`، `dev_seed` (يرفض في production)، `cleanup` (NFR-18). |

### تدفق إنشاء طلب

1. التحقق من الرمز (توقيع، `exp`, `nbf`, `iss`, `aud`, `jti` غير مبطل، `tv` يساوي `token_version` في DB، الحساب نشط، الدور WORKER، لا كلمة مؤقتة).
2. التحقق من `Idempotency-Key` (UUID) والجسم (1–100 عنصر فريد، كمية 1–9999، ملاحظة ≤ 500).
3. البحث عن طلب للعامل نفسه بنفس المفتاح: نفس المحتوى (hash لا يتأثر بترتيب العناصر) يعيد 200 بالطلب الأصلي وحالته الحالية، ومحتوى مختلف 409. القيد الفريد `(worker_id, idempotency_key)` يحسم السباق عند إرسالين متزامنين: الخاسر يرجع إلى إعادة الطلب الأصلي.
4. داخل معاملة واحدة وبقفل بترتيب ثابت (الرف ثم الروابط ثم الأصناف): التحقق أن كل ربط نشط وفي الرف نفسه وأن الصنف والرف غير مؤرشفين؛ أي خطأ يلغي المعاملة كلها (FR-R08).
5. `request_number` من `request_number_seq` بصيغة `SH-%08d`، حفظ الرأس والعناصر مع snapshots وسجل الحالة الأول، ثم 201.

### تدفق تغيير الحالة

`SELECT … FOR UPDATE` على الطلب ← مقارنة `expected_version` (409 عند الاختلاف) ← التحقق من مصفوفة الانتقالات (409) ← سبب إلزامي للإلغاء (422) ← تحديث الحالة و `version + 1` وإضافة صف في `request_status_history`. لا تتغير أرصدة المخزون (FR-R16).

## التطبيق (`mobile/lib`)

| المسار | المسؤولية |
|---|---|
| `core/config.dart` | `API_BASE_URL` من `--dart-define`؛ release يرفض `http`. |
| `core/api_client.dart` | dio بمهل 10s اتصال و30s قراءة، تحويل غلاف الأخطاء، لا إعادة تلقائية لطلبات الكتابة، لا تسجيل للرمز. |
| `core/token_store.dart` | `flutter_secure_storage` للرمز فقط؛ لا تخزين لكلمات المرور. |
| `state/session.dart` | استعادة الجلسة، الدخول والخروج، انتهاء الجلسة عند 401، فرض تغيير كلمة المرور المؤقتة. |
| `state/cart.dart` | السلة (رف واحد، +/−، حد 100 بند)، والاحتفاظ بنفس Idempotency-Key عند إعادة المحاولة بعد timeout. |
| `state/paged.dart` | تحميل الصفحات من الخادم والتحديث اليدوي. |
| `ui/screens/*` | شاشات الدخول، العامل، المدير، تفاصيل الطلب. كل النصوص في `ui/strings.dart`. |

الدور يحدد شجرة الشاشات بعد الدخول، والخادم يرفض أي عملية خارج الدور (لا ثقة بالعميل).

## قرارات تصميم مهمة

- **لا Refresh Token** في v1؛ الرمز 60 دقيقة ثم إعادة دخول (FR-A04).
- **الإبطال**: `jti` في `revoked_tokens` حتى انتهاء الرمز، و`token_version` لإبطال كل رموز الحساب عند تغيير أو إعادة ضبط كلمة المرور أو التعطيل.
- **عدم قابلية التعديل**: triggers في قاعدة البيانات تمنع UPDATE/DELETE على `request_items` و `request_status_history`، وتمنع تعديل حقائق الطلب الثابتة، حتى لو أخطأ الكود.
- **النقص المعروض** في شاشة الربط = `low_threshold − current_quantity` عندما يكون موجباً (تفسير موثق لأن المواصفة لا تحدد صيغة).
