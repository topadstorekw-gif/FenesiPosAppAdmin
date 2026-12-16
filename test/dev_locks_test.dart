import 'dart:convert';

import 'package:control_app_admin/core/api_client.dart';
import 'package:control_app_admin/core/locks.dart';
import 'package:control_app_admin/screens/home_shell.dart';
import 'package:control_app_admin/screens/more_screen.dart';
import 'package:control_app_admin/screens/pos/pos_core.dart';
import 'package:control_app_admin/screens/pos/pos_hub_screen.dart';
import 'package:control_app_admin/screens/reviews_screen.dart';
import 'package:control_app_admin/screens/settings/developer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

http.Response http403(Map<String, dynamic> error) => http.Response.bytes(utf8.encode(jsonEncode({'error': error})), 403, headers: {'content-type': 'application/json'});

/// قفل الأقسام من حساب المطوّر + رموز الدول الخليجية (تحديثات متجر FenesiPos)
void main() {
  Future<void> phone(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  group('Session.locked', () {
    test('القائمة الفاضية = كل شيء مفعّل، وصفحات نقطة البيع تتقفل مع pos', () {
      final env = TestEnv();
      expect(env.session.locked('reviews'), false);
      env.session.locks = ['reviews', 'pos'];
      expect(env.session.locked('reviews'), true);
      expect(env.session.locked('orders'), false);
      expect(env.session.locked('pos:sales'), true);
      env.session.locks = ['pos:purchases'];
      expect(env.session.locked('pos:purchases'), true);
      expect(env.session.locked('pos:sales'), false);
      expect(env.session.locked('pos'), false);
    });

    test('حساب المطوّر يشوف كل شيء', () {
      final env = TestEnv();
      env.session
        ..admin = {'id': 1, 'name': 'Dev', 'role': 'owner', 'developer': true}
        ..locks = ['reviews', 'pos'];
      expect(env.session.locked('reviews'), false);
      expect(env.session.locked('pos:sell'), false);
    });

    test('auth/me يقرأ locks، و403 dev_locked يخفي القسم بدون تسجيل خروج', () async {
      final env = TestEnv();
      var locks = <String>[];
      env.server
        ..on(
          'GET',
          '/api/mobile/auth/me',
          (_) => {
            'admin': {'id': 1, 'name': 'Admin', 'role': 'owner', 'developer': false},
            'permissions': perms('owner'),
            'locks': locks,
          },
        )
        ..on('GET', '/api/mobile/admin/coupons', (_) => http403({'message': 'هذه الخاصية غير مفعّلة في نسختك.', 'code': 'dev_locked', 'section': 'coupons'}));
      await env.session.refreshMe();
      expect(env.session.locks, isEmpty);
      locks = ['coupons'];
      await expectLater(env.api.get('admin/coupons'), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'dev_locked')));
      expect(env.session.locked('coupons'), true);
      expect(env.session.signedIn, true);
      expect(env.session.devLockHits, 1);
      await Future<void>.delayed(Duration.zero);
      expect(env.server.calls('GET', '/api/mobile/auth/me'), hasLength(2));
    });
  });

  test('الإشعار لقسم مقفول: مفتاح القسم لكل وجهة', () {
    expect(PushTarget.section('order'), 'orders');
    expect(PushTarget.section('product'), 'products');
    expect(PushTarget.section('reviews'), 'reviews');
    expect(PushTarget.section('sale'), 'pos:sales');
    expect(PushTarget.section(null), isNull);
  });

  testWidgets('المزيد: القسم المقفول يختفي، SEO مخفي دائماً، وشاشة المطوّر للمطوّر فقط', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.session.locks = ['reviews', 'coupons', 'pos'];
    await t.pumpWidget(env.wrap(const MoreScreen()));
    await t.pumpAndSettle();
    expect(find.text('التقييمات'), findsNothing);
    expect(find.text('الكوبونات والعروض'), findsNothing);
    expect(find.text('SEO وتسوق جوجل'), findsNothing);
    // قسم «التسويق» مخفي بطلب المالك
    expect(find.text('التسويق'), findsNothing);
    // عنوان «المتجر والمحتوى» انشال وأزراره صارت تحت «الإدارة»
    expect(find.text('المتجر والمحتوى'), findsNothing);
    expect(find.text('المطوّر: أقسام اللوحة'), findsNothing);
    expect(find.text('الأقسام'), findsOneWidget);

    env.session
      ..admin = {'id': 1, 'name': 'Dev', 'role': 'owner', 'developer': true}
      ..notifyListeners();
    await t.pumpAndSettle();
    expect(find.textContaining('المطوّر ·'), findsOneWidget);
    await t.scrollUntilVisible(find.text('المطوّر: أقسام اللوحة'), 200);
    expect(find.text('المطوّر: أقسام اللوحة'), findsOneWidget);
  });

  testWidgets('شاشة مفتوحة وانقفل قسمها ← الرسالة والرجوع للرئيسية', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.server.on('GET', '/api/mobile/admin/reviews', (_) => {'reviews': [], 'page': 1, 'pages': 1});
    await t.pumpWidget(
      env.wrap(
        Builder(
          builder: (c) => Scaffold(
            body: TextButton(onPressed: () => pushSection(c, 'reviews', const ReviewsScreen()), child: const Text('open')),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byType(ReviewsScreen), findsOneWidget);
    env.session
      ..locks = ['reviews']
      ..notifyListeners();
    await t.pumpAndSettle();
    expect(find.byType(ReviewsScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
    expect(find.text(Locks.message), findsOneWidget);
    // المقفول ما يفتح أصلاً
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byType(ReviewsScreen), findsNothing);
  });

  testWidgets('اختصارات المحل: بترتيب اللوحة، والصفحة المقفولة تختفي', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.session.locks = ['pos:purchases'];
    await t.pumpWidget(env.wrap(const Scaffold(body: SingleChildScrollView(child: PosShortcuts()))));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sc_purchases')), findsNothing);
    expect(find.byKey(const Key('sc_sales')), findsOneWidget);
    final order = PosShortcuts.items.map((e) => e.$1).toList();
    expect(order.indexOf('expenses') < order.indexOf('used'), true);
    expect(order.indexOf('used') < order.indexOf('purchases'), true);
    expect(order.last, 'reports');
    // نقطة البيع كلها مقفولة ← البطاقة تختفي
    env.session
      ..locks = ['pos']
      ..notifyListeners();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('pos_shortcuts')), findsNothing);
  });

  testWidgets('شاشة المطوّر: إيقاف قسم يرسل القائمة كاملة', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.session.admin = {'id': 1, 'name': 'Dev', 'role': 'owner', 'developer': true};
    var locked = <String>['bio'];
    Map<String, dynamic> payload() => {
      'sections': [
        {'key': 'reviews', 'label': 'التقييمات'},
        {'key': 'bio', 'label': 'صفحة Bio'},
      ],
      'pos_pages': [
        {'key': 'pos:sell', 'label': 'البيع'},
      ],
      'locked': locked,
    };
    env.server
      ..on('GET', '/api/mobile/admin/developer', (_) => payload())
      ..on('PUT', '/api/mobile/admin/developer', (r) {
        locked = (env.server.bodyOf(r)['locked'] as List).cast<String>();
        return {'message': 'تم حفظ أقسام اللوحة.', ...payload()};
      })
      ..on(
        'GET',
        '/api/mobile/auth/me',
        (_) => {
          'admin': {'id': 1, 'name': 'Dev', 'role': 'owner', 'developer': true},
          'permissions': perms('owner'),
          'locks': locked,
        },
      );
    await t.pumpWidget(env.wrap(const DeveloperScreen()));
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(find.byKey(const Key('dev_bio'))).value, false);
    await t.tap(find.byKey(const Key('dev_reviews')));
    await t.pumpAndSettle();
    final body = env.server.bodyOf(env.server.calls('PUT', '/api/mobile/admin/developer').single);
    expect((body['locked'] as List).toSet(), {'bio', 'reviews'});
    expect(t.widget<SwitchListTile>(find.byKey(const Key('dev_reviews'))).value, false);
  });

  testWidgets('صفحة المحل: المقفول يختفي والباقي بترتيب اللوحة', (t) async {
    await phone(t);
    final env = TestEnv(role: 'owner');
    env.session.locks = ['pos:expenses'];
    env.server.on(
      'GET',
      '/api/mobile/admin/systempos/boot',
      (_) => {
        'ready': true,
        'can': {'see_cost': true, 'purchases': true, 'suppliers': true},
      },
    );
    await t.pumpWidget(env.wrap(const PosHubScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('hub_expenses')), findsNothing);
    expect(find.byKey(const Key('hub_sales')), findsOneWidget);
    final used = t.getTopLeft(find.byKey(const Key('hub_used')));
    final purchases = t.getTopLeft(find.byKey(const Key('hub_purchases')));
    expect(used.dy < purchases.dy || (used.dy == purchases.dy && used.dx != purchases.dx), true);
  });

  test('رموز الدول: الخليج فقط بالترتيب، والأرقام القديمة من دول ثانية ما تتخرب', () {
    expect(countryCodes.map((c) => c.$1).toList(), ['965', '966', '971', '973', '974', '968']);
    expect(splitPhone('201001234567'), ('20', '1001234567'));
    expect(phoneValue('20', '1001234567'), '201001234567');
    expect(splitPhone('96599990000'), ('965', '99990000'));
    expect(splitPhone('966500000000'), ('966', '500000000'));
  });
}
