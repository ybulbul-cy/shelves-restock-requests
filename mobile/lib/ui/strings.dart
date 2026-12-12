import '../core/api_client.dart';
import '../data/models.dart';

/// Arabic UI text. Technical terms stay out of the UI (SRS §9).
class S {
  static const appName = 'رفوف';
  static const retry = 'إعادة المحاولة';
  static const refresh = 'تحديث';
  static const cancel = 'إلغاء';
  static const confirm = 'تأكيد';
  static const save = 'حفظ';
  static const close = 'إغلاق';
  static const loading = 'جارٍ التحميل…';
  static const empty = 'لا توجد بيانات';
  static const search = 'بحث';
  static const username = 'اسم المستخدم';
  static const password = 'كلمة المرور';
  static const showPassword = 'إظهار كلمة المرور';
  static const hidePassword = 'إخفاء كلمة المرور';
  static const signIn = 'تسجيل الدخول';
  static const signOut = 'تسجيل الخروج';
  static const signOutConfirm = 'هل تريد تسجيل الخروج؟ ستُفرَّغ السلة الحالية.';
  static const profile = 'الملف الشخصي';
  static const changePassword = 'تغيير كلمة المرور';
  static const currentPassword = 'كلمة المرور الحالية';
  static const newPassword = 'كلمة المرور الجديدة';
  static const confirmPassword = 'تأكيد كلمة المرور الجديدة';
  static const mustChange = 'يجب تغيير كلمة المرور المؤقتة قبل المتابعة.';
  static const passwordRule = 'من 12 إلى 64 حرفاً، ولا تزيد عن 72 بايت.';
  static const passwordsDiffer = 'كلمتا المرور غير متطابقتين';
  static const sessionExpired = 'انتهت الجلسة. سجّل الدخول من جديد.';
  static const passwordChanged = 'تم تغيير كلمة المرور. سجّل الدخول بكلمة المرور الجديدة.';
  static const logoutNotConfirmed =
      'تم الخروج من هذا الجهاز، لكن تعذّر تأكيد إبطال الجلسة على الخادم.';
  static const restoreFailed = 'تعذّر الاتصال بالخادم للتحقق من الجلسة.';
  static const role = 'الدور';
  static const worker = 'عامل';
  static const manager = 'مدير';

  static const shelves = 'الرفوف';
  static const myRequests = 'طلباتي';
  static const reviewRequest = 'مراجعة الطلب';
  static const items = 'البنود';
  static const totalQuantity = 'إجمالي الكمية';
  static const note = 'ملاحظة (اختياري)';
  static const send = 'إرسال الطلب';
  static const sending = 'جارٍ الإرسال…';
  static const remove = 'إزالة';
  static const switchShelfTitle = 'تغيير الرف';
  static const switchShelfBody = 'في السلة أصناف من رف آخر. هل تريد إفراغ السلة والانتقال؟';
  static const requestSent = 'تم إرسال الطلب';
  static const requestNumber = 'رقم الطلب';
  static const openDetails = 'عرض التفاصيل';
  static const backHome = 'العودة للرئيسية';
  static const submitUnknown =
      'لم يصل تأكيد من الخادم. السلة محفوظة، وإعادة المحاولة ترسل الطلب نفسه دون تكرار.';
  static const cartLost = 'ملاحظة: السلة تُحفظ أثناء الجلسة فقط وتضيع عند إغلاق التطبيق.';
  static const history = 'سجل الحالة';
  static const created = 'تاريخ الإنشاء';
  static const updated = 'آخر تحديث';
  static const shelf = 'الرف';
  static const workerName = 'العامل';
  static const allStatuses = 'كل الحالات';

  static const dashboard = 'لوحة المدير';
  static const allRequests = 'كل الطلبات';
  static const products = 'الأصناف';
  static const workers = 'العمال';
  static const startProcessing = 'بدء المعالجة';
  static const complete = 'إكمال الطلب';
  static const cancelRequest = 'إلغاء الطلب';
  static const completeConfirm = 'تأكيد إكمال التزويد؟ لا يمكن التراجع عن هذه الحالة.';
  static const cancelReason = 'سبب الإلغاء (إلزامي)';
  static const staleReload = 'تغيّر الطلب من جهة أخرى. تمت إعادة تحميله، راجعه ثم أعد المحاولة.';
  static const active = 'نشط';
  static const archived = 'مؤرشف';
  static const disabled = 'معطّل';
  static const archive = 'أرشفة';
  static const restoreItem = 'إعادة تفعيل';
  static const enable = 'تفعيل';
  static const disable = 'تعطيل';
  static const resetPassword = 'إعادة تعيين كلمة المرور';
  static const temporaryPassword = 'كلمة مرور مؤقتة';
  static const displayName = 'الاسم الظاهر';
  static const sku = 'رمز الصنف';
  static const name = 'الاسم';
  static const unit = 'الوحدة';
  static const code = 'رمز الرف';
  static const location = 'الموقع (اختياري)';
  static const addLink = 'ربط صنف';
  static const currentQty = 'الرصيد الحالي';
  static const critical = 'حد الحرج';
  static const low = 'حد الانخفاض';
  static const saved = 'تم الحفظ';
  static const required = 'حقل مطلوب';
  static const invalidNumber = 'أدخل عدداً صحيحاً';
  static const fromDate = 'من تاريخ';
  static const toDate = 'إلى تاريخ';
  static const clearFilters = 'مسح التصفية';

