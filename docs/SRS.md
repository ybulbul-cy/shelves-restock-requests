# SHELVES — Software Requirements Specification (SRS)
## وثيقة مواصفات متطلبات البرمجيات وخطة التنفيذ والقبول

| البند | القيمة |
|---|---|
| اسم المنتج | SHELVES — Retail Shelf Replenishment Requests |
| إصدار الوثيقة والمنتج المستهدف | 1.0.0 |
| تاريخ الوثيقة | 2026-12-09 |
| مالك المشروع | Yahia Ahmed Awne Bulbul |
| الحالة | Baseline تنفيذية مقترحة لإعادة البناء، وليست شهادة اكتمال |
| العميل | تطبيق Flutter لأجهزة Android أولاً |
| الخادم | FastAPI / Python، REST JSON، Modular Monolith |
| قاعدة البيانات | PostgreSQL / SQLAlchemy / Alembic |
| اللغة | العربية RTL، المصطلحات التقنية بالإنجليزية |

> هذه الوثيقة هي المرجع التنفيذي للمشروع. تحفظ ما أمكن استرجاعه من مواصفات SHELVES السابقة: Worker/Manager، الطلب المجمع، Flutter/FastAPI/PostgreSQL/JWT، دورة الطلب المحددة، واستبعاد الإشعارات والباركود والعمل دون اتصال والتحليلات وMicroservices. لم تتوفر نسخة الشيفرة الأصلية أو نتائج تشغيلها. التفاصيل غير المثبتة سابقاً (سياسة الحسابات، حدود القيم، الأرشفة، سجل الحالة، منع التكرار، عقود REST، التشغيل، الاختبارات) قرارات هندسية مقترحة في هذه النسخة لضمان قابلية التنفيذ. لا تمثل ميزات ثبت تنفيذها سابقاً. أي تغيير في النطاق يتطلب تعديل الوثيقة ومعايير القبول.

# 1. المقدمة

## 1.1 المشكلة
تعتمد عمليات إعادة تزويد الرفوف في المتاجر أحياناً على التواصل الشفهي أو الورقي؛ مما قد يؤدي إلى نسيان طلبات، تكرارها، عدم معرفة المسؤول عنها، أو عدم القدرة على تحديد الكميات المطلوبة ومتابعة المعالجة.

## 1.2 الحل
تطبيق محمول داخلي لموظفي المتجر ومديريه. يختار الموظف رفاً، يحدد كميات الأصناف المطلوبة، يراجع الطلب ويرسله. يراجع المدير الطلبات ويغير حالاتها وفق دورة عمل مضبوطة. تحفظ البيانات في خادم مركزي مع التحقق من الهوية والصلاحيات وتاريخ الحالات.

## 1.3 الأهداف
- تقليل أخطاء تسجيل طلبات تزويد الرفوف وتكرارها.
- توحيد الطلبات في واجهة واحدة وإظهار حالة كل طلب.
- توفير مرجع إداري للأصناف والرفوف والعلاقات بينها.
- فصل الصلاحيات، ومنع تعديل الطلبات بعد إرسالها، وضمان سلامة البيانات.
- بناء منتج يمكن تشغيله محلياً ونشره داخلياً، مع اختبارات قابلة للتكرار.

## 1.4 الجهات المستفيدة
- موظف الرفوف (Worker): يسجل احتياجات الرف ويراقب طلباته.
- المدير (Manager): يدير البيانات المرجعية والحسابات والطلبات.
- مسؤول التشغيل التقني: يهيئ الخادم، ينشئ أول مدير، يدير النسخ الاحتياطية والأسرار. ليس دوراً ثالثاً داخل التطبيق.

## 1.5 النطاق والافتراضات
داخل النطاق: متجر واحد، مؤسسة واحدة، وحدة تشغيل واحدة، واجهة عربية، تسجيل دخول بحسابات داخلية، إدارة المنتجات والرفوف، الطلبات المجمعة، المتابعة، سجل حالات الطلب، واجهة المدير، التشغيل والتوثيق والأمان والاختبار.

خارج النطاق: Notifications/Push/SMS، Barcode/QR scanning، Offline mode أو مزامنة دون اتصال، Analytics/BI، Microservices، تطبيق العملاء، الدفع، المحاسبة والفواتير، إدارة المخازن المتكاملة، تعدد الفروع، تكامل POS، الشراء من الموردين، التوصيل. لا يُنفذ أي منها ولو كتجربة في الإصدار الأول.

الافتراضات التنفيذية: شبكة متاحة عند استخدام API؛ كميات صحيحة بوحدة أساسية واحدة لكل صنف؛ كل طلب مرتبط برف واحد؛ رصيد الرف المسجل اختياري الوصف من حيث دقته التشغيلية لكنه مطلوب كرقم في سجل الربط، ويديره المدير يدوياً. الطلب هو طلب تزويد وليس حركة مخزون محاسبية، ولا يغير الرصيد تلقائياً. كل حساب له دور واحد. لا يشترط أن تكون هواتف المستخدمين على شبكة عامة؛ يحدد عنوان الخادم أثناء إعداد التطبيق.

# 2. الأدوار والصلاحيات

| العملية | Worker | Manager |
|---|---|---|
| تسجيل الدخول، قراءة الحساب، تغيير كلمة المرور، الخروج | نعم | نعم |
| استعراض الرفوف النشطة والأصناف المرتبطة النشطة | نعم | نعم |
| إدارة الأصناف والرفوف والربط والكميات المرجعية | لا | نعم |
| إنشاء طلب تزويد | نعم | لا |
| قراءة الطلبات | طلباته فقط | جميع الطلبات |
| قراءة سجل حالة الطلب | طلباته فقط | الجميع |
| تغيير حالة الطلب | لا | نعم |
| تعديل عناصر طلب مرسل أو حذفه | لا | لا |
| إدارة حسابات العمال | لا | نعم |
| إنشاء مدير آخر أو تغيير الدور من الواجهة | لا | لا |

إنشاء أول Manager وأي مدير إضافي يتم بإجراء CLI موثق ومصرح به على الخادم؛ لا تسجيل ذاتي، ولا ترقية دور من خلال API العام. المدير لا يستطيع تعطيل أو حذف المديرين عبر التطبيق. تعيين الصلاحيات على الخادم وليس في الواجهة فقط.

# 3. سيناريوهات الاستخدام

## UC-01: تسجيل الدخول
1. المستخدم يفتح التطبيق ويكتب اسم المستخدم وكلمة المرور.
2. الخادم يتحقق من الحساب النشط، كلمة المرور، وحدود المحاولات.
3. يعيد JWT وبيانات الحساب؛ العميل يحفظ الرمز في تخزين آمن.
4. يوجه التطبيق المستخدم إلى Home حسب الدور.
5. عند بيانات غير صحيحة أو حساب معطل يظهر خطأ عام؛ عند عدم الاتصال يظهر خيار إعادة المحاولة.

## UC-02: إنشاء طلب تزويد
1. الموظف يفتح قائمة الرفوف النشطة ويختار رفاً.
2. تظهر المنتجات النشطة المرتبطة به والحالة المرجعية لكل منتج.
3. يحدد الكمية المطلوبة لكل منتج بواسطة + و− أو إدخال عدد صحيح.
4. الكمية الافتراضية صفر؛ لا ينشأ عنصر طلب بكمية صفر.
5. تظهر شاشة مراجعة بالأصناف والكميات والإجمالي العددي والملاحظات الاختيارية.
6. يضغط إرسال، فيولد التطبيق مفتاح Idempotency للطلب ويمنع تكرار الضغط أثناء الانتظار.
7. يتحقق الخادم من الدور والرف والعلاقات والكميات، ويحفظ الرأس والعناصر وسجل الحالة الابتدائي ضمن معاملة واحدة.
8. يظهر رقم الطلب وحالته PENDING. تمسح السلة فقط بعد استلام تأكيد صحيح من الخادم.
9. إذا فقد الاتصال أثناء الإرسال يحتفظ التطبيق بالسلة في الذاكرة وبمفتاح المحاولة؛ يعيد إرسال نفس المحتوى والمفتاح عند إعادة المحاولة. لا يدعي نجاح طلب لم يؤكده الخادم.

## UC-03: متابعة طلب
يفتح الموظف My Requests، يرشح حسب الحالة ويعرض تفاصيل طلبه وتاريخ إنشائه وتحديثاته. لا يقرأ طلبات أي موظف آخر حتى لو عرف UUID الخاص بها.

