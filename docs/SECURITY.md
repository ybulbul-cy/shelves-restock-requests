# الأمان (SECURITY)

## نموذج التهديد المختصر

| الأصل | التهديد | الضابط |
|---|---|---|
| حسابات العمال والمدير | تخمين كلمات المرور، أسماء مستخدمين متوقعة | bcrypt ≥ 12، حد محاولات دائم، لا حسابات أو كلمات افتراضية، أسماء يختارها المدير |
| الرمز (JWT) | سرقة أو تزوير أو إعادة استخدام بعد الخروج | HS256 بمفتاح ≥ 256 bit، allowlist للخوارزمية، `iss`/`aud`/`exp`/`nbf`، إبطال `jti`، `token_version` |
| بيانات الطلبات | عامل يرى أو يغير طلبات غيره، تلاعب بالسجل | object-level authorization، 404 لطلبات الآخرين، triggers تمنع التعديل |
| قاعدة البيانات | كشفها للشبكة، صلاحيات زائدة، SQL injection | شبكة داخلية، runtime دون DDL، ORM وparameters فقط |
| الأسرار | تسريبها في git أو logs أو الردود | env فقط، `.gitignore`، حجب في logs، فحص detect-secrets |
| النسخ الاحتياطية | سرقة ملف النسخة | تشفير age بمفتاح عام، الخاص خارج الخادم، صلاحيات 0600 |

## المصادقة وكلمات المرور (FR-A01..A08, NFR-02, NFR-03)

- طول كلمة المرور 12–64 حرفاً و ≤ 72 بايت (حد bcrypt)، دون NUL. لا اقتطاع صامت.
- bcrypt بتكلفة `BCRYPT_ROUNDS` (≥ 12 في production و development؛ 4 مسموحة فقط مع `APP_ENV=test`).
  القياس على بيئة البناء: cost 12 ≈ 308 ms، cost 13 ≈ 617 ms لكل تحقق؛ 12 هو الاختيار.
- الدخول الفاشل لمستخدم مجهول يجري تحقق bcrypt وهمياً حتى لا يكشف التوقيت وجود الحساب، والرسالة واحدة لكل الحالات.
- claims الرمز: `sub, role, iat, nbf, exp, jti, iss, aud, tv`. في كل طلب يُقرأ المستخدم من DB: نشط، الدور نفسه، `tv == token_version`.
- تغيير كلمة المرور أو إعادة ضبطها أو تعطيل الحساب يزيد `token_version` فتبطل كل الرموز السابقة.
- الخروج يضيف `jti` إلى `revoked_tokens` حتى `exp`.
- أول Manager يُنشأ بـ `python -m app.cli.create_manager` مع إدخال كلمة المرور دون عرضها (أو `--password-stdin`)؛ لا يوجد أي حساب في الترحيل.

## حد المحاولات (NFR-06)

- 5 محاولات فاشلة لكل (username + IP) و 30 لكل IP خلال 15 دقيقة، ثم 429 مع `Retry-After` حتى نهاية النافذة.
- العداد في PostgreSQL بتحديث ذري (`INSERT … ON CONFLICT … UPDATE`)، فيعمل مع عدة workers وبعد إعادة التشغيل.
- المفتاح HMAC-SHA256 بـ `RATE_LIMIT_HMAC_KEY`، فلا يظهر اسم المستخدم أو IP في الجدول.
- عنوان العميل من `X-Forwarded-For` يُعتمد فقط إذا كان الاتصال من `TRUSTED_PROXY_IPS`، ويؤخذ أقرب عنوان غير موثوق من اليمين.
- مثال nginx (`deploy/nginx/shelves.conf`) يضيف `limit_req` عاماً وحداً أشد على مسار الدخول.

## التفويض (NFR-04)

- RBAC على مستوى كل مسار عبر dependencies، والدور من DB لا من الرمز وحده.
- العامل يرى طلباته فقط (القائمة مقيدة، والتفاصيل 404 لطلب غيره) ولا يرى المؤرشف أو الروابط المعطلة.
- الحقول غير المعروفة ترفض (422) فلا يمكن تمرير `role` أو `worker_id` أو `status` في الإنشاء.

## المدخلات والحدود (NFR-07, NFR-10)

- ORM و bound parameters فقط؛ البحث يهرب `%` و `_`. اختبار `test_tc38_injection_strings_are_data`.
- حد الجسم 64 KiB يطبق أثناء القراءة (حتى مع chunked)، صفحات ≤ 100، بحث ≤ 120، كمية ≤ 9999، 100 بند كحد أقصى.
- `statement_timeout` لقاعدة البيانات، ومهل dio في التطبيق 10s اتصال و 30s قراءة؛ لا إعادة تلقائية للكتابة إلا الإعادة الصريحة بنفس Idempotency-Key.

## الأسرار والإعداد (NFR-08, NFR-15)

- كل الإعدادات من متغيرات البيئة؛ `env_file=None` فلا يُقرأ ملف ضمنياً.
- يفشل البدء إذا: غاب إعداد أساسي، المفتاح أقصر من 32 بايت أو يبدو placeholder، `JWT_SECRET == RATE_LIMIT_HMAC_KEY`،
  bcrypt < 12 خارج test، أو `ENABLE_API_DOCS` في production، أو `TRUSTED_PROXY_IPS` غير صالحة.
- `.env.example` بلا قيم. `scripts/devstack.py` يولد أسماء أدوار وقواعد ومنفذ وكلمات مرور عشوائية للتطوير.

## السجلات (NFR-09)

JSON منظم لكل طلب: `request_id, method, path, status, duration_ms, actor_id`، وأحداث auth/admin/status.
لا كلمات مرور ولا رموز ولا ترويسة Authorization ولا أجسام الطلبات؛ مفاتيح حساسة تحجب (`test_redact_hides_secrets`, `test_tc39_logs_and_responses_hold_no_secrets`).

## التطبيق (NFR-01, NFR-05)

- `API_BASE_URL` يجب أن يكون `https` في release (`AppConfig` يرفض غير ذلك)، و `usesCleartextTraffic=false` مع
  `network_security_config` يمنع cleartext؛ HTTP مسموح فقط في debug عبر manifest الخاص بـ debug.
- الرمز وحده في `flutter_secure_storage` (Android Keystore)؛ كلمات المرور لا تحفظ.
- `allowBackup=false` و `dataExtractionRules` تمنع نسخ بيانات التطبيق احتياطياً.
- interceptor الشبكة لا يسجل الترويسات أو الأجسام.
- التوقيع: `android/key.properties` و keystore خارج git.

## الإبلاغ عن ثغرة

راسل مالك المستودع مباشرة دون فتح issue عام، مع خطوات إعادة الإنتاج. لا تضع بيانات اعتماد حقيقية في البلاغ.