  static String status(RequestStatus s) => switch (s) {
        RequestStatus.pending => 'قيد الانتظار',
        RequestStatus.processing => 'قيد المعالجة',
        RequestStatus.completed => 'مكتمل',
        RequestStatus.cancelled => 'ملغى',
      };

  static String stock(StockStatus s) => switch (s) {
        StockStatus.critical => 'حرج',
        StockStatus.low => 'منخفض',
        StockStatus.available => 'متوفر',
      };

  static String roleName(Role r) => r == Role.manager ? manager : worker;

  static String itemsCount(int n) => '$n بند';

  static String error(Object e) {
    if (e is! ApiException) return 'حدث خطأ غير متوقع.';
    return switch (e.kind) {
      ApiErrorKind.network => 'تعذّر الاتصال بالخادم. تحقق من الشبكة ثم أعد المحاولة.',
      ApiErrorKind.invalidCredentials => 'اسم المستخدم أو كلمة المرور غير صحيحة.',
      ApiErrorKind.unauthorized => sessionExpired,
      ApiErrorKind.passwordChangeRequired => mustChange,
      ApiErrorKind.forbidden => 'ليست لديك صلاحية لهذا الإجراء.',
      ApiErrorKind.notFound => 'العنصر غير موجود.',
      ApiErrorKind.conflict => _conflict(e),
      ApiErrorKind.validation => _validation(e),
      ApiErrorKind.tooManyAttempts => e.retryAfter == null
          ? 'محاولات كثيرة. حاول لاحقاً.'
          : 'محاولات كثيرة. حاول بعد ${(e.retryAfter!.inSeconds / 60).ceil()} دقيقة.',
      ApiErrorKind.server => 'خطأ في الخادم. حاول لاحقاً.',
      ApiErrorKind.unknown => 'حدث خطأ غير متوقع.',
    };
  }

  static String _conflict(ApiException e) {
    final d = e.details.isEmpty ? null : e.details.first;
    if (d?['reason'] == 'duplicate') return 'القيمة مستخدمة مسبقاً (${_field(d?['field'])}).';
    if (d?['reason'] == 'stale') return staleReload;
    if (d?['field'] == 'status') return 'هذا الانتقال غير مسموح للحالة الحالية.';
    if (d?['reason'] == 'payload_mismatch') return 'تغيّر محتوى الطلب. أعد الإرسال.';
    return 'تعارض في البيانات. حدّث الصفحة.';
  }

  static String _validation(ApiException e) {
    if (e.status == 413) return 'حجم الطلب أكبر من المسموح.';
    final d = e.details.isEmpty ? null : e.details.first;
    final reason = d?['reason'];
    final field = _field(d?['field']);
    return switch (reason) {
      'incorrect' => 'كلمة المرور الحالية غير صحيحة.',
      'same_as_current' => 'كلمة المرور الجديدة مطابقة للحالية.',
      'invalid_length' || 'too_long' => 'طول $field غير مقبول.',
      'required_for_cancel' => 'سبب الإلغاء مطلوب.',
      'must_exceed_critical' => 'حد الانخفاض يجب أن يكون أكبر من حد الحرج.',
      'inactive' || 'inactive_or_missing' => 'عنصر غير نشط أو غير موجود. حدّث الصفحة.',
      'duplicate_item' => 'الصنف مكرر في الطلب.',
      'control_characters' => 'يحتوي $field على رموز غير مسموحة.',
      _ => 'قيمة غير صالحة${field.isEmpty ? '' : ' في $field'}.',
    };
  }

  static String _field(Object? f) => switch (f) {
        'username' => username,
        'display_name' => displayName,
        'new_password' => newPassword,
        'current_password' => currentPassword,
        'temporary_password' => temporaryPassword,
        'sku' => sku,
        'code' => code,
        'name' => name,
        'unit' => unit,
        'note' => 'الملاحظة',
        'product_id' => 'الصنف',
        _ => '',
      };

  static String date(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }
}