## UC-04: معالجة طلب المدير
1. يعرض المدير قائمة الطلبات مع التصفية والبحث بالرقم والترتيب.
2. يفتح طلباً ويقرأ بيانات الموظف والرف والعناصر والملاحظات.
3. ينتقل PENDING إلى PROCESSING عند بدء المعالجة.
4. ينتقل PROCESSING إلى COMPLETED عند إتمام التزويد، أو إلى CANCELLED مع سبب الإلغاء. يجوز إلغاء PENDING كذلك مع سبب.
5. يحفظ الخادم الحالة والسجل ووقت التغيير والفاعل في معاملة واحدة.
6. إذا تغير الطلب في الوقت نفسه يعاد خطأ 409، وتطلب الواجهة تحديث البيانات قبل أي إجراء جديد.

## UC-05: إدارة البيانات المرجعية
المدير ينشئ ويعدل ويؤرشف المنتجات والرفوف، ويربط المنتجات بالرفوف ويضبط كميات الرصيد المرجعية وحدود المخزون. لا تحذف السجلات المستخدمة تاريخياً؛ الطلب القديم يحتفظ بأسماء الأصناف والرف ورموزها وقت إنشائه.

## UC-06: إدارة حسابات العمال
المدير ينشئ حساب Worker باسم مستخدم فريد وكلمة مرور مؤقتة، يفعل الحساب أو يعطله، ويعيد تعيين كلمة مروره عند الحاجة. يجب تغيير كلمة المرور المؤقتة عند الدخول قبل الوصول لعمليات العمل. لا تعرض كلمة المرور أو hash بعد الإنشاء، ولا ترسل عبر الإشعارات. تسليمها للموظف يتم خارج التطبيق بطريقة آمنة.

# 4. المتطلبات الوظيفية (Functional Requirements)

جميع المتطلبات التالية إلزامية للإصدار، ما لم يذكر صراحة أنها خارج النطاق. المعرفات تستخدم في الاختبارات.

| ID | المتطلب ومعيار السلوك |
|---|---|
| FR-A01 | تسجيل الدخول باسم مستخدم وكلمة مرور وإرجاع Access JWT وبيانات المستخدم عند نجاح المصادقة. |
| FR-A02 | رفض الحساب المعطل وكلمة المرور غير الصحيحة برسالة عامة و401، مع منع تعداد المستخدمين. |
| FR-A03 | توفير /me وإظهار الحساب والدور وحالة وجوب تغيير كلمة المرور. |
| FR-A04 | انتهاء JWT بعد 60 دقيقة كافتراض الإصدار؛ لا Refresh Token في v1. إعادة الدخول عند انتهاء الصلاحية. |
| FR-A05 | تغيير كلمة المرور بعد التحقق من القديمة، وإبطال جميع رموز الحساب السابقة بواسطة token_version. |
| FR-A06 | الخروج من الجلسة الحالية بإبطال jti في سجل الخادم حتى انتهاء الرمز، ومسحه محلياً؛ إذا فشل الاتصال يمسح الرمز محلياً ويبين أن الإبطال الخادمي لم يتأكد. |
| FR-A07 | توفير CLI لإنشاء المدير الأول وحسابات Manager الإضافية بإدخال آمن لكلمة المرور، دون بيانات دخول افتراضية. |
| FR-A08 | توجيه صاحب كلمة المرور المؤقتة إلى شاشة تغييرها، والسماح له فقط بـ me/change-password/logout حتى التغيير. |
| FR-U01 | المدير يستطيع إنشاء Worker باسم مستخدم فريد واسم عرض وكلمة مرور مؤقتة. |
| FR-U02 | المدير يستعرض العمال ويبحث عنهم ويعدل اسم العرض ويفعل أو يعطل الحساب. |
| FR-U03 | إعادة تعيين كلمة مرور العامل تبطل رموزه الحالية وتفرض تغييرها عند الدخول. التعطيل يمنع كل رمز قائم. |
| FR-P01 | إنشاء Product بخصائص SKU فريد، اسم، وحدة، حالة نشاط. |
| FR-P02 | تحديث اسم الصنف وSKU والوحدة، وأرشفة أو إعادة تفعيل الصنف دون حذف فعلي. |
| FR-P03 | البحث عن الأصناف بالاسم أو SKU وتصفية النشط/المؤرشف مع Pagination. |
| FR-S01 | إنشاء Shelf برمز فريد واسم وموقع وصفي اختياري. |
| FR-S02 | تعديل وأرشفة وإعادة تفعيل الرف دون حذف تاريخه. |
| FR-S03 | عرض رفوف نشطة للموظف، وإتاحة عرض المؤرشفة للمدير. |
| FR-L01 | ربط Product واحد بـ Shelf واحد دون تكرار الزوج. يمكن أن يوجد الصنف في عدة رفوف. |
| FR-L02 | حفظ current_quantity وcritical_threshold وlow_threshold لكل ربط؛ 0 <= critical < low <= 999999. |
| FR-L03 | اشتقاق الحالة: CRITICAL إذا q <= critical، LOW إذا critical < q <= low، AVAILABLE إذا q > low. لا تخزن الحالة كقيمة يرسلها العميل. |
| FR-L04 | تعديل الرصيد المرجعي والحدود وتفعيل أو تعطيل الربط بواسطة Manager فقط. |
| FR-L05 | لا تعرض للعامل روابط معطلة أو أصنافاً/رفوفاً مؤرشفة؛ لا يقبل إرسال طلب عليها حتى لو ظهرت في سلة قديمة. |
| FR-R01 | إنشاء طلب يحتوي رفاً واحداً و1 إلى 100 عنصر فريد؛ الكمية الصحيحة لكل عنصر 1 إلى 9999. |
| FR-R02 | الموظف يختار الأصناف بالزيادة والنقصان، بدءاً من صفر، مع عدم السماح بقيم سالبة أو كسرية. |
| FR-R03 | السماح بالتراجع وتعديل السلة قبل الإرسال، وحذف العنصر إذا أصبح صفر. تغيير الرف مع سلة غير فارغة يتطلب تأكيد إفراغها. |
| FR-R04 | عرض شاشة مراجعة بالأصناف والكميات وعدد البنود والملاحظات الاختيارية قبل التأكيد. |
| FR-R05 | إنشاء الطلب بحالة PENDING؛ توليد رقم مرجعي فريد غير قابل للتغيير. العامل ووقت الإنشاء من الخادم. |
| FR-R06 | حفظ عناصر الطلب ولقطات اسم/رمز الرف والصنف والوحدة وتاريخ الحالة الابتدائي بشكل ذري. |
| FR-R07 | منع تكرار الطلب نفسه عند إعادة الإرسال بواسطة Idempotency-Key؛ المفتاح نفسه والمحتوى نفسه يعيدان نتيجة الطلب الأصلي؛ محتوى مختلف بالمفتاح نفسه ينتج 409. |
| FR-R08 | رفض كامل الطلب عند أي عنصر غير صالح أو غير مرتبط أو غير نشط، دون رأس أو عناصر جزئية. |
| FR-R09 | لا تعديل ولا حذف للطلب أو عناصره بعد إنشائه؛ يمكن تغيير الحالة فقط بواسطة Manager. |
| FR-R10 | العامل يرى طلباته فقط؛ قائمة مرتبة بالأحدث وتصفية حسب الحالة وتفاصيل مع تاريخ الحالات. |
| FR-R11 | المدير يرى جميع الطلبات مع التصفية حسب الحالة والرف والموظف والفترة، والبحث برقم الطلب. |
| FR-R12 | انتقال الحالة فقط وفق الجدول في القسم 5؛ لا تقبل عملية خارج المصفوفة. |
| FR-R13 | سبب إلغاء إلزامي، وملاحظة اختيارية في بدء أو إكمال المعالجة، يسجلان مع حدث الحالة. |
| FR-R14 | استخدام expected_version وrow lock أو تحديث ذري شرطي لمنع تضارب تغييرات الحالة؛ 409 عند نسخة قديمة. |
| FR-R15 | حفظ كل انتقال ناجح مع الحالة السابقة والجديدة والفاعل والتوقيت والملاحظة. لا يمكن تعديله من API. |
| FR-R16 | لا تنشأ حركة مخزون عند COMPLETED أو CANCELLED؛ الرصيد المرجعي يعدل في واجهة الإدارة فقط. |
| FR-R17 | رقم الطلب وحالته يظهران في شاشة نجاح الإنشاء؛ لا نجاح وهمي عند timeout. |
| FR-D01 | لوحة المدير تعرض اختصارات وقيم عدادات حالات الطلب الحالية؛ لا رسوم تحليلية أو تقارير BI. |
| FR-D02 | التحديث اليدوي لقائمة الطلبات وإعادة تحميل التفاصيل بعد انتقال الحالة. لا real-time أو push. |
| FR-D03 | جميع قوائم البيانات الكبيرة تدعم Pagination على الخادم. |
| FR-X01 | حالات واجهة واضحة: Loading, Empty, Error, Retry, Success؛ وتوضيح حقول الإدخال الخاطئة. |
| FR-X02 | تمييز الوظائف حسب الدور مع منع فتح صفحات الدور الآخر عند التنقل أو استعادة الجلسة. |

