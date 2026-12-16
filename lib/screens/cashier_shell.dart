import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/locks.dart';
import '../core/nav.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/amazon_nav.dart';
import '../widgets/common.dart';
import 'pos/pos_customers_screen.dart';
import 'pos/pos_settings_screen.dart';
import 'pos/sales_screen.dart';
import 'pos/sell_screen.dart';
import 'settings/appearance_screen.dart';

/// واجهة حساب الكاشير (role=cashier): نقطة البيع فقط حسب صلاحيات الخادم (login/me ← pos.pages).
/// لا رئيسية ولا مزامنة ولا إشعارات (الخادم يرد 403 cashier_only عليها)؛ الصفحات غير المسموحة لا تظهر.
class CashierShell extends StatefulWidget {
  const CashierShell({super.key});

  @override
  State<CashierShell> createState() => _CashierShellState();
}

class _CashierShellState extends State<CashierShell> with WidgetsBindingObserver {
  /// صفحات نقطة البيع التي لها تبويب (بالترتيب)
  static const pages = ['sell', 'sales', 'customers'];

  String tab = 'sell';
  late final Session session;
  int _hits = 0;

  @override
  void initState() {
    super.initState();
    session = context.read<Session>();
    _hits = session.devLockHits;
    session.addListener(_onSession);
    onPullRefresh = _refreshMe;
    WidgetsBinding.instance.addObserver(this);
  }

  void _refreshMe() => session.refreshMe().catchError((_) {});

  /// رد cashier_forbidden/cashier_only من الخادم ← الرسالة والرجوع للشاشة الأولى
  void _onSession() {
    if (!mounted || !session.signedIn) return;
    if (session.devLockHits != _hits) {
      _hits = session.devLockHits;
      toast(Locks.message, error: true);
      navigatorKey.currentState?.popUntil((r) => r.isFirst);
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshMe();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session.removeListener(_onSession);
    if (onPullRefresh == _refreshMe) onPullRefresh = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final s = context.watch<Session>();
    final shown = [
      for (final p in pages)
        if (!s.locked('pos:$p')) p,
      'more',
    ];
    final current = shown.contains(tab) ? tab : shown.first;
    final items = {
      'sell': NavItem(icon: Icons.point_of_sale_outlined, selectedIcon: Icons.point_of_sale_rounded, label: 'بيع'),
      'sales': NavItem(icon: Icons.receipt_long_outlined, selectedIcon: Icons.receipt_long_rounded, label: 'الفواتير'),
      'customers': NavItem(icon: Icons.people_alt_outlined, selectedIcon: Icons.people_alt_rounded, label: 'العملاء'),
      'more': NavItem(icon: Icons.menu_rounded, selectedIcon: Icons.menu_open_rounded, label: l.t('more')),
    };
    return Scaffold(
      body: IndexedStack(
        index: shown.indexOf(current),
        children: [
          for (final p in shown)
            switch (p) {
              'sell' => SectionGuard(section: 'pos:sell', child: const SellScreen()),
              'sales' => SectionGuard(section: 'pos:sales', child: const SalesScreen()),
              'customers' => SectionGuard(section: 'pos:customers', child: const PosCustomersScreen()),
              _ => const CashierMoreScreen(),
            },
        ],
      ),
      bottomNavigationBar: AmazonNavBar(index: shown.indexOf(current), onTap: (i) => setState(() => tab = shown[i]), items: [for (final p in shown) items[p]!]),
    );
  }
}

/// «المزيد» للكاشير: الحساب، البحث (إذا مسموح)، المظهر، اللغة، الخروج — بدون أي قسم إداري
class CashierMoreScreen extends StatelessWidget {
  const CashierMoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final s = context.watch<Session>();
    final cs = Theme.of(context).colorScheme;
    final name = (s.admin?['name'] ?? '').toString();
    final posUser = s.pos?['user'] is Map ? s.pos!['user'] as Map : const {};
    final roleLabel = (posUser['role_label'] ?? l.t('role_cashier')).toString();
    return Scaffold(
      appBar: AppBar(title: Text(l.t('more'))),
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 30),
        children: [
          Container(
            key: const Key('cashier_card'),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(gradient: Brand.header, borderRadius: BorderRadius.circular(22)),
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(gradient: Brand.accent, borderRadius: BorderRadius.circular(18)),
                  child: Text(
                    name.isEmpty ? '?' : name.characters.first,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Brand.navy),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(color: Brand.navy, fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text('$roleLabel · ${s.storeUrl.replaceFirst('https://', '')}', style: const TextStyle(color: Color(0xFF0F5E66), fontSize: 12.5)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!s.locked('pos:search'))
            ListTile(
              key: const Key('cashier_search'),
              leading: const IconBox(Icons.search_rounded, color: Brand.teal, size: 36),
              title: const Text('البحث الشامل'),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: () => pushSection(context, 'pos:search', const PosSearchScreen()),
            ),
          ListTile(
            leading: const IconBox(Icons.palette_rounded, color: Brand.orange, size: 36),
            title: Text(l.t('appearance')),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: () => push(context, const AppearanceScreen()),
          ),
          ListTile(
            leading: const IconBox(Icons.language_rounded, color: Brand.link, size: 36),
            title: Text(l.t('language')),
            trailing: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'ar', label: Text('عربي')),
                ButtonSegment(value: 'en', label: Text('EN')),
              ],
              selected: {s.locale.languageCode},
              onSelectionChanged: (v) => s.setLocale(v.first),
            ),
          ),
          ListTile(
            key: const Key('cashier_logout'),
            leading: const IconBox(Icons.logout_rounded, color: Brand.red, size: 36),
            title: Text(l.t('sign_out'), style: const TextStyle(color: Brand.red)),
            onTap: () async {
              if (await confirm(context, l.t('sign_out_q'), danger: true)) s.logout();
            },
          ),
          Center(
            child: Text('${l.t('app_name')} v${Session.appVersion}', style: TextStyle(color: cs.outline, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
