import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'nav.dart';
import 'session.dart';

/// قفل الأقسام من حساب «المطوّر» (GET auth/me ← locks، والمطوّر admin.developer يرى كل شيء).
/// المفاتيح نفس القائمة الجانبية في لوحة الويب (DevLocks في الخادم)، وصفحات نقطة البيع pos:<صفحة>.
/// القسم المقفول يختفي من التطبيق، والخادم يرد 403 code=dev_locked على واجهاته الخاصة.
class Locks {
  static const message = 'هذه الخاصية غير مفعّلة في نسختك.';

  /// مفتاح القفل لكل شاشة في «المزيد» (مفتاح الترجمة ← مفتاح القسم)؛ غير الموجود هنا لا يُقفل
  static const moreTiles = {
    'pos': 'pos',
    'pos_sell': 'pos:sell',
    'pos_sales': 'pos:sales',
    'pos_customers': 'pos:customers',
    'reviews': 'reviews',
    'activity': 'tracking',
    'coupons': 'coupons',
    'customer_push': 'apppush',
    'bio_page': 'bio',
    'categories': 'categories',
    'brands': 'brands',
    'home_slider': 'storefront',
    'pages_footer': 'pages',
    'store_status': 'settings',
    'store_settings': 'settings',
    'shipping': 'settings',
    'delivery_hours': 'settings',
    'security': 'settings',
    'payments': 'payments',
    'mail': 'notifications',
    'whatsapp_settings': 'notifications',
    'backups': 'backups',
    'system': 'changelog',
  };

  /// مربعات نقطة البيع (صفحة المحل واختصارات الرئيسية) ← مفتاح الصفحة
  static const posTiles = {
    'sell': 'pos:sell',
    'sales': 'pos:sales',
    'customers': 'pos:customers',
    'expenses': 'pos:expenses',
    'used': 'pos:used',
    'purchases': 'pos:purchases',
    'suppliers': 'pos:suppliers',
    'serials': 'pos:serials',
    'stock': 'pos:movements',
    'settings': 'pos:settings',
    'cashiers': 'pos:settings',
    'reports': 'pos:reports',
  };
}

/// يفتح شاشة تابعة لقسم: المقفول ← رسالة بدون فتح
Future<T?> pushSection<T>(BuildContext context, String section, Widget page) {
  if (context.read<Session>().locked(section)) {
    toast(Locks.message, error: true);
    return Future.value();
  }
  return push<T>(context, SectionGuard(section: section, child: page));
}

/// غلاف للشاشة: لو انقفل قسمها وهي مفتوحة ← الرسالة والرجوع للرئيسية
class SectionGuard extends StatefulWidget {
  const SectionGuard({super.key, required this.section, required this.child});

  final String section;
  final Widget child;

  @override
  State<SectionGuard> createState() => _SectionGuardState();
}

class _SectionGuardState extends State<SectionGuard> {
  bool _left = false;

  @override
  Widget build(BuildContext context) {
    final locked = context.select<Session, bool>((s) => s.locked(widget.section));
    if (!locked) return widget.child;
    if (!_left) {
      _left = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        toast(Locks.message, error: true);
        final nav = navigatorKey.currentState ?? Navigator.maybeOf(context);
        nav?.popUntil((r) => r.isFirst);
      });
    }
    return const Scaffold(body: SizedBox.shrink());
  }
}
