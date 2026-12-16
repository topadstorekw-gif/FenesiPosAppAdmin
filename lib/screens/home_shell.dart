import 'dart:async';

export '../core/sync.dart';

import 'package:material_ui/material_ui.dart';

import '../core/sync.dart';

import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/locks.dart';
import '../core/l10n.dart';
import '../core/nav.dart';
import '../core/push.dart';
import '../core/session.dart';
import 'customers_screen.dart';
import 'dashboard_screen.dart';
import 'more_screen.dart';
import 'orders_screen.dart';
import 'pos/sales_screen.dart';
import 'products_screen.dart';
import '../widgets/amazon_nav.dart';
import '../widgets/common.dart' show onPullRefresh;
import 'reviews_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  /// التبويبات بالترتيب (رقم التبويب في PushTarget و onOpenTab)؛ الطلبات/المنتجات/العملاء تختفي إذا قُفل قسمها
  static const tabs = ['home', 'orders', 'products', 'customers', 'more'];

  int tab = 0;
  late final SyncState sync;
  late final Session session;
  Timer? timer;
  int _hits = 0;

  @override
  void initState() {
    super.initState();
    sync = context.read<SyncState>();
    session = context.read<Session>();
    _hits = session.devLockHits;
    session.addListener(_onSession);
    onPullRefresh = _refreshMe;
    WidgetsBinding.instance.addObserver(this);
    sync.sync();
    timer = Timer.periodic(const Duration(seconds: 45), (_) => sync.sync());
    sync.addListener(_badge);
    _initPush();
  }

  Future<void> _initPush() async {
    final push = context.read<PushService>();
    final api = context.read<Session>().api;
    try {
      await push.loadFromMe(await api.get('auth/me'));
    } on ApiException {
      //
    }
    await push.refreshPermission();
    if (push.permission == 'notDetermined') await push.requestPermission();
    await push.syncToken();
    await push.attach(_openFromPush);
  }

  void _badge() => context.read<PushService>().setBadge(sync.newOrders);

  void _refreshMe() => session.refreshMe().catchError((_) {});

  bool _tabLocked(int i) => session.locked(tabs[i]);

  /// قسم انقفل: التبويب المقفول ← الرئيسية، ورد dev_locked من الخادم ← الرسالة والرجوع للرئيسية
  void _onSession() {
    if (!mounted || !session.signedIn) return;
    if (session.devLockHits != _hits) {
      _hits = session.devLockHits;
      toast(Locks.message, error: true);
      navigatorKey.currentState?.popUntil((r) => r.isFirst);
    }
    if (_tabLocked(tab)) setState(() => tab = 0);
  }

  void _openTab(int i) => setState(() => tab = _tabLocked(i) ? 0 : i);

  /// فتح القسم المرتبط بالإشعار
  void _openFromPush(Map<String, dynamic> d) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    final t = PushTarget.of(d);
    sync.bump();
    // قسم الإشعار مقفول ← الرئيسية فقط
    final section = PushTarget.section(t.kind);
    if (section != null && session.locked(section)) {
      setState(() => tab = 0);
      return;
    }
    _openTab(t.tab);
    final page = switch (t.kind) {
      'order' => OrderDetailScreen(orderId: t.id!),
      'product' => ProductDetailScreen(productId: t.id!),
      'reviews' => const ReviewsScreen(),
      'sale' => SaleDetailScreen(id: t.id!),
      _ => null,
    };
    if (page != null) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => SectionGuard(section: section!, child: page),
        ),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      sync.sync();
      _refreshMe();
      context.read<PushService>().refreshPermission();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    sync.removeListener(_badge);
    session.removeListener(_onSession);
    if (onPullRefresh == _refreshMe) onPullRefresh = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final me = context.watch<Session>();
    final reviewsOn = !me.locked('reviews');
    return Consumer<SyncState>(
      builder: (context, s, _) {
        final items = [
          NavItem(icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: l.t('dashboard')),
          NavItem(icon: Icons.receipt_long_outlined, selectedIcon: Icons.receipt_long_rounded, label: l.t('orders'), badge: s.newOrders),
          NavItem(icon: Icons.inventory_2_outlined, selectedIcon: Icons.inventory_2_rounded, label: l.t('products')),
          NavItem(icon: Icons.person_outline_rounded, selectedIcon: Icons.person_rounded, label: l.t('customers')),
          NavItem(icon: Icons.menu_rounded, selectedIcon: Icons.menu_open_rounded, label: l.t('more'), badge: reviewsOn ? s.pendingReviews : 0),
        ];
        final shown = [
          for (var i = 0; i < tabs.length; i++)
            if (!_tabLocked(i)) i,
        ];
        final current = _tabLocked(tab) ? 0 : tab;
        return Scaffold(
          body: IndexedStack(
            index: current,
            children: [
              DashboardScreen(onOpenTab: _openTab),
              // التبويب المقفول لا يُبنى (لا يحمّل بياناته)
              _tabLocked(1) ? const SizedBox.shrink() : const OrdersScreen(),
              _tabLocked(2) ? const SizedBox.shrink() : const ProductsScreen(),
              _tabLocked(3) ? const SizedBox.shrink() : const CustomersScreen(),
              const MoreScreen(),
            ],
          ),
          bottomNavigationBar: AmazonNavBar(index: shown.indexOf(current), onTap: (i) => _openTab(shown[i]), items: [for (final i in shown) items[i]]),
        );
      },
    );
  }
}

/// وجهة الإشعار: التبويب والصفحة التي تُفتح عند الضغط عليه
class PushTarget {
  const PushTarget(this.tab, this.kind, [this.id]);

  final int tab;
  final String? kind; // order | product | reviews | sale | null
  final int? id;

  /// قسم القفل لنوع الوجهة
  static String? section(String? kind) => switch (kind) {
    'order' => 'orders',
    'product' => 'products',
    'reviews' => 'reviews',
    'sale' => 'pos:sales',
    _ => null,
  };

  static PushTarget of(Map<String, dynamic> d) {
    int? id(String k) => int.tryParse(d[k]?.toString() ?? '');
    switch (d['type']?.toString() ?? '') {
      case 'order_new' || 'order_status' || 'order_updated':
        final o = id('order_id');
        return PushTarget(1, o == null ? null : 'order', o);
      case 'low_stock':
        final p = id('product_id');
        return PushTarget(2, p == null ? null : 'product', p);
      // بيعة/تنبيه من المحل ← صفحة الفاتورة
      case 'pos_sale' || 'pos_alert':
        final sid = id('sale_id');
        return PushTarget(0, sid == null ? null : 'sale', sid);
      case 'review_new':
        return const PushTarget(4, 'reviews');
      default:
        return const PushTarget(0, null);
    }
  }
}
