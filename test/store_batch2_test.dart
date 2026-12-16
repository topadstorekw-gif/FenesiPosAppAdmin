import 'dart:typed_data';

import 'package:control_app_admin/screens/catalog/brands_screen.dart';
import 'package:control_app_admin/screens/catalog/categories_screen.dart';
import 'package:control_app_admin/screens/catalog/product_images.dart';
import 'package:control_app_admin/screens/pos/expenses_screen.dart';
import 'package:control_app_admin/screens/pos/pos_settings_screen.dart';
import 'package:control_app_admin/screens/pos/reports_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const base = '/api/mobile/admin/systempos';

/// تحديثات متجر FenesiPos (الدفعة الثانية): تقرير حسب الكاشير، مصروف على الكاشير، حساب دخول الكاشير، إخفاء حقول القسم
void main() {
  Future<void> phone(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('التقارير: تبويب «حسب الكاشير» + تفاصيل الكاشير (المنتجات والمصاريف)', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.server
      ..on('GET', '$base/reports/capital', (_) => {'equity': {}})
      ..on('GET', '$base/reports/cashiers', (req) {
        if (req.url.queryParameters['key'] == 'u3') {
          return {
            'cashier': {'key': 'u3', 'name': 'سارة', 'count': 4, 'qty': 6, 'sales': 120, 'cost': 80, 'profit': 40, 'expenses': 5, 'net': 35},
            'products': [
              {'id': 7, 'name': 'شاحن سريع', 'qty': 6, 'sales': 120, 'cost': 80, 'profit': 40},
            ],
            'expenses': [
              {'id': 11, 'number': 'EX-11', 'title': 'تاكسي', 'amount': 5, 'spent_on': '2026-12-10'},
            ],
            'totals': {},
          };
        }
        return {
          'cashiers': [
            {'key': 'u3', 'name': 'سارة', 'count': 4, 'qty': 6, 'sales': 120, 'cost': 80, 'profit': 40, 'expenses': 5, 'net': 35, 'no_cost': 0},
            {'key': 'a1', 'name': 'المالك', 'count': 1, 'qty': 1, 'sales': 10, 'cost': 6, 'profit': 4, 'expenses': 0, 'net': 4, 'no_cost': 0},
          ],
          'totals': {'count': 5, 'sales': 130, 'cost': 86, 'profit': 44, 'expenses': 5, 'general_expenses': 9, 'net': 30},
        };
      });
    await t.pumpWidget(env.wrap(const ReportsScreen()));
    await t.pumpAndSettle();
    await tap(t, find.text('حسب الكاشير'));
    expect(find.byKey(const Key('range_from')), findsOneWidget);
    expect(env.server.calls('GET', '$base/reports/cashiers').single.url.queryParameters['from'], endsWith('-01'));
    expect(find.byKey(const Key('rc_u3')), findsOneWidget);
    expect(find.byKey(const Key('rc_a1')), findsOneWidget);
    expect(find.text('30.000 د.ك'), findsOneWidget); // الصافي الكلي
    await tap(t, find.byKey(const Key('rc_u3')));
    expect(env.server.calls('GET', '$base/reports/cashiers').last.url.queryParameters['key'], 'u3');
    expect(find.text('شاحن سريع'), findsOneWidget);
    expect(find.byKey(const Key('rce_11')), findsOneWidget);
  });

  testWidgets('المصاريف: «على الكاشير» يُرسل pos_user_id', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.server
      ..on(
        'GET',
        '$base/expenses',
        (_) => {
          'expenses': [],
          'sum': 0,
          'due': {'total': 0, 'overdue': 0},
          'page': 1,
          'pages': 1,
        },
      )
      ..on(
        'GET',
        '$base/expense-categories',
        (_) => {
          'categories': [],
          'cashiers': [
            {'id': 3, 'name': 'سارة'},
          ],
        },
      )
      ..on('GET', '$base/accounts', (_) => {'accounts': []})
      ..on('POST', '$base/expenses', (_) => {'message': 'تم', 'id': 1});
    await t.pumpWidget(env.wrap(const ExpensesScreen()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('add_expense')));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'البند (إيجار، رواتب، كهرباء…)'), 'تاكسي');
    await t.enterText(find.widgetWithText(TextField, 'المبلغ'), '5');
    await tap(t, find.byKey(const Key('exp_cashier')));
    await t.tap(find.text('سارة').last);
    await t.pumpAndSettle();
    await tap(t, find.byKey(const Key('exp_save')));
    final b = env.server.bodyOf(env.server.calls('POST', '$base/expenses').single);
    expect(b['pos_user_id'], 3);
    expect(b['title'], 'تاكسي');
  });

  testWidgets('الكاشيرية: حساب دخول خاص (اسم مستخدم وكلمة مرور) للمالك', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.server
      ..on(
        'GET',
        '$base/cashiers',
        (_) => {
          'cashiers': [
            {'id': 4, 'name': 'سارة', 'role': 'cashier', 'is_active': true, 'admin_id': null, 'login': null},
          ],
          'roles': {'cashier': 'كاشير (بيع فقط)'},
          'pin': {'required': true},
          'login_url': 'https://example.test/panel',
        },
      )
      ..on('POST', '$base/cashiers', (_) => {'message': 'تم', 'id': 4});
    await t.pumpWidget(env.wrap(const CashiersScreen()));
    await t.pumpAndSettle();
    await t.tap(find.text('سارة'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('cashier_username')), findsNothing);
    await tap(t, find.byKey(const Key('cashier_login')));
    await t.enterText(find.byKey(const Key('cashier_username')), 'sara');
    await t.enterText(find.byKey(const Key('cashier_password')), 'pass-1234');
    expect(find.text('https://example.test/panel'), findsOneWidget);
    await tap(t, find.byKey(const Key('cashier_save')));
    final b = env.server.bodyOf(env.server.calls('POST', '$base/cashiers').single);
    expect(b['login_enabled'], true);
    expect(b['login_username'], 'sara');
    expect(b['login_password'], 'pass-1234');
    expect(b.containsKey('pin'), false);
  });

  testWidgets('الكاشيرية: الموظف لا يشوف حساب الدخول ولا يُرسل حقوله', (t) async {
    await phone(t);
    final env = TestEnv(role: 'staff');
    env.server
      ..on(
        'GET',
        '$base/cashiers',
        (_) => {
          'cashiers': [
            {
              'id': 4,
              'name': 'سارة',
              'role': 'cashier',
              'is_active': true,
              'admin_id': 20,
              'login': {'username': 'sara', 'enabled': true},
            },
          ],
          'roles': {'cashier': 'كاشير (بيع فقط)'},
          'pin': {'required': true},
        },
      )
      ..on('POST', '$base/cashiers', (_) => {'message': 'تم', 'id': 4});
    await t.pumpWidget(env.wrap(const CashiersScreen()));
    await t.pumpAndSettle();
    expect(find.textContaining('حساب دخول: sara'), findsOneWidget);
    await t.tap(find.text('سارة'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('cashier_login')), findsNothing);
    await tap(t, find.byKey(const Key('cashier_save')));
    final b = env.server.bodyOf(env.server.calls('POST', '$base/cashiers').single);
    expect(b.containsKey('login_enabled'), false);
    expect(b['admin_id'], 20);
  });

  testWidgets('الأقسام: الاسم الإنجليزي و«داخل قسم» والرابط مخفية وتُرسل كما هي', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.server
      ..on(
        'GET',
        '/api/mobile/admin/categories',
        (_) => {
          'categories': [
            {'id': 5, 'name_ar': 'شواحن', 'name_en': 'Chargers', 'slug': 'chargers', 'parent_id': 2, 'is_active': true},
          ],
        },
      )
      ..on('POST', '/api/mobile/admin/categories/5', (_) => {'message': 'تم'})
      ..on('PUT', '/api/mobile/admin/categories/5', (_) => {'message': 'تم'});
    await t.pumpWidget(env.wrap(const CategoriesScreen()));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('شواحن').first);
    await t.pumpAndSettle();
    expect(find.text('الاسم بالإنجليزي'), findsNothing);
    expect(find.text('الرابط (إنجليزي، اختياري)'), findsNothing);
    await tap(t, find.text('حفظ').last);
    final calls = [...env.server.calls('POST', '/api/mobile/admin/categories/5'), ...env.server.calls('PUT', '/api/mobile/admin/categories/5')];
    final b = env.server.bodyOf(calls.single);
    expect(b['name_en'], 'Chargers');
    expect(b['slug'], 'chargers');
    expect(b['parent_id'], 2);
  });

  testWidgets('الأقسام: رفع صورة القسم ← media_id، وحذفها ← remove_image', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    mediaDevicePicker = (_) async => [
      (Uint8List.fromList([1, 2]), 'c.jpg'),
    ];
    MediaPrefs.lastFolder = null;
    addTearDown(() => mediaDevicePicker = null);
    env.server
      ..on(
        'GET',
        '/api/mobile/admin/categories',
        (_) => {
          'categories': [
            {'id': 5, 'name_ar': 'شواحن', 'image': 'https://example.test/c.jpg', 'is_active': true},
          ],
        },
      )
      ..on(
        'GET',
        '/api/mobile/admin/media',
        (_) => {
          'folders': [],
          'files': [],
          'all_folders': [
            {'id': 7, 'parent_id': null, 'name': 'أقسام'},
          ],
        },
      )
      ..on(
        'POST',
        '/api/mobile/admin/media',
        (_) => {
          'file': {'id': 88, 'url': 'https://example.test/n.jpg'},
        },
      )
      ..on('POST', '/api/mobile/admin/categories', (_) => {'message': 'تم'})
      ..on('POST', '/api/mobile/admin/categories/5', (_) => {'message': 'تم'});
    await t.pumpWidget(env.wrap(const CategoriesScreen()));
    await t.pumpAndSettle();
    // قسم جديد: صورة من الجوال ← المجلد ← رفع
    await t.tap(find.byType(FloatingActionButton));
    await t.pumpAndSettle();
    expect(find.text('إضافة صورة للقسم'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'الاسم بالعربي'), 'سماعات');
    await tap(t, find.byKey(const Key('cat_image')));
    await tap(t, find.byKey(const Key('img_gallery')));
    await tap(t, find.byKey(const Key('folder_7')));
    await tap(t, find.byKey(const Key('folder_pick')));
    expect(find.text('صورة القسم (اضغط للتغيير)'), findsOneWidget);
    await tap(t, find.text('حفظ').last);
    final b = env.server.bodyOf(env.server.calls('POST', '/api/mobile/admin/categories').single);
    expect(b['name_ar'], 'سماعات');
    expect(b['media_id'], 88);
    // قسم موجود: حذف الصورة
    await t.tap(find.textContaining('شواحن').first);
    await t.pumpAndSettle();
    await tap(t, find.byKey(const Key('cat_image')));
    await tap(t, find.byKey(const Key('img_delete')));
    await tap(t, find.text('حفظ').last);
    final e = env.server.bodyOf(env.server.calls('POST', '/api/mobile/admin/categories/5').single);
    expect(e['remove_image'], true);
    expect(e.containsKey('media_id'), false);
  });

  testWidgets('العلامات: الاسم الإنجليزي مخفي — الجديدة تأخذ الاسم العربي، والقديمة يبقى اسمها', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.server
      ..on(
        'GET',
        '/api/mobile/admin/brands',
        (_) => {
          'brands': [
            {'id': 3, 'name': 'UGREEN', 'name_ar': 'يوجرين', 'is_active': true, 'products': 1},
          ],
        },
      )
      ..on('POST', '/api/mobile/admin/brands', (_) => {'message': 'تم'})
      ..on('POST', '/api/mobile/admin/brands/3', (_) => {'message': 'تم'});
    await t.pumpWidget(env.wrap(const BrandsScreen()));
    await t.pumpAndSettle();
    await t.tap(find.byType(FloatingActionButton));
    await t.pumpAndSettle();
    expect(find.text('الاسم بالإنجليزي'), findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'الاسم بالعربي'), 'أنكر');
    await tap(t, find.text('حفظ').last);
    expect(env.server.bodyOf(env.server.calls('POST', '/api/mobile/admin/brands').single)['name'], 'أنكر');
    await t.tap(find.textContaining('يوجرين').first);
    await t.pumpAndSettle();
    await tap(t, find.text('حفظ').last);
    expect(env.server.bodyOf(env.server.calls('POST', '/api/mobile/admin/brands/3').single)['name'], 'UGREEN');
  });
}
