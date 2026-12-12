import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shelves/data/models.dart';
import 'package:shelves/ui/strings.dart';

import '../support/fake_backend.dart';
import '../support/fake_server.dart';
import 'app_test.dart' show pumpApp;

FakeServer managerServer() => FakeServer()..user = userJson(id: 'u-m', role: 'MANAGER', name: 'المدير');

Call lastCall(FakeServer s, String method, String path) =>
    s.adapter.calls.lastWhere((c) => c.method == method && c.path == path);

Future<void> openMenu(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('products: duplicate SKU message, create, archive with confirmation', (tester) async {
    final s = await pumpApp(tester, server: managerServer(), signedIn: true);
    await openMenu(tester, S.products);
    expect(find.text('قهوة'), findsOneWidget);

    await tester.tap(find.byTooltip('صنف جديد'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pump();
    expect(find.text(S.required), findsNWidgets(3));

    await tester.enterText(find.widgetWithText(TextFormField, S.sku), 'SKU-1');
    await tester.enterText(find.widgetWithText(TextFormField, S.name), 'حليب');
    await tester.enterText(find.widgetWithText(TextFormField, S.unit), 'لتر');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(find.text('القيمة مستخدمة مسبقاً (${S.sku}).'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, S.sku), 'SKU-77');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(find.text('حليب'), findsOneWidget);

    await tester.tap(find.byTooltip(S.archive).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, S.archive));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'PATCH', 'products/p-1').body, {'is_active': false});

    await tester.tap(find.widgetWithText(ChoiceChip, S.archived));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'GET', 'products').query['is_active'], 'false');

    await tester.tap(find.text('قهوة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, S.name), 'قهوة عربية');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'PATCH', 'products/p-9').body, {'name': 'قهوة عربية'});
  });

  testWidgets('shelves: create, manage links, threshold rule, edit link', (tester) async {
    final s = await pumpApp(tester, server: managerServer(), signedIn: true);
    await openMenu(tester, S.shelves);
    await tester.tap(find.byTooltip('رف جديد'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, S.code), 'C-77');
    await tester.enterText(find.widgetWithText(TextFormField, S.name), 'رف الألبان');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'POST', 'shelves').body, {'code': 'C-77', 'name': 'رف الألبان'});
    expect(find.text('رف الألبان'), findsOneWidget);

    await tester.tap(find.byTooltip('تعديل رف المشروبات'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, S.location), 'ممر 4');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'PATCH', 'shelves/s-1').body, {'location': 'ممر 4'});

    await tester.tap(find.text('رف المشروبات'));
    await tester.pumpAndSettle();
    expect(find.text('النقص حتى حد الانخفاض: 5'), findsOneWidget);
    expect(find.text('النقص حتى حد الانخفاض: 7'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, S.stock(StockStatus.critical)));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'GET', 'shelves/s-1/products').query['stock_status'], 'CRITICAL');

    await tester.tap(find.text(S.addLink));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pump();
    expect(find.text(S.required), findsOneWidget);
    await tester.tap(find.text('اختر الصنف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قهوة (SKU-9)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, S.currentQty), '6');
    await tester.enterText(find.widgetWithText(TextFormField, S.critical), '5');
    await tester.enterText(find.widgetWithText(TextFormField, S.low), '5');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pump();
    expect(find.text('يجب أن يكون أكبر من حد الحرج'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, S.low), '9');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'POST', 'shelves/s-1/products').body, {
      'product_id': 'p-9',
      'current_quantity': 6,
      'critical_threshold': 5,
      'low_threshold': 9,
    });

    await tester.tap(find.widgetWithText(ChoiceChip, 'الكل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ماء'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, S.currentQty), '12');
    await tester.tap(find.byType(Switch));
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'PATCH', 'shelves/s-1/products/l-1').body, {'current_quantity': 12, 'is_active': false});
  });

  testWidgets('workers: validation, create, reset with confirmation, disable', (tester) async {
    final s = await pumpApp(tester, server: managerServer(), signedIn: true);
    await openMenu(tester, S.workers);
    expect(find.text('عامل ثان'), findsOneWidget);

    await tester.tap(find.byTooltip('عامل جديد'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, S.username), 'a b');
    await tester.enterText(find.widgetWithText(TextFormField, S.displayName), 'سعاد');
    await tester.enterText(find.widgetWithText(TextFormField, S.temporaryPassword), 'short');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pump();
    expect(find.text('اسم مستخدم غير صالح'), findsOneWidget);
    expect(find.text(S.passwordRule), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, S.username), 'w7q.k3z');
    await tester.enterText(find.widgetWithText(TextFormField, S.temporaryPassword), 'Temp-9f2c-81aa-x');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'POST', 'users').body, {
      'username': 'w7q.k3z',
      'display_name': 'سعاد',
      'temporary_password': 'Temp-9f2c-81aa-x',
    });
    expect(find.text('سعاد'), findsOneWidget);

    await tester.tap(find.byTooltip('إجراءات').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.resetPassword).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, S.temporaryPassword), 'Reset-77ab-91cd-z');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(s.count('POST', 'users/u-w2/reset-password'), 0, reason: 'waits for confirmation');
    await tester.tap(find.text(S.confirm));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'POST', 'users/u-w2/reset-password').body, {'temporary_password': 'Reset-77ab-91cd-z'});

    await tester.tap(find.byTooltip('إجراءات').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.disable).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, S.disable));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'PATCH', 'users/u-w2').body, {'is_active': false});

    await tester.tap(find.text('عامل ثان'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, S.displayName), 'عامل الوردية');
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'PATCH', 'users/u-w2').body, {'display_name': 'عامل الوردية'});
  });

  testWidgets('all requests: status, number, shelf and worker filters', (tester) async {
    final s = await pumpApp(tester, server: managerServer(), signedIn: true);
    await tester.tap(find.byKey(const Key('count-pending')));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'GET', 'requests').query['status'], 'PENDING');

    await tester.tap(find.text(S.allStatuses));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'GET', 'requests').query.containsKey('status'), isFalse);

    await tester.enterText(find.byType(TextField).first, 'SH-00000042');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(lastCall(s, 'GET', 'requests').query['q'], 'SH-00000042');

    await tester.tap(find.text(S.shelf));
    await tester.pumpAndSettle();
    await tester.tap(find.text('رف المنظفات (B-02)'));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'GET', 'requests').query['shelf_id'], 's-2');

    await tester.ensureVisible(find.text(S.workerName));
    await tester.pumpAndSettle();
    await tester.tap(find.text(S.workerName));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عامل ثان (w9k2x)'));
    await tester.pumpAndSettle();
    expect(lastCall(s, 'GET', 'requests').query['worker_id'], 'u-w2');
    expect(find.textContaining('${S.workerName}: عامل ثان'), findsOneWidget);
  });
}