# 5. قواعد الأعمال ودورة الطلب

## 5.1 حالات الطلب
- PENDING: أرسل الطلب وينتظر المراجعة.
- PROCESSING: بدأ المدير معالجته.
- COMPLETED: انتهت المعالجة؛ حالة نهائية.
- CANCELLED: أُلغي مع سبب؛ حالة نهائية.

```mermaid
stateDiagram-v2
    [*] --> PENDING
    PENDING --> PROCESSING
    PENDING --> CANCELLED
    PROCESSING --> COMPLETED
    PROCESSING --> CANCELLED
    COMPLETED --> [*]
    CANCELLED --> [*]
```

| الحالة الحالية | الانتقالات المسموحة | شرط |
|---|---|---|
| PENDING | PROCESSING | Manager + expected_version |
| PENDING | CANCELLED | Manager + سبب غير فارغ + expected_version |
| PROCESSING | COMPLETED | Manager + expected_version |
| PROCESSING | CANCELLED | Manager + سبب غير فارغ + expected_version |
| COMPLETED | لا شيء | نهائية |
| CANCELLED | لا شيء | نهائية |

PENDING -> COMPLETED مباشرة ممنوع. الانتقال إلى الحالة نفسها أو عكس المسار ممنوع (409). لا إعادة فتح؛ عند حاجة جديدة ينشئ العامل طلباً جديداً. لا تخصيص إلزامي لمدير واحد؛ كل مدير نشط يمكنه المعالجة مع توثيق الفاعل ومنع السباق.

## 5.2 القيود
- BR-01: الطلب مرتبط برف واحد؛ نفس الصنف لا يكرر في عناصر الطلب.
- BR-02: الكمية المطلوبة ليست كمية المخزون، ولا يفرض سقف مرتبط بالرصيد المرجعي؛ السقف التقني 9999 لكل بند.
- BR-03: جميع حدود المخزون أعداد صحيحة؛ لا تحويل وحدات ولا كميات عشرية.
- BR-04: تعطيل رف/صنف/ربط يمنع طلبات جديدة فقط. الطلبات التاريخية والمفتوحة لا تحذف، ويمكن للمدير معالجتها أو إلغاؤها.
- BR-05: SKU ورمز الرف واسم المستخدم فريدة بعد التطبيع (trim، تحويل الرموز وأسماء المستخدمين إلى lowercase)، حتى لو كان السجل مؤرشفاً. تحفظ أسماء العرض العربية كما أدخلت بعد trim.
- BR-06: ملاحظة الطلب 0–500 حرف، وملاحظة الحالة 0–500 حرف؛ سبب الإلغاء 1–500 بعد trim. النصوص تعامل كنص عادي لا HTML.
- BR-07: اسم العرض والرف والصنف 1–120 حرفاً، الوحدة 1–30، الموقع 0–200، SKU ورمز الرف 1–64 من حروف ASCII والأرقام و- و_، اسم المستخدم 3–64 من ASCII والأرقام و._-.
- BR-08: كلمة المرور 12–64 حرفاً وبحد أقصى 72 بايت UTF-8 عند اعتماد bcrypt؛ لا تقص بصمت، ولا تمنع المسافات أو تفرض أنماطاً شكلية. يخزن hash فقط.
- BR-09: التواريخ UTC على الخادم؛ تحويل العرض إلى المنطقة الزمنية للجهاز.
- BR-10: عدم حذف البيانات التشغيلية مادياً عبر واجهة/API v1؛ الأرشفة والتعطيل. سياسة النسخ والاحتفاظ يحددها المشغل قبل الإنتاج؛ لا وعد بالحفظ الأبدي.
- BR-11: لا إرسال تلقائي لسلة محلية بعد انقطاع الاتصال؛ العمل دون اتصال خارج النطاق.
- BR-12: كل طلب جديد يحمل مفتاح idempotency من UUID صالح. يحتفظ الخادم بمفتاحه وعلاقة الطلب طوال حفظ الطلب؛ يحتفظ العميل بالسلة والمفتاح في الذاكرة فقط خلال المحاولة. لا تعد الحماية ضماناً لاستعادة السلة بعد إغلاق التطبيق قسراً؛ يمكن فحص My Requests قبل إعادة الإرسال.

# 6. هندسة النظام

```mermaid
flowchart TD
    W[Flutter Worker UI] --> H[HTTPS REST /api/v1]
    M[Flutter Manager UI] --> H
    H --> A[FastAPI API + Dependencies]
    A --> S[Application Services + RBAC]
    S --> R[SQLAlchemy Repositories / Sessions]
    R --> P[(PostgreSQL)]
    A --> L[Structured Logs]
    C[CLI / Alembic] --> P
```

- FastAPI monolith، وحدات auth/users/catalog/requests، لا خدمات مستقلة.
- API routers تتحقق من schema والتبعيات؛ business services تنفذ القواعد والمعاملات؛ models/repositories تتعامل مع قاعدة البيانات؛ لا منطق أعمال مهم في الواجهة.
- SQLAlchemy 2.x وPydantic 2.x وAlembic، واستخدام جلسة DB لكل طلب مع rollback عند الخطأ. اختيار SQLAlchemy sync مع psycopg لتقليل التعقيد؛ endpoints المتعاملة مع DB تكون sync أو تستخدم نمطاً غير حاجب متسقاً.
- Flutter: feature-first، طبقات data/domain/presentation بالقدر اللازم، ChangeNotifier/Provider أو ChangeNotifier مع آلية حقن بسيطة؛ اختيار ChangeNotifier دون مكتبة إدارة حالة معقدة. Dio لطلبات HTTP وflutter_secure_storage للرموز، مع تثبيت الإصدارات في lockfile.
- لا تكرار لقواعد الصلاحيات في عدة أماكن خادمية. التحقق في backend هو المرجع؛ العميل للتحسين البصري فقط.
- اختيار Python 3.12 وPostgreSQL 16 وFlutter stable المتوافق عند التأسيس كنقطة بدء تنفيذية، وليس ادعاء أنها أحدث الإصدارات. تثبت إصدارات SDK والحزم المدعومة التي نجحت عليها الاختبارات، ويوثق أي تغيير مطلوب للتوافق.

# 7. قاعدة البيانات

كل PK داخلي UUID (مولد خادمياً)، والتواريخ TIMESTAMPTZ، وعلاقات FK مقيدة RESTRICT للبيانات التشغيلية. جميع الحقول الإلزامية NOT NULL ما لم تذكر nullable. أسماء الجداول بالجمع وsnake_case. لا تستخدم create_all بدلاً من Alembic في بيئات التشغيل.

| الجدول | الحقول الأساسية |
|---|---|
| users | id PK, username unique, display_name, password_hash, role ENUM(WORKER,MANAGER), is_active bool, must_change_password bool, token_version int default 1, created_at, updated_at |
| products | id PK, sku unique, name, unit, is_active bool, created_at, updated_at |
| shelves | id PK, code unique, name, location nullable, is_active bool, created_at, updated_at |
| product_on_shelves | id PK, shelf_id FK, product_id FK, current_quantity int, critical_threshold int, low_threshold int, is_active bool, created_at, updated_at, UNIQUE(shelf_id,product_id) |
| requests | id PK, request_number unique, worker_id FK, shelf_id FK, worker_name_snapshot, shelf_code_snapshot, shelf_name_snapshot, status ENUM, note nullable, version int default 1, idempotency_key UUID, payload_hash, created_at, updated_at, UNIQUE(worker_id,idempotency_key) |
| request_items | id PK, request_id FK, product_on_shelf_id FK, product_id FK, sku_snapshot, name_snapshot, unit_snapshot, quantity int, UNIQUE(request_id,product_id) |
| request_status_history | id PK, request_id FK, sequence int, from_status nullable, to_status ENUM, actor_id FK, actor_name_snapshot, note nullable, created_at, UNIQUE(request_id,sequence) |
| revoked_tokens | jti PK UUID, user_id FK, expires_at, revoked_at |
| login_rate_limits | key_hash PK, window_started_at, attempts int, blocked_until nullable, updated_at |

