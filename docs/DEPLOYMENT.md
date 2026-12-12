# النشر (DEPLOYMENT)

> لم يُنفذ نشر إنتاجي حقيقي ضمن هذا الإصدار. ما يلي هو الإجراء الموصى به، وما تحقق منه فعلياً مذكور في كل قسم.

## 1) الخادم: Docker Compose

المتطلبات: Linux مع Docker Engine و Compose v2، ونطاق بشهادة TLS.

```bash
sudo mkdir -p /opt/shelves && cd /opt/shelves      # انسخ المصدر هنا (من source.zip أو git)
cp .env.example .env && chmod 600 .env
# املأ كل قيمة. كل سر يولد منفصلاً:
python3 -c 'import secrets; print(secrets.token_urlsafe(48))'
# أسماء الأدوار وقاعدة البيانات: اخترها غير متوقعة (لا postgres ولا admin ولا shelves ولا app)
docker compose config --quiet          # يفشل إن نقص متغير (كل المتغيرات إلزامية بـ :?)
docker compose up -d --build           # db ← migrate (alembic upgrade head) ← api
curl -fsS http://127.0.0.1:${API_PORT:-8000}/api/v1/health/ready
```

ما يضمنه `compose.yaml`:

- صورة PostgreSQL 16.16 مثبتة بـ digest، و `scram-sha-256`، دون منفذ منشور، على شبكة `internal: true`.
- `deploy/db-init/10-roles.sh` ينشئ دوري migrator و runtime (غير superuser) عند أول تهيئة فقط.
- الـ API: مستخدم غير root (uid 10917)، `read_only`، `cap_drop: ALL`، `no-new-privileges`، ويستمع على `127.0.0.1` فقط.
- `migrate` يعمل قبل الـ API، والـ API لا يبدأ إن فشل الترحيل.

تحقق فعلي: `docker compose config` نجح؛ لم يُشغّل `up` لأن بيئة البناء بلا Docker daemon. الصورة نفسها (نفس الكود و lock) اختُبرت دون Docker.

## 2) أول Manager

```bash
docker compose exec api python -m app.cli.create_manager --username <اسم-غير-متوقع> --display-name "<الاسم>"
# يطلب كلمة المرور مرتين دون عرضها (12–64 حرفاً). لا يوجد أي حساب افتراضي.
```

## 3) TLS و reverse proxy

مثال nginx في [`deploy/nginx/shelves.conf`](../deploy/nginx/shelves.conf) مع `shelves_proxy_params`: TLS 1.2/1.3، HSTS، إعادة توجيه HTTP،
`client_max_body_size 64k`، `limit_req` عام وأشد على الدخول، إغلاق `/api/v1/docs`، و health من loopback فقط.
بعده ضع في `.env`: `TRUSTED_PROXY_IPS=127.0.0.1/32` (أو عنوان الـ proxy الفعلي) ثم `docker compose up -d`.
تحقق فعلي: لم يُختبر (nginx غير مثبت في بيئة البناء).

## 4) تطبيق Android

```bash
cd mobile
# مفتاح التوقيع (مرة واحدة، يحفظ خارج git مع نسخة احتياطية آمنة):
keytool -genkeypair -v -keystore ~/keys/shelves-upload.jks -keyalg RSA -keysize 4096 -validity 9125 -alias <alias-غير-متوقع>
cat > android/key.properties <<EOF     # gitignored
storeFile=/home/<you>/keys/shelves-upload.jks
storePassword=<…>
keyAlias=<alias>
keyPassword=<…>
EOF
chmod 600 android/key.properties

flutter build apk --release --dart-define=API_BASE_URL=https://<api-domain>/api/v1
# أو: flutter build appbundle --release --dart-define=API_BASE_URL=…
```

- release يرفض أي `API_BASE_URL` ليس `https`، ويمنع cleartext.
- دون `key.properties` يوقع Gradle بمفتاح debug ويطبع تحذيراً: لا توزع ذلك الملف.
- الحد الأدنى Android 7.0 (API 24) لأن `flutter_secure_storage` 11 و Flutter 3.50 يتطلبانه.
- اختبار التثبيت: `adb install -r build/app/outputs/flutter-apk/app-release.apk` ثم الرحلة في TC-45.

تحقق فعلي: لم يُبنَ APK (لا Android SDK في بيئة البناء). منطق التطبيق كله مختبر بـ `flutter test` ومقابل API حقيقي.

## 5) النسخ الاحتياطي والتنظيف

```bash
sudo useradd --system --no-create-home shelves-backup
sudo install -d -m 0700 -o shelves-backup /var/backups/shelves
sudo install -m 0600 -o shelves-backup /dev/null /etc/shelves/backup.env   # PGHOST, PGPORT, PGDATABASE, PGUSER, PGPASSFILE,
                                                                            # BACKUP_DIR, AGE_RECIPIENTS_FILE, RETENTION_DAYS=14
sudo cp deploy/backup/shelves-backup.{service,timer} deploy/cleanup/shelves-cleanup.{service,timer} /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now shelves-backup.timer shelves-cleanup.timer
```

- النسخ يومياً 02:30 مشفرة بـ age بالمفتاح العام؛ المفتاح الخاص يبقى خارج الخادم.
- التنظيف كل ساعة يحذف الرموز المبطلة المنتهية وعدادات الدخول المنتهية فقط.
- الاستعادة: `deploy/backup/restore.sh` (يرفض قاعدة غير فارغة). التفاصيل في [RESTORE_REPORT.md](RESTORE_REPORT.md).

## 6) تحديث الإصدار

```bash
cd /opt/shelves
sudo systemctl start shelves-backup.service           # نسخة قبل الترحيل
git fetch --tags && git checkout v<الجديد>             # أو فك source.zip الجديد بعد التحقق من SHA256SUMS
docker compose up -d --build                          # migrate يعمل أولاً
curl -fsS http://127.0.0.1:${API_PORT:-8000}/api/v1/health/ready
```

ثم ارفع `version` في `mobile/pubspec.yaml` (`x.y.z+N`، N يزيد دائماً) وابنِ APK جديداً.

## 7) التراجع (rollback)

1. `git checkout v<السابق>` ثم `docker compose up -d --build` إذا لم يتغير المخطط.
2. إذا تغير المخطط: أوقف الـ API، واستعد آخر نسخة قبل الترحيل في قاعدة جديدة بـ `restore.sh`، ووجّه `POSTGRES_DB` إليها، ثم شغل الإصدار السابق.
   لا تستخدم `alembic downgrade` على بيانات إنتاج لأنه يحذف الجداول.
3. تأكد من `health/ready` ومن دخول Manager.

## 8) فحص ما بعد النشر

- `GET /api/v1/docs` يعيد 404 من الخارج.
- `nmap` أو `ss -tlnp`: لا منفذ 5432 مفتوح للخارج، والـ API على loopback.
- محاولات دخول خاطئة متكررة تعيد 429.
- `docker compose logs api` لا يحتوي `Authorization` أو كلمات مرور.
