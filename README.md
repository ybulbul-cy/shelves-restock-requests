# SHELVES — نظام طلبات تعبئة الرفوف

الإصدار: **v1.0.0** · المواصفة: [`docs/SRS.md`](docs/SRS.md) (SHELVES SRS v1.0.0)

نظام لطلبات إعادة تعبئة الرفوف داخل المتجر:

- **Worker** يختار رفاً، يحدد الأصناف والكميات بأزرار +/−، يراجع ويرسل الطلب، ثم يتابع حالته.
- **Manager** يدير الأصناف والرفوف والروابط بينها والعمال، ويعالج الطلبات (PENDING → PROCESSING → COMPLETED أو CANCELLED).

| الجزء | التقنية | المسار |
|---|---|---|
| Backend API | Python 3.12, FastAPI, SQLAlchemy 2, Alembic, PostgreSQL 16 | [`backend/`](backend) |
| تطبيق Android | Flutter 3.50 (Dart 3.14)، واجهة عربية RTL | [`mobile/`](mobile) |
| النشر | Docker Compose، مثال nginx TLS، نسخ احتياطي مشفر بـ age | [`compose.yaml`](compose.yaml), [`deploy/`](deploy) |
| أدوات | بيئة PostgreSQL محلية، اختبار حمل، تجربة استعادة، smoke e2e | [`scripts/`](scripts) |

## البدء السريع (تطوير محلي دون Docker)

```bash
# 1) PostgreSQL محلي بأسماء وكلمات مرور عشوائية (تكتب في var/، وهو gitignored)
sudo python3 scripts/devstack.py up

# 2) بيئة Python من ملفات lock مع hashes
python3.12 -m venv .venv && . .venv/bin/activate
pip install --require-hashes -r backend/requirements.lock -r backend/requirements-dev.lock

# 3) الترحيل والاختبارات
cd backend
set -a; . ../var/.env; set +a
alembic upgrade head
pytest -q --cov=app --cov-fail-under=80

# 4) إنشاء أول Manager (يطلب كلمة المرور دون عرضها)
python -m app.cli.create_manager --username <اسم-غير-متوقع> --display-name "<الاسم>"

# 5) تشغيل الـ API
uvicorn app.main:app --host 127.0.0.1 --port 8000
```

التطبيق:

```bash
cd mobile
flutter pub get --enforce-lockfile
flutter test
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1   # debug فقط
```

## التوثيق

| الملف | المحتوى |
|---|---|
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | البنية، الوحدات، تدفق الطلب |
| [DATABASE.md](docs/DATABASE.md) | الجداول والقيود والـ triggers والأدوار |
| [API.md](docs/API.md) | العقد، الأخطاء، الأمثلة؛ [openapi.json](docs/openapi.json) |
| [SECURITY.md](docs/SECURITY.md) | الضوابط الأمنية ونموذج التهديد |
| [TESTING.md](docs/TESTING.md) | كيفية تشغيل كل أنواع الاختبارات |
| [DEPLOYMENT.md](docs/DEPLOYMENT.md) | النشر، التوقيع، النسخ الاحتياطي، التحديث والتراجع |
| [USER_GUIDE_AR.md](docs/USER_GUIDE_AR.md) | دليل المستخدم للعامل والمدير |
| [ACCEPTANCE_MATRIX.md](docs/ACCEPTANCE_MATRIX.md) | كل متطلب ← التنفيذ ← الاختبار ← النتيجة |
| [TEST_REPORT.md](docs/TEST_REPORT.md) | نتائج التشغيل الفعلية |
| [SECURITY_REPORT.md](docs/SECURITY_REPORT.md) | فحص التبعيات والأسرار و bandit |
| [PERFORMANCE_REPORT.md](docs/PERFORMANCE_REPORT.md) | اختبار الحمل NFR-13 |
| [RESTORE_REPORT.md](docs/RESTORE_REPORT.md) | تجربة النسخ والاستعادة NFR-14 |
| [RELEASE_NOTES.md](RELEASE_NOTES.md) | ملاحظات الإصدار والحدود المعروفة |

## حالة القبول باختصار

58 من 62 متطلباً (93.5%) **PASS** بأدلة تشغيل فعلية، منها CI على GitHub Actions مع gitleaks و OSV.
الأربعة الباقية مفصلة في [ACCEPTANCE_MATRIX.md](docs/ACCEPTANCE_MATRIX.md): تثبيت الـ APK واختبار التخزين الآمن
على جهاز Android، نشر TLS حقيقي، وجدولة النسخ الاحتياطي اليومية في إنتاج فعلي.
لا يدعي هذا الإصدار قبولاً بنسبة 100%.

## قواعد لا تتغير

- لا كلمات مرور أو مفاتيح افتراضية في أي مكان؛ الخادم يرفض البدء عند غياب إعداد أساسي.
- لا تُرفع ملفات `.env` أو `var/` أو `key.properties` أو `*.jks` إلى git.
- الأسماء (أدوار قاعدة البيانات، المستخدمون، قواعد البيانات) تختار عشوائياً أو يحددها المشغل، لا قيم معروفة.