الجداول المساندة الثلاثة الأخيرة (status history, revocations, rate limits) إضافات تنفيذية لتغطية التدقيق والمصادقة في هذا الإصدار. سجل الحالات جزء دائم من تاريخ الطلب؛ تنظف الرموز المنتهية وسجلات rate limit القديمة دورياً بأمر CLI موثق.

## 7.1 ERD
```mermaid
erDiagram
    USERS ||--o{ REQUESTS : submits
    SHELVES ||--o{ PRODUCT_ON_SHELVES : contains
    PRODUCTS ||--o{ PRODUCT_ON_SHELVES : assigned
    SHELVES ||--o{ REQUESTS : relates_to
    REQUESTS ||--|{ REQUEST_ITEMS : has
    PRODUCTS ||--o{ REQUEST_ITEMS : snapshot_of
    PRODUCT_ON_SHELVES ||--o{ REQUEST_ITEMS : references
    REQUESTS ||--|{ REQUEST_STATUS_HISTORY : tracks
    USERS ||--o{ REQUEST_STATUS_HISTORY : acts
    USERS ||--o{ REVOKED_TOKENS : owns
```

## 7.2 قيود وفهارس
- CHECK current_quantity BETWEEN 0 AND 999999؛ critical_threshold >= 0؛ low_threshold > critical_threshold وlow_threshold <= 999999.
- CHECK request_items.quantity BETWEEN 1 AND 9999؛ version >= 1؛ sequence >= 1؛ token_version >= 1؛ attempts >= 0.
- FK + uniqueness كما في الجدول، مع فهارس على أعمدة FK المستخدمة في الاستعلام.
- Index requests(worker_id,created_at DESC,id)، requests(status,created_at DESC,id)، requests(shelf_id,created_at DESC,id)، request_status_history(request_id,sequence)، revoked_tokens(expires_at)، login_rate_limits(updated_at).
- رقم الطلب بصيغة SH-00000001 من PostgreSQL sequence مستقلة؛ الفجوات مسموحة عند rollback. لا تستخدم MAX+1.
- يضمن الخادم أن كل منتج مرتبط بالرف المحدد، ويأخذ locks على الربط والرف والصنف أثناء تحقق الإنشاء عند الحاجة لمنع التعارض مع الأرشفة، بترتيب ثابت لتقليل deadlocks. كل تغييرات الإدارة المتعارضة تستخدم المعاملات نفسها.
- الحقول snapshot لا تعدل بعد إنشاء الطلب. عدد العناصر 1–100 وتطابق علاقة الصنف مع الربط يتحقق منهما service في المعاملة مع اختبارات تكامل.

# 8. مواصفات REST API

Base: `/api/v1`، JSON UTF-8، Authorization: Bearer <JWT>، Content-Type: application/json. لا أسرار في query strings. health غير مصادق ولا يكشف تفاصيل حساسة. جميع endpoints الأخرى تتطلب مصادقة إلا login.

## 8.1 العقود العامة
- المورد الواحد: كائن JSON مباشر. القائمة: `{ "items": [], "page": 1, "page_size": 20, "total": 0 }`.
- pagination: page >= 1، page_size بين 1 و100 (default 20). ترتيب ثابت، والطلبات الأحدث أولاً مع id لكسر التعادل.
- الأخطاء: `{ "error": { "code": "VALIDATION_ERROR", "message": "...", "details": [{"field":"...","reason":"..."}], "request_id": "..." } }`؛ لا stack traces أو SQL في الرد. details اختيارية.
- 200 قراءة/تعديل/إعادة idempotency، 201 إنشاء، 204 logout، 401 رمز أو بيانات اعتماد غير صحيحة، 403 دور غير مسموح أو يجب تغيير كلمة المرور، 404 مورد غير موجود أو طلب يخص موظفاً آخر، 409 تعارض حالة/نسخة/مفتاح/تفرد، 422 إدخال غير صالح أو عنصر غير نشط، 429 حدود محاولات، 503 عدم جاهزية.
- مخططات Pydantic تمنع الحقول الإضافية في عمليات الكتابة (extra=forbid) وتستخدم strict integers للكميات. استجابة المستخدم لا تتضمن password_hash أو token_version أو أي سر.
- التواريخ ISO 8601 UTC. IDs بصيغة UUID. الحالات والأدوار وقيم حالة المخزون نصوص uppercase.

## 8.2 الهوية
| Method | Path | المدخلات/المخرجات |
|---|---|---|
| POST | /auth/login | username,password → access_token,token_type=bearer,expires_in=3600,user |
| GET | /auth/me | UserPublic: id,username,display_name,role,is_active,must_change_password |
| POST | /auth/change-password | current_password,new_password → 200 success؛ يبطل الرموز ويطلب تسجيل الدخول مجدداً |
| POST | /auth/logout | إبطال jti الحالي، 204 |
| GET | /health/live | 200 إذا كانت العملية تعمل |
| GET | /health/ready | 200 إذا كان DB متاحاً والترحيلات على head؛ وإلا 503 |

## 8.3 الحسابات (Manager)
| Method | Path | الوظيفة |
|---|---|---|
| GET | /users | العمال فقط؛ q,is_active,page,page_size |
| POST | /users | username,display_name,temporary_password؛ role يحدد خادمياً WORKER |
| GET | /users/{id} | تفاصيل Worker |
| PATCH | /users/{id} | display_name أو is_active؛ لا username/role/password هنا |
| POST | /users/{id}/reset-password | temporary_password؛ إبطال الرموز وفرض التغيير |

## 8.4 الأصناف والرفوف والربط
| Method | Path | الدور / الوظيفة |
|---|---|---|
| GET | /products | Manager؛ q,is_active,pagination |
| POST | /products | Manager؛ sku,name,unit |
| GET | /products/{id} | Manager؛ تفاصيل |
| PATCH | /products/{id} | Manager؛ sku,name,unit,is_active |
| GET | /shelves | Worker/Manager؛ q,pagination؛ Manager يمكنه is_active |
| POST | /shelves | Manager؛ code,name,location |
| GET | /shelves/{id} | Worker (نشط فقط)/Manager |
| PATCH | /shelves/{id} | Manager؛ code,name,location,is_active |
| GET | /shelves/{id}/products | Worker/Manager؛ q,stock_status,pagination؛ Manager يمكنه is_active |
| POST | /shelves/{id}/products | Manager؛ product_id,current_quantity,critical_threshold,low_threshold |
| PATCH | /shelves/{id}/products/{link_id} | Manager؛ current_quantity,critical_threshold,low_threshold,is_active؛ لا تغيير product_id |

ShelfProductPublic: id (link UUID), shelf_id, product_id, sku, name, unit, current_quantity, critical_threshold, low_threshold, stock_status, is_active (حالة الرابط)، product_is_active؛ يطبق العامل فلاتر النشاط الثلاثة خادمياً. Manager يستطيع رؤية روابط الصنف المؤرشف مع وسم واضح. إنشاء ربط موجود مسبقاً 409؛ يعاد تفعيله عبر PATCH.

## 8.5 الطلبات
| Method | Path | الدور / الوظيفة |
|---|---|---|
| POST | /requests | Worker؛ Idempotency-Key إلزامي؛ إنشاء طلب |
| GET | /requests | Worker: own only؛ Manager: all؛ status,shelf_id,from,to,page,page_size؛ Manager فقط worker_id,q (رقم الطلب) |
| GET | /requests/{id} | Worker: own only؛ Manager: all؛ التفاصيل وسجل الحالة |
| PATCH | /requests/{id}/status | Manager؛ status,expected_version,note |
| GET | /dashboard/summary | Manager؛ عداد لكل حالة من جميع الطلبات |

الفترة from,to تواريخ ISO UTC، from شامل وto غير شامل، وترفض from >= to. لا يسمح للعامل بفلتر worker_id لتغيير الملكية. القائمة تعيد id,request_number,worker_name,shelf_name,status,item_count,total_quantity,version,created_at,updated_at. التفاصيل تضيف shelf_id,worker_id,note,items,history. كل item يعرض id,product_id,sku,name,unit,quantity من snapshots. كل history يعرض sequence,from_status,to_status,actor_name,note,created_at.

