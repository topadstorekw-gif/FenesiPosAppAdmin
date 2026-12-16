import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

/// «المطوّر» (حساب المطوّر فقط): تشغيل/إيقاف أقسام اللوحة والتطبيق.
/// GET admin/developer ← {sections, pos_pages, locked}، PUT admin/developer {locked: القائمة كاملة} ([] = فتح الكل).
/// المفعّل = ظاهر، والمقفول = مخفي عند المالك والمديرين والموظفين.
class DeveloperScreen extends StatefulWidget {
  const DeveloperScreen({super.key});

  @override
  State<DeveloperScreen> createState() => _DeveloperScreenState();
}

class _DeveloperScreenState extends State<DeveloperScreen> with Loader {
  bool saving = false;

  @override
  Future<Map<String, dynamic>> fetch() => apiOf(context).get('admin/developer');

  Set<String> get _locked => ((data?['locked'] ?? []) as List).map((e) => e.toString()).toSet();

  Future<void> _toggle(String key, bool on) async {
    final next = _locked;
    on ? next.remove(key) : next.add(key);
    final session = context.read<Session>();
    setState(() => saving = true);
    final r = await run(apiOf(context).put('admin/developer', {'locked': next.toList()}));
    if (!mounted) return;
    setState(() {
      saving = false;
      if (r != null) data = r;
    });
    if (r != null) session.refreshMe().catchError((_) {});
  }

  List<Widget> _items(List list, {bool off = false}) => [
    for (final s in list.cast<Map>())
      SwitchListTile.adaptive(
        key: Key('dev_${s['key']}'),
        title: Text(s['label'].toString()),
        subtitle: Text(_locked.contains(s['key']) ? 'مخفي' : 'ظاهر', style: TextStyle(color: _locked.contains(s['key']) ? Brand.red : Brand.green, fontSize: 12.5)),
        value: !_locked.contains(s['key']),
        onChanged: saving || off ? null : (v) => _toggle(s['key'].toString(), v),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المطوّر')),
      body: body((d) {
        final posOff = _locked.contains('pos');
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 30),
          children: [
            const SectionCard(child: Text('المفعّل يظهر للمالك والمديرين والموظفين، والمقفول يختفي من اللوحة والتطبيق. حساب المطوّر يشوف كل شيء دائماً.')),
            SectionCard(
              title: 'أقسام اللوحة',
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(children: _items((d['sections'] ?? []) as List)),
            ),
            SectionCard(
              title: posOff ? 'صفحات نقطة البيع (نقطة البيع كلها مقفولة)' : 'صفحات نقطة البيع',
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(children: _items((d['pos_pages'] ?? []) as List, off: posOff)),
            ),
          ],
        );
      }),
    );
  }
}
