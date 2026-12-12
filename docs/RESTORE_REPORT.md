# تقرير النسخ الاحتياطي والاستعادة (NFR-14 / TC-44)

**التاريخ:** 2026-12-12 · **النتيجة:** تجربة الاستعادة PASS؛ الجدولة اليومية في بيئة إنتاج حقيقية NOT EXECUTED
**البيانات الخام:** [`reports/restore-result.json`](reports/restore-result.json) · **الأداة:** `scripts/restore_drill.py`

## ما جُرّب

1. مفتاح age جديد (`age-keygen`) في مجلد بصلاحية 0700؛ المفتاح العام فقط يستخدمه `backup.sh`.
2. `deploy/backup/backup.sh` على قاعدة القياس (10,000 صنف، 50,000 ربط، 14,687 طلباً، 143,740 عنصراً):
   `pg_dump -Fc` ← `age --encrypt` ← ملف مؤقت ثم `mv`، ومعه `.sha256`.
3. قاعدة جديدة فارغة باسم عشوائي، ثم `deploy/backup/restore.sh`: تحقق sha256 ← `age --decrypt` ← `pg_restore --single-transaction --exit-on-error` ← منح صلاحيات runtime ← `ANALYZE`.
4. مقارنة المصدر بالمستعادة: عدد صفوف كل جدول، و md5 لكل الصفوف مرتبة، والمفاتيح الأجنبية اليتيمة، والـ triggers، وقيمة التسلسل.

## النتائج

| الفحص | النتيجة |
|---|---|
| زمن النسخ | 1.77 s، الحجم 15.79 MB |
| التشفير | ترويسة `age-encryption.org/v1`، ولا يظهر توقيع `PGDMP` في الملف |
| زمن الاستعادة والتحقق (RTO المقاس) | **3.6 s** |
| تطابق البيانات | `identical = true`، `mismatches = []` في كل الجداول |
| المفاتيح الأجنبية اليتيمة | 0 |
| الـ triggers بعد الاستعادة | الثلاثة موجودة، ومحاولة تعديل السجل بعد الاستعادة رُفضت |
| استعادة فوق قاعدة غير فارغة | رُفضت (`restore.sh` يخرج بالرمز 3) |
| الاحتفاظ 14 يوماً | نسخة عمرها 20 يوماً وملف `.sha256` الخاص بها حُذفا؛ نسخة عمرها 3 أيام وملفات أخرى بقيت؛ الملفات الجديدة 0600 والمجلد 0700 |

## ما لم يُنفذ

- تشغيل `shelves-backup.timer` يومياً على خادم إنتاج فعلي، وبالتالي RPO ≤ 24h و RTO ≤ 4h في الإنتاج غير مثبتين؛
  الملفات جاهزة (`deploy/backup/shelves-backup.service` و `.timer`، فحص `systemd-analyze verify` لم يشتكِ إلا من غياب المسار على هذا المضيف).
- لا ادعاء SLA.

## التشغيل في الإنتاج

```bash
# مرة واحدة، على جهاز آمن غير الخادم:
age-keygen -o shelves-backup-identity.txt          # يبقى خارج الخادم
age-keygen -y shelves-backup-identity.txt > recipients.txt   # يُنسخ إلى الخادم

# على الخادم: /etc/shelves/backup.env (0600) يحدد PGHOST/PGPORT/PGDATABASE/PGUSER و PGPASSFILE
# و BACKUP_DIR و AGE_RECIPIENTS_FILE و RETENTION_DAYS=14
sudo systemctl enable --now shelves-backup.timer
```

قبل كل ترحيل مهم: `sudo systemctl start shelves-backup.service` ثم التأكد من وجود الملف الجديد.
تجربة استعادة على قاعدة منفصلة مرة كل ربع سنة على الأقل بـ `scripts/restore_drill.py` أو بالخطوات أعلاه.