مثال طلب إنشاء (IDs توضيحية فقط):

```http
POST /api/v1/requests
Authorization: Bearer <access_token>
Idempotency-Key: 7b3a1000-0000-4000-8000-000000000001
Content-Type: application/json
```
```json
{
  "shelf_id": "7b3a1000-0000-4000-8000-000000000002",
  "items": [
    {"product_on_shelf_id": "7b3a1000-0000-4000-8000-000000000003", "quantity": 6}
  ],
  "note": "تزويد رف المشروبات"
}
```

نجاح 201 يعيد RequestDetail كاملاً مع status=PENDING,version=1، وحدث history الأول من null إلى PENDING. إعادة المفتاح بنفس المحتوى تعيد 200 ونفس id مع الحالة الحالية؛ لا تنشئ سجلاً جديداً. يحسب payload_hash من JSON canonical للرف والعناصر مرتبة حسب link_id والملاحظة المطبعة؛ لا يتأثر بترتيب العناصر. تعالج unique race باسترجاع الطلب الموجود بعد rollback ومقارنة hash.

تحديث الحالة:
```json
{"status":"PROCESSING","expected_version":1,"note":"بدأ التجهيز"}
```
للإلغاء `status=CANCELLED` وتستخدم note لسبب الإلغاء. نجاح PATCH يعيد التفاصيل بإصدار جديد وسجل حدث جديد. لا يسمح بتغيير حقول الطلب الأخرى.

# 9. تجربة المستخدم والشاشات

هوية بصرية داخلية بسيطة ومحايدة، اتجاه RTL، أزرار واضحة، حالات بألوان مع نص لا يعتمد على اللون وحده. لا animations ثقيلة. تصميم للهواتف أولاً مع التكيف عند العرض الأكبر. اللغة العربية واجهة الإصدار، المصطلحات التقنية يمكن استخدامها في السجلات فقط.

## 9.1 شاشات مشتركة
| Screen | الوظائف ومعيار القبول |
|---|---|
| Splash / Session Gate | استعادة الرمز و/me، توجيه حسب الدور، حذف الرمز غير الصالح، Retry عند خطأ الشبكة دون اعتباره خروجاً تلقائياً |
| Login | اسم مستخدم/كلمة مرور، إظهار/إخفاء، أخطاء عامة، loading، منع الضغط المكرر |
| Change Password | الحالية والجديدة والتأكيد؛ إجبارية عند must_change_password، إعادة تسجيل الدخول بعد النجاح |
| Profile | اسم المستخدم والدور وتغيير كلمة المرور والخروج بتأكيد |

## 9.2 Worker
| Screen | الوظائف |
|---|---|
| Worker Home | الوصول إلى الرفوف وطلباتي والملف الشخصي |
| Worker Shelves | قائمة رفوف نشطة، بحث، تحميل صفحات، empty/retry |
| Shelf Products | اسم الرف، بطاقات أصناف، رمز ووحدة وحالة مخزون، عداد +/−، إدخال كمية، شريط عدد البنود/مراجعة الطلب |
| Review Request | عرض مختصر للأصناف والكميات، تعديل/إزالة، ملاحظة، زر إرسال، العودة دون خسارة السلة في الجلسة |
| Request Success | رقم الطلب، الحالة الأولية، فتح التفاصيل أو العودة |
| My Requests | قائمة طلبات العامل، فلترة الحالات، تحديث يدوي، Pagination |
| Request Detail | بيانات ثابتة، قائمة العناصر، الملاحظات، تسلسل زمني للحالة، تحديث يدوي؛ لا أزرار تعديل أو إلغاء |

## 9.3 Manager
| Screen | الوظائف |
|---|---|
| Manager Dashboard | عدادات الحالات وروابط الطلبات والرفوف والأصناف والعمال والملف الشخصي |
| All Requests | بحث بالرقم، تصفية بالحالة/الرف/العامل/الفترة، الأحدث أولاً |
| Manager Request Detail | تفاصيل الطلب وسجل الحالة وأزرار الانتقالات المسموحة فقط، تأكيد الإكمال، إدخال سبب الإلغاء، إعادة التحميل عند 409 |
| Products List / Form | بحث وتصفية، إنشاء/تعديل/أرشفة وإعادة تفعيل، رسالة فريدة عند التعارض |
| Shelves List / Form | إنشاء/تعديل/أرشفة وإعادة تفعيل، فتح تفاصيل الرف |
| Shelf Management | روابط الأصناف، إضافة ربط، تحرير الرصيد والحدود وحالة النشاط، إظهار الفرق بين رصيد الرف والكمية المطلوبة |
| Workers List / Form | إنشاء/تعديل الاسم/تفعيل/تعطيل، إعادة تعيين كلمة المرور مع تأكيد؛ لا إدارة المديرين |

## 9.4 معايير الواجهة
- مساحة لمس لا تقل عن 48 logical px للعناصر الأساسية، تباين النص العادي المستهدف 4.5:1، ودعم text scaling حتى 200% دون فقد الوظائف الأساسية؛ دعم TalkBack labels لأزرار الكمية والحالات.
- عدم إخفاء نصوص الأخطاء خلف لوحة المفاتيح. الحقول الطويلة تلتف، والقوائم تستعمل lazy rendering، والتواريخ مقروءة.
- عند فقد الاتصال: رسالة واضحة وإعادة محاولة؛ لا شاشة فارغة غير مفسرة. لا حفظ دائم لسلة أو بيانات عمل دون اتصال. توثيق أن إغلاق العملية قد يفقد السلة.
- عند خروج المستخدم أو تبديل الحساب تصفر السلة وبيانات الجلسة المؤقتة. لا تعرض بيانات عامل سابق لمستخدم جديد.

# 10. الأمان والمتطلبات غير الوظيفية

