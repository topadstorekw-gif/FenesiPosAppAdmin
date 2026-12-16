import 'dart:convert';

import 'package:control_app_admin/core/api_client.dart';
import 'package:control_app_admin/screens/cashier_shell.dart';
import 'package:control_app_admin/screens/more_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

http.Response http403(Map<String, dynamic> error) => http.Response.bytes(utf8.encode(jsonEncode({'error': error})), 403, headers: {'content-type': 'application/json'});

Map<String, dynamic> cashierMe({bool supervisor = false, List<String> pages = const ['sell', 'sales', 'customers', 'search']}) => {
  'admin': {'id': 7, 'name': 'سارة', 'role': 'cashier', 'developer': false},
  'permissions': {'role': 'cashier', 'pos_only': true, 'orders_view': false},
  'locks': <String>[],
  'pos': {
    'user': {'id': 3, 'name': 'سارة', 'role': supervisor ? 'supervisor' : 'cashier', 'role_label': supervisor ? 'مشرف' : 'كاشير'},
    'pages': pages,
    'can': {'see_cost': false, 'void': supervisor, 'override': supervisor, 'returns': true, 'collect': true, 'delete': false},
  },
};

/// حساب الكاشير: صلاحيات الخادم (pos) ← نقطة البيع فقط
void main() {
  test('auth/me يقرأ pos ويحفظه، والكاشير مقفول عليه كل شيء عدا صفحاته', () async {
    final env = TestEnv(role: 'cashier');
    env.server.on('GET', '/api/mobile/auth/me', (_) => cashierMe());
    await env.session.refreshMe();
    final s = env.session;
    expect(s.cashier, true);
    expect(s.posPages, ['sell', 'sales', 'customers', 'search']);
    for (final k in ['pos:sell', 'pos:sales', 'pos:customers', 'pos:search']) {
      expect(s.locked(k), false, reason: k);
    }
    for (final k in ['orders', 'products', 'customers', 'reviews', 'pos', 'pos:reports', 'pos:expenses', 'pos:purchases', 'settings']) {
      expect(s.locked(k), true, reason: k);
    }
    expect(s.posCan('void'), false);
    expect(s.posCan('returns'), true);
    expect(s.posCan('delete'), false);
    expect(jsonDecode((await env.storage.read('pos_json'))!)['pages'], contains('sell'));
  });

  test('المشرف يقدر يلغي، والمالك ما يتأثر', () async {
    final env = TestEnv(role: 'cashier');
    env.server.on('GET', '/api/mobile/auth/me', (_) => cashierMe(supervisor: true));
    await env.session.refreshMe();
    expect(env.session.posCan('void'), true);

    final owner = TestEnv(role: 'owner');
    expect(owner.session.cashier, false);
    expect(owner.session.posCan('void'), true);
    expect(owner.session.locked('pos:reports'), false);
    expect(owner.session.locked('orders'), false);
  });

  test('403 cashier_forbidden ← رسالة القسم المقفول بدون تسجيل خروج', () async {
    final env = TestEnv(role: 'cashier');
    env.server
      ..on('GET', '/api/mobile/auth/me', (_) => cashierMe())
      ..on('GET', '/api/mobile/admin/systempos/reports/today', (_) => http403({'message': 'غير مسموح', 'code': 'cashier_forbidden'}));
    await expectLater(env.api.get('admin/systempos/reports/today'), throwsA(isA<ApiException>()));
    expect(env.session.devLockHits, 1);
    expect(env.session.signedIn, true);
  });

  testWidgets('مزيد الكاشير: البحث والمظهر والخروج فقط', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final env = TestEnv(role: 'cashier');
    env.session.pos = cashierMe()['pos'] as Map<String, dynamic>;
    await t.pumpWidget(env.wrap(const CashierMoreScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('cashier_card')), findsOneWidget);
    expect(find.textContaining('كاشير ·'), findsOneWidget);
    expect(find.byKey(const Key('cashier_search')), findsOneWidget);
    expect(find.byKey(const Key('cashier_logout')), findsOneWidget);
    expect(find.text('التقييمات'), findsNothing);
    expect(find.text('الأقسام'), findsNothing);

    env.session
      ..pos = cashierMe(pages: ['sell', 'sales'])['pos'] as Map<String, dynamic>
      ..notifyListeners();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('cashier_search')), findsNothing);
  });

  testWidgets('المزيد للمالك: السلايدر والصفحات والفوتر مخفية (انحذفت من لوحة الويب)', (t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final env = TestEnv(role: 'owner');
    await t.pumpWidget(env.wrap(const MoreScreen()));
    await t.pumpAndSettle();
    expect(find.text('الأقسام'), findsOneWidget);
    expect(find.text('سلايدر الرئيسية'), findsNothing);
    expect(find.text('الصفحات والفوتر'), findsNothing);
  });
}