| ID | معيار إلزامي وقابل للتحقق |
|---|---|
| NFR-01 | HTTPS في الإنتاج، منع cleartext في Android release، عدم تعطيل شهادة TLS أو pin غير موثق؛ HTTP محلياً في debug فقط. |
| NFR-02 | bcrypt بتكلفة تبدأ من 12 وتضبط بناء على قياس بيئة التشغيل؛ التحقق من حد 72 بايت. لا plaintext في DB أو logs أو analytics. |
| NFR-03 | JWT HS256 مع مفتاح عشوائي >= 256 bit من secret/env، claims sub,role,iat,exp,jti,iss,aud,token_version؛ allowlist للخوارزمية والتحقق من exp/issuer/audience والتوقيع وحالة الحساب والدور من DB. |
| NFR-04 | الخادم يطبق RBAC وobject-level authorization في كل مسار محمي. لا ثقة في worker_id أو role من العميل. |
| NFR-05 | تخزين token عبر flutter_secure_storage، منع تسجيله في HTTP interceptors، عدم حفظ كلمات المرور محلياً. استبعاد التخزين الحساس من نسخ Android الاحتياطية حيث يلزم. |
| NFR-06 | Rate limit دائم عبر PostgreSQL (atomic update): 5 محاولات فاشلة لكل username+IP خلال 15 دقيقة، و30 لكل IP خلال 15 دقيقة كافتراض؛ 429 مع Retry-After حتى انتهاء النافذة. مفاتيح HMAC/hashed لا تكشف اسم المستخدم مباشرة؛ اعتماد عنوان العميل من trusted proxy فقط. تهيئة reverse proxy لحدود عامة للطلبات. |
| NFR-07 | استعلامات ORM/parameterized queries، منع SQL الخام المبني بالنصوص غير الموثوقة؛ validation لكل API. |
| NFR-08 | عدم نشر DB للإنترنت؛ حساب runtime محدود غير superuser، حساب migrations منفصل؛ الأسرار في env أو secret store، .env.example دون قيم حقيقية. |
| NFR-09 | سجل structured logs يحوي request_id,endpoint,status,duration,actor_id عند توفره، وأحداث auth/admin/status دون passwords/tokens أو محتوى حساس. سجل تاريخ الحالات في DB محمي من أي تعديل عبر API. |
| NFR-10 | حدود body مقترحة 64 KiB، مهلة اتصال العميل 10s وقراءة 30s، حد الصفحات والكميات، timeouts للـ DB، ولا رفع ملفات. لا إعادة تلقائية لطلبات الكتابة إلا إعادة idempotent صريحة وفق العقد. |
| NFR-11 | CORS غير مفعل للويب ما لم يحتج تشغيل واجهة ويب مستقبلاً؛ لا wildcard credentials. Docs/OpenAPI غير متاحين للعامة في الإنتاج، ويجوز تقييدهما إدارياً. |
| NFR-12 | مراجعة التبعيات والأسرار باستخدام أدوات مثل pip-audit, Gitleaks، وفحص الحزم المتاحة في Flutter؛ لا ثغرات Critical/High مؤكدة وقابلة للاستغلال بلا إصلاح أو قرار قبول مخاطر موثق. |
| NFR-13 | الأداء المستهدف في بيئة اختبار موثقة (2 vCPU,4GB RAM، PostgreSQL محلي على نفس المضيف، 10000 صنف، 100 رف، 50000 ربط، 10000 طلب، و20 مستخدماً متزامناً): p95 للقراءات <= 500ms ولإنشاء طلب 20 عنصراً أو انتقال حالة <= 1000ms دون الشبكة الخارجية؛ خطأ خادمي <1% في الحمل المستقر. لا تشمل login تكلفة bcrypt. قياس 5 دقائق بعد warm-up دقيقة، توثيق النتائج والموارد. |
| NFR-14 | النسخ الاحتياطي المشفر يومياً وفيما قبل الترحيلات المهمة، احتفاظ تشغيلي مقترح 14 يوماً، تجربة restore منفصلة قبل التسليم. هدف RPO <=24h وRTO <=4h في بيئة الإنتاج الفعلية، ويجب إثبات قابلية الاستعادة؛ لا ادعاء SLA دون بنية مناسبة. |
| NFR-15 | لا سر hardcoded، إعدادات حسب البيئة، startup يفشل عند غياب إعداد أساسي أو مفتاح غير مناسب. |
| NFR-16 | اختبار على Android API 23+ إذا دعمته التبعيات المختارة، وتوثيق الحد الأدنى النهائي وفق نتائج SDK الفعلية؛ جهاز/محاكي حديث واختبار تثبيت APK حقيقي قبل تسليم إصدار Android. |
| NFR-17 | قابلية الصيانة: types واضحة، formatting/lint، migrations، OpenAPI، توثيق تشغيل وتغيير النسخة، فصل المسؤوليات واختبارات آلية. |
| NFR-18 | تنظيف دوري لـ revoked_tokens وlogin_rate_limits المنتهية دون حذف سجل الطلبات، ونسخ احتياطية وlogs وفق سياسة المشغل. |

## 10.1 نموذج التهديدات
| التهديد | الضبط | اختبار القبول |
|---|---|---|
| Broken Access Control / IDOR | RBAC وفلترة الملكية | Worker A لا يرى طلب B، لا يستطيع PATCH status |
| SQL Injection | معاملات آمنة وORM | نصوص SQL في البحث/الملاحظات لا تغير الاستعلام أو البيانات |
| Brute force / enumeration | أخطاء عامة وrate limits وdummy hash للحساب غير الموجود | 401 متماثلة ثم 429 عند تجاوز الحدود |
| Token theft/replay | TLS وsecure storage وexp وjti revocation وtoken_version | الرمز المنتهي أو المسجل كملغى يرفض |
| Mass assignment | allowlist fields وextra=forbid | إرسال role/status/worker_id في create يرفض |
| Duplicate submission | Idempotency وunique constraints | إعادة الطلب والتزامن لا يكرران السجل |
| Race condition | transaction/row lock/expected_version | انتقالان متضاربان ينتج عنهما نجاح واحد فقط |
| Data exposure | least privilege وlog redaction وprivate DB | لا كلمات مرور أو JWT في logs/responses |
| Resource exhaustion | body/pagination/timeout/rate limits | الطلبات الضخمة ترفض، والخدمة تظل قابلة للعمل |

# 11. هيكل المستودع المقترح

```text
shelves/
├── backend/
│   ├── app/
│   │   ├── main.py
│   │   ├── core/            # config, security, exceptions, logging
│   │   ├── db/              # session, base, transactions
│   │   ├── modules/
│   │   │   ├── auth/        # router, schemas, service
│   │   │   ├── users/       # models, router, schemas, service
│   │   │   ├── catalog/     # products, shelves, links
│   │   │   └── requests/    # lifecycle, history, idempotency
│   │   └── cli/             # create-manager, dev-seed, cleanup
│   ├── alembic/
│   ├── tests/               # unit, integration, API, security
│   ├── alembic.ini
│   ├── pyproject.toml
│   ├── requirements.lock    # أو lockfile حقيقي للأداة المختارة
│   └── Dockerfile
├── mobile/
│   ├── lib/
│   │   ├── app/             # routing, theme, session
│   │   ├── core/            # API, secure storage, errors, widgets
│   │   └── features/        # auth, profile, worker, manager, catalog
│   ├── test/
│   ├── integration_test/
│   ├── android/
│   ├── pubspec.yaml
│   └── pubspec.lock
├── docs/
│   ├── SRS.md
│   ├── ARCHITECTURE.md
│   ├── DATABASE.md
│   ├── API.md
│   ├── SECURITY.md
│   ├── TESTING.md
│   ├── DEPLOYMENT.md
│   ├── USER_GUIDE_AR.md
│   └── ACCEPTANCE_MATRIX.md
├── scripts/                 # تشغيل واختبار ونسخ واستعادة
├── .github/workflows/ci.yml
├── compose.yaml
├── .env.example
├── .gitignore
└── README.md
```

الهيكل إرشادي وليس غاية مستقلة؛ لا ملفات فارغة توهم اكتمال ميزة. أسماء المسارات والعقود المحددة في SRS ملزمة. تثبت التبعيات، لا تعدل migration سبق تطبيقها في بيئات مشتركة؛ أنشئ migration تصحيحية.

# 12. التشغيل والنشر

## 12.1 نقطة البداية
المطلوب: Git، Docker Engine وDocker Compose، Python 3.12 (عند التطوير خارج الحاوية)، Flutter SDK stable مثبت، Android SDK وJDK المتوافقان مع Flutter/Gradle، هاتف أو emulator. لا يشترط جهاز قوي لبدء backend؛ بناء APK يتطلب بيئة Android مناسبة.

إنشاء مستودع `shelves`، وضع هذه الوثيقة في `docs/SRS.md`، ثم Phase 1 فقط. لا تنشئ المشروع بالكامل دفعة واحدة قبل إثبات أساس التشغيل.

أوامر التشغيل المستهدفة التي يجب أن يوفرها المشروع بعد تنفيذه (ليست أوامر يمكن تنفيذها على الوثيقة وحدها):

```bash
cp .env.example .env
# اضبط DB credentials وJWT_SECRET وRATE_LIMIT_HMAC_KEY محلياً؛ لا ترفع .env إلى Git
# مثال لتوليد مفتاح عشوائي؛ خزّن الناتج بشكل آمن
python -c 'import secrets; print(secrets.token_urlsafe(48))'
docker compose up -d db
docker compose run --rm migrate
docker compose up -d api
curl -fsS http://127.0.0.1:8000/api/v1/health/ready
docker compose exec api python -m app.cli.create_manager
```

```bash
cd mobile
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

10.0.2.2 عنوان مضيف Android Emulator؛ الهاتف الحقيقي يستخدم عنوان الخادم المتاح على الشبكة مع إعداد debug مناسب. نسخة release تستخدم HTTPS فقط. لا تضمن مفاتيح signing داخل Git.

## 12.2 إعدادات البيئة
APP_ENV, DATABASE_URL, MIGRATION_DATABASE_URL (لحاوية migrate فقط), JWT_SECRET, JWT_ISSUER, JWT_AUDIENCE, JWT_EXP_MINUTES, RATE_LIMIT_HMAC_KEY, TRUSTED_PROXY_IPS, LOG_LEVEL. تحدد API_BASE_URL للـ Flutter بالـ dart-define. قيم البيئة المفقودة تسبب خطأ صريحاً. PostgreSQL private network، bind محلي للـ API أثناء dev، TLS reverse proxy في prod. Compose يتضمن db,migrate,api؛ migrate one-shot، وapi يعتمد على DB جاهز وترحيل ناجح. لا حسابات demo في production.

## 12.3 الإنتاج
- خادم Linux داخلي أو VPS مناسب، DNS وشهادة HTTPS، firewall وreverse proxy، DB volume خاص، secrets منفصلة.
- تطبيق migrations بعد أخذ backup، وفحص readiness، وخطة rollback موثقة للإصدار وقاعدة البيانات (لا downgrade عشوائي بعد تغير البيانات).
- مراقبة صحة الخدمة والسجلات من أدوات التشغيل، وليس ميزة تحليلات في التطبيق.
- نسخ احتياطي PostgreSQL باستخدام pg_dump بصيغة custom أو وسيلة مكافئة، استعادة إلى قاعدة منفصلة بـ pg_restore والتحقق من المستخدمين والطلبات والعلاقات.
- بناء Android release APK باستخدام signing key يملكها صاحب المشروع. توثيق versionName=1.0.0 وversionCode مناسب؛ تسليم APK وSHA-256. عدم ادعاء التوقيع إن لم تتوفر المفاتيح؛ يمكن توقيع نسخة اختبار محلية مؤقتة مع تمييزها، ولا تعتبر تسليماً إنتاجياً.

# 13. خطة التنفيذ المرحلية

لا تنتقل المرحلة حتى تُنفذ وتُراجع وتُختبر. كل تسليم يحوي diff/commit، نسخة ملفات المشروع كاملة عند طلبها، تقرير اختبار بأوامر التنفيذ والمخرجات، وأي عوائق. لا إعادة بناء مرحلة مستقرة أو تغيير عقد دون توثيق.

| المرحلة | المخرجات المطلوبة | بوابة القبول |
|---|---|---|
| 1 — Foundation | Git structure، إعدادات typed، Docker Compose db/migrate/api، FastAPI، health endpoints، models/migrations الأساسية (بلا API أعمال)، Flutter skeleton، CI أولية | تشغيل PG وmigration من DB فارغة، live/ready صحيحة، Flutter analyze/test skeleton ينجح |
| 2 — Authentication & RBAC | login/me/logout/change-password، bcrypt/JWT، revocation، limits، CLI المدير، شاشة login/session/profile | اختبار 401/403، token expiry/revocation/forced change، اختبار login على العميل |
| 3 — Catalog & Users | Worker management، Product/Shelf/Link models/services/APIs، manager forms، worker shelves/products read-only | unique/validation/archive/RBAC واختبارات UI |
| 4 — Worker Request System | RequestCartController، Review، submit/idempotency/snapshots/history initial، My Requests وdetails | رحلة العامل كاملة، atomicity/ownership/duplicates وتحقق من API الحقيقي |
| 5 — Manager Dashboard | dashboard، all requests، تفاصيل، transition service/history/version، تأكيد الإلغاء والإكمال | دورة PENDING→PROCESSING→COMPLETED والإلغاء وتعارض متزامن |
| 6 — Integration & UX | دمج كل الشاشات، routing، Arabic RTL، loading/empty/error، edge cases، accessibility | رحلة من إنشاء العامل والكتالوج إلى إكمال الطلب عبر التطبيق الحقيقي |
| 7 — Security & Reliability | إعدادات production، limits، redaction، scanner، backup/restore، قياس الحمل | اختبارات الأمان والأداء واستعادة backup موثقة |
| 8 — Release & Acceptance | APK، CI كاملة، وثائق، OpenAPI، تقارير وملف traceability وZIP | جميع المتطلبات الإلزامية PASS، دون عيوب مانعة، توقيع/تشغيل APK وتحقق نشر مستهدف |

# 14. الاختبارات ومعايير القبول

## 14.1 استراتيجية الاختبار
- Backend unit: pure business rules، thresholds، lifecycle، normalization، hash canonicalization.
- Backend integration/API: pytest + HTTPX/TestClient + PostgreSQL فعلي في DB اختبار مع migrations، لا SQLite بدلاً من اختبار قيود PostgreSQL. تغطية المعاملات والسباقات من جلسات مستقلة.
- Flutter unit/widget: controller، API parsing، session، validation، RTL، حالات الأخطاء وأزرار الكميات.
- Flutter integration/E2E: Android emulator/physical مع API وDB حقيقيين؛ ليس mock فقط.
- Security: negative tests على HTTP وsecret/dependency scan. Performance: harness موثق وبيانات اصطناعية قابلة للتوليد. Backup: استعادة فعلية.

## 14.2 حالات القبول الأساسية
| ID | الاختبار | النتيجة المطلوبة | التتبع |
|---|---|---|---|
| TC-01 | DB فارغة + migrate + health | جميع الجداول والقيود، ready 200 | Phase 1 |
| TC-02 | إيقاف DB | ready 503، live 200 طالما العملية سليمة | Phase 1 |
| TC-03 | دخول صالح لكل دور | JWT صحيح وتوجيه مناسب | FR-A01,A03 |
| TC-04 | كلمة خاطئة/مستخدم مجهول/معطل | 401 عام | FR-A02 |
| TC-05 | رمز مفقود/مزور/منتهي/issuer غير صالح | 401 | FR-A04,NFR-03 |
| TC-06 | العامل يحاول عمليات المدير | 403 بلا تعديل | FR-U01,FR-R12,NFR-04 |
| TC-07 | تغيير كلمة المرور ثم استخدام الرمز السابق | 401 للقديم، الدخول بالجديدة ينجح | FR-A05 |
| TC-08 | logout ثم إعادة استخدام jti | 401 | FR-A06 |
| TC-09 | إنشاء Manager بالـ CLI ثم دخول | صالح؛ لا كلمة مرور افتراضية | FR-A07 |
| TC-10 | Worker مؤقت يحاول GET shelves قبل التغيير | 403، ثم نجاح بعد التغيير وإعادة الدخول | FR-A08 |
| TC-11 | إنشاء/بحث/تعديل/تعطيل Worker وإعادة ضبط | نجاح حسب الدور؛ إبطال الرموز | FR-U01–03 |
| TC-12 | إنشاء SKU/رمز/username مكرر بعد التطبيع | 409؛ لا تكرار | FR-P01,FR-S01,FR-U01 |
| TC-13 | إنشاء/تعديل/بحث/أرشفة/استعادة صنف | نجاح، snapshot الطلب القديم لا يتغير | FR-P02–03,FR-R06 |
| TC-14 | إنشاء/تعديل/بحث/أرشفة/استعادة رف | العامل لا يرى المؤرشف | FR-S01–03 |
| TC-15 | ربط صنف مرتين أو ربط بكيان غير صالح | 409/404/422 وفق الحالة | FR-L01 |
| TC-16 | حدود المخزون: q=critical, critical+1, low, low+1 | CRITICAL,LOW,LOW,AVAILABLE | FR-L02–03 |
| TC-17 | حدود سالبة أو low<=critical | 422 دون تعديل | FR-L02 |
| TC-18 | تحديث الرصيد وتعطيل الربط | Manager فقط؛ لا يظهر للعامل | FR-L04–05 |
| TC-19 | طلب صالح فيه عدة عناصر | 201، PENDING، version=1، history=1 | FR-R01,R05,R06 |
| TC-20 | كمية صفر/سالبة/كسر/10000 أو عناصر 0/101 أو مكررة | 422، لا رأس جزئي | FR-R01,R08 |
| TC-21 | عنصر من رف آخر أو ربط مؤرشف | 422، rollback كامل | FR-R08 |
| TC-22 | فشل إدخال عنصر أثناء المعاملة | لا طلب ولا عناصر ولا تاريخ جزئي | FR-R06,R08 |
| TC-23 | Idempotency: نفس المفتاح والمحتوى متزامناً | طلب واحد، 201 و200، id واحد | FR-R07 |
| TC-24 | نفس المفتاح ومحتوى مختلف | 409 | FR-R07 |
| TC-25 | تعديل/حذف عناصر طلب مرسل | لا API يدعم ذلك؛ رفض دون تغيير | FR-R09 |
| TC-26 | Worker A يقرأ تفاصيل/قائمة B | 404 للتفاصيل، قائمة own-only | FR-R10 |
| TC-27 | بحث وتصفية وصفحات المدير | نتائج صحيحة، لا تسرب خارج الفلتر | FR-R11,FR-D03 |
| TC-28 | PENDING→PROCESSING→COMPLETED | history صحيح، version=3 | FR-R12,R15 |
| TC-29 | PENDING→COMPLETED أو نهائي→أي حالة | 409 بلا حدث جديد | FR-R12 |
| TC-30 | إلغاء PENDING/PROCESSING مع/دون سبب | نجاح مع سبب، 422 بدونه | FR-R13 |
| TC-31 | تحديثان بنفس expected_version | واحد ينجح، الآخر 409، لا ازدواج | FR-R14 |
| TC-32 | إكمال طلب | رصيد الربط لم يتغير | FR-R16 |
| TC-33 | واجهة +/− وصفر وتبديل رف ومراجعة | السلة صحيحة، التأكيد يحمي من الفقد | FR-R02–04 |
| TC-34 | timeout بعد حفظ الطلب ثم إعادة المحاولة | لا duplicate، لا نجاح قبل تأكيد | FR-R07,R17 |
| TC-35 | لوحة المدير وتحديث القائمة | العدادات تساوي قاعدة البيانات | FR-D01–02 |
| TC-36 | UI تحميل/فارغة/خطأ/RTL/text scaling | حالات واضحة ولا overflow مانع | FR-X01–02,NFR-16 |
| TC-37 | محاولات دخول متكررة ومتزامنة | 429 بعد الحد، انتهاء النافذة | NFR-06 |
| TC-38 | SQL injection strings / mass assignment | لا تنفيذ غير مقصود، 422 للحقول المحظورة | NFR-04,07 |
| TC-39 | مراجعة السجلات والردود والتخزين | لا أسرار، لا plaintext، secure storage | NFR-02,05,09 |
| TC-40 | HTTPS release وإعدادات النشر | TLS صالح، HTTP ممنوع، docs غير عامة، DB خاصة | NFR-01,08,11,15 |
| TC-41 | body limit / pagination / timeout | رفض آمن وحدود فعالة | NFR-10 |
| TC-42 | dependency/secret scan | تقرير موثق، لا عوائق غير معالجة | NFR-12 |
| TC-43 | حمل مرجعي | نتائج تحقق NFR-13 أو تمنع قبول الأداء | NFR-13 |
| TC-44 | backup/restore منفصل | استعادة بيانات متطابقة وعلاقات سليمة، قياس RTO | NFR-14 |
| TC-45 | تثبيت APK وتشغيل رحلة كاملة | Manager ينشئ Worker وكتالوج، Worker يرسل، Manager يكمل، Worker يرى COMPLETED | NFR-16,FR core |
| TC-46 | CI من checkout نظيف | lint/test/build المطلوبة تمر | NFR-17 |
| TC-47 | تنظيف سجلات منتهية | لا حذف لرموز غير منتهية أو طلبات تاريخية | NFR-18 |
| TC-48 | خروج/تبديل حساب/انقطاع اتصال | لا بيانات بين الحسابات، retry دون false success | FR-A06,FR-X01–02 |

تضاف اختبارات أدق لكل requirement ID وتربط بأسماء ملفات الاختبارات الفعلية. هذا الجدول حد أدنى، ولا يغني عن تغطية المسارات السلبية لجميع endpoints.

## 14.3 أوامر تحقق مستهدفة
```bash
# backend (داخل بيئة الاختبار الموثقة، DB اختبار منفصلة)
ruff check .
ruff format --check .
pytest -q --cov=app --cov-report=term-missing --cov-fail-under=80
# mobile
flutter analyze
flutter test --coverage
flutter test integration_test
flutter build apk --release --dart-define=API_BASE_URL=https://<configured-host>/api/v1
```
Backend coverage >=80% line coverage، مع اختبارات مباشرة لجميع انتقالات lifecycle وقواعد الملكية والـ idempotency. Flutter coverage مستهدف >=80% لوحدات session/cart/API/domain المهمة، ويقاس بتقرير يحدد نطاقها؛ لا تعوض نسبة التغطية غياب رحلة E2E. CI لا يتجاهل failures أو يخفي tests skipped. التكامل مع SDK/signing/بيئة نشر فعلية قد يحتاج موارد منفصلة؛ إذا تعذر يذكر NOT EXECUTED ولا يمنح قبولاً نهائياً.

# 15. تعريف الإنجاز بنسبة 100% (Definition of Done)

المقصود 100% من النطاق المتفق عليه في هذه الوثيقة، وليس ضمان انعدام جميع الثغرات والعيوب المستقبلية. لا تقاس نسبة الإنجاز بعدد الملفات أو الأسطر أو الشاشات فقط.

| بوابة | شرط القبول النهائي |
|---|---|
| الوظائف | جميع FR مرتبطة باختبارات PASS، بلا placeholders في تدفقات المستخدم |
| البيانات | migrations نظيفة، قيود وفهارس صحيحة، اختبارات PostgreSQL ومعاملات وتزامن ناجحة |
| الأمان | جميع اختبارات NFR الأمنية PASS، ولا ثغرة مانعة غير معالجة، ومراجعة الصلاحيات |
| تطبيق Android | APK release صالح وموقع بمفتاح معتمد، مثبت ومختبر في جهاز/محاكي مستهدف |
| التكامل | رحلة Worker/Manager حقيقية end-to-end، بما فيها الأخطاء واستعادة الجلسة |
| الأداء والاستعادة | load test وbackup/restore موثقان ويحققان الأهداف المحددة |
| التشغيل | إعداد نظيف من README، readiness، TLS وإعدادات البيئة المستهدفة، خطة rollback |
| الوثائق | SRS,Architecture,API,DB,Security,Testing,Deployment,User Guide,Acceptance Matrix محدثة |
| التسليم | ZIP/commit tagged v1.0.0، APK، checksums، نتائج الاختبار، سجل القيود المعروفة |

حالة كل متطلب في مصفوفة القبول: NOT STARTED / IMPLEMENTED (غير مثبت) / PASS / FAIL / NOT EXECUTED. النسبة المعلنة = عدد المتطلبات الإلزامية التي تحققت جميع اختبارات قبولها بنجاح ÷ إجمالي المتطلبات الإلزامية × 100. المتطلبات = كل صف FR وكل صف NFR في هذه الوثيقة؛ قواعد BR والعقود والشاشات تمثل شروط قبول مرتبطة وليست متطلبات معدودة مرتين. البوابات جميعها إلزامية أيضاً. أي اختبار غير منفذ أو فشل أو بوابة غير مستوفاة يمنع إطلاق وصف 100% حتى لو كانت الشيفرة مكتوبة.

# 16. التسليمات المطلوبة

1. المستودع الكامل أو `SHELVES-v1.0.0-source.zip` دون .env أو بيانات مستخدمين أو caches/build directories غير ضرورية.
2. APK release موقع وSHA-256، مع ملاحظات التثبيت. لا تضمين مفتاح التوقيع.
3. `docs/` كما في الهيكل وOpenAPI JSON من التطبيق الفعلي.
4. migrations وdev seed اصطناعي منفصل؛ مثال بيانات لإثبات الرحلة، لا كلمات مرور إنتاج افتراضية.
5. `TEST_REPORT.md` يتضمن التاريخ، commit، البيئة، الأوامر، exit codes، عدد passed/failed/skipped/not executed، coverage، وأدلة النتائج.
6. `ACCEPTANCE_MATRIX.md`: Requirement ID | Implementation paths | Test IDs | Result | Evidence.
7. `SECURITY_REPORT.md` و`PERFORMANCE_REPORT.md` و`RESTORE_REPORT.md` نتائج فعلية، لا أرقام مختلقة.
8. `RELEASE_NOTES.md` وقيود معروفة و`SHA256SUMS` للملفات المسلمة.

# 17. المراجع التقنية

مراجع معايير وتقنيات للتنفيذ، لا ادعاء بأن نسخ الحزم أو صفحاتها فُحصت مباشرة عند إعداد هذه الوثيقة:
- FastAPI: https://fastapi.tiangolo.com/
- SQLAlchemy 2.x: https://docs.sqlalchemy.org/en/20/
- Alembic: https://alembic.sqlalchemy.org/
- PostgreSQL: https://www.postgresql.org/docs/
- Flutter: https://docs.flutter.dev/
- OWASP ASVS: https://owasp.org/www-project-application-security-verification-standard/
- OWASP API Security: https://owasp.org/www-project-api-security/
- OWASP MASVS: https://mas.owasp.org/MASVS/
- RFC 7519 (JWT): https://www.rfc-editor.org/rfc/rfc7519
- RFC 8725 (JWT Best Current Practices): https://www.rfc-editor.org/rfc/rfc8725
- OWASP Password Storage Cheat Sheet: https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html

---
**نهاية الوثيقة — SHELVES SRS v1.0.0.**
