import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/ui_flags.dart';
import '../../core/api_client.dart';
import '../../core/l10n.dart';
import '../../core/nav.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import 'product_images.dart';

/// الأقسام: شجرة الأقسام، إظهار/إخفاء، ترتيب، إضافة وتعديل (مع حقول جوجل)، حذف. الصور من لوحة الويب.
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> with Loader {
  @override
  Future<Map<String, dynamic>> fetch() => apiOf(context).get('admin/categories');

  List<Map<String, dynamic>> get all => ((data?['categories'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  /// ترتيب الشجرة: كل قسم ثم فروعه، مع العمق
  List<(Map<String, dynamic>, int)> _tree() {
    final list = all;
    final out = <(Map<String, dynamic>, int)>[];
    void walk(dynamic parent, int depth) {
      for (final c in list.where((c) => c['parent_id'] == parent)) {
        out.add((c, depth));
        if (depth < 6) walk(c['id'], depth + 1);
      }
    }

    walk(null, 0);
    // أقسام فروعها لقسم غير موجود
    for (final c in list) {
      if (!out.any((e) => e.$1['id'] == c['id'])) out.add((c, 0));
    }
    return out;
  }

  Future<void> _edit([Map<String, dynamic>? cat, int? parent]) async {
    final ar = context.l.isAr;
    final c = {
      for (final k in ['name_ar', 'name_en', 'slug', 'description', 'meta_title', 'meta_description']) k: TextEditingController(text: (cat?[k] ?? '').toString()),
    };
    var parentId = cat?['parent_id'] ?? parent;
    // صورة القسم: media_id من مكتبة الصور (رفع من الجوال أو اختيار)، أو remove_image
    int? mediaId;
    var removeImage = false;
    var uploading = false;
    String? preview = cat?['image']?.toString();
    Map<String, dynamic> errors = {};
    final api = apiOf(context);
    final tree = _tree();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          String? err(String k) => errors[k] is List ? (errors[k] as List).first.toString() : null;
          Widget tf(String k, String label, {int lines = 1, bool ltr = false, int? max}) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              controller: c[k],
              maxLines: lines,
              maxLength: max,
              textDirection: ltr ? TextDirection.ltr : null,
              decoration: InputDecoration(labelText: label, errorText: err(k)),
            ),
          );
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(cat == null ? (ar ? 'قسم جديد' : 'New category') : (ar ? 'تعديل القسم' : 'Edit category'), style: Theme.of(ctx).textTheme.titleLarge),
                  const SizedBox(height: 14),
                  tf('name_ar', ar ? 'الاسم بالعربي' : 'Arabic name'),
                  InkWell(
                    key: const Key('cat_image'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: uploading
                        ? null
                        : () async {
                            final hasImage = (preview ?? '').isNotEmpty;
                            final source = await chooseImageSource(ctx, cameraLabel: 'تصوير', multi: false, canRemove: hasImage);
                            if (source == null || !ctx.mounted) return;
                            if (source == 'remove') {
                              set(() {
                                mediaId = null;
                                preview = null;
                                removeImage = true;
                              });
                              return;
                            }
                            final got = await obtainMedia(ctx, source, multi: false, max: 1, alt: c['name_ar']!.text.trim(), onStart: (_) => set(() => uploading = true));
                            if (!ctx.mounted) return;
                            set(() {
                              uploading = false;
                              if (got.isNotEmpty) {
                                mediaId = (got.first['id'] as num?)?.toInt();
                                preview = (got.first['thumb'] ?? got.first['url'])?.toString();
                                removeImage = false;
                              }
                            });
                          },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          uploading
                              ? const SizedBox(width: 56, height: 56, child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                              : (preview ?? '').isNotEmpty
                              ? NetImage(preview, size: 56, radius: 12)
                              : Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(color: Brand.teal.withValues(alpha: .08), borderRadius: BorderRadius.circular(12)),
                                  child: const Icon(Icons.add_photo_alternate_rounded, color: Brand.teal),
                                ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              (preview ?? '').isNotEmpty ? (ar ? 'صورة القسم (اضغط للتغيير)' : 'Category image (tap to change)') : (ar ? 'إضافة صورة للقسم' : 'Add category image'),
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // الاسم الإنجليزي و«داخل قسم» والرابط مخفية مثل لوحة الويب (القيم تُرسل كما حُمّلت)
                  if (UiFlags.categoryExtra) tf('name_en', ar ? 'الاسم بالإنجليزي' : 'English name', ltr: true),
                  if (UiFlags.categoryExtra)
                    DropdownButtonFormField<dynamic>(
                      isExpanded: true,
                      initialValue: parentId,
                      decoration: InputDecoration(labelText: ar ? 'القسم الرئيسي' : 'Parent', errorText: err('parent_id')),
                      items: [
                        DropdownMenuItem(value: null, child: Text(ar ? '— قسم رئيسي —' : '— Top level —')),
                        for (final (x, depth) in tree)
                          if (x['id'] != cat?['id'])
                            DropdownMenuItem(
                              value: x['id'],
                              child: Text('${'   ' * depth}${x['name_ar']}', overflow: TextOverflow.ellipsis),
                            ),
                      ],
                      onChanged: (v) => set(() => parentId = v),
                    ),
                  if (UiFlags.categoryExtra) ...[const SizedBox(height: 12), tf('slug', ar ? 'الرابط (إنجليزي، اختياري)' : 'Slug (optional)', ltr: true)],
                  // SEO مخفي بطلب المالك (القيم المحفوظة تُرسل كما هي)
                  if (UiFlags.seo)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(ar ? 'تحسين الظهور في جوجل' : 'Google (SEO)', style: const TextStyle(fontWeight: FontWeight.w700)),
                      children: [
                        tf('description', ar ? 'النص التعريفي للقسم' : 'About text', lines: 4),
                        tf('meta_title', ar ? 'عنوان جوجل' : 'Meta title', max: 70),
                        tf('meta_description', ar ? 'وصف جوجل' : 'Meta description', lines: 2, max: 170),
                      ],
                    ),
                  const SizedBox(height: 8),
                  BusyButton(
                    label: context.tr('save'),
                    icon: Icons.check_rounded,
                    onPressed: () async {
                      final body = {for (final e in c.entries) e.key: e.value.text.trim(), 'parent_id': parentId, 'media_id': ?mediaId, if (removeImage && mediaId == null) 'remove_image': true};
                      try {
                        final r = cat == null ? await api.post('admin/categories', body) : await api.post('admin/categories/${cat['id']}', body);
                        toast(r['message']?.toString() ?? '');
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } on ApiException catch (e) {
                        set(() => errors = e.fields ?? {});
                        toast(e.message, error: true);
                      }
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (ok == true) reload();
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.l.isAr;
    final can = context.watch<Session>().can('products_edit');
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('categories'))),
      floatingActionButton: can ? FloatingActionButton(onPressed: () => _edit(), child: const Icon(Icons.add_rounded)) : null,
      body: body((d) {
        final tree = _tree();
        if (tree.isEmpty) {
          return ListView(
            children: [EmptyView(icon: Icons.category_outlined, text: context.tr('empty'))],
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.only(top: 4, bottom: 100),
          itemCount: tree.length,
          itemBuilder: (_, i) {
            final (c, depth) = tree[i];
            final active = c['is_active'] == true;
            return FadeSlideIn(
              key: ValueKey('cat${c['id']}'),
              index: i < 14 ? i : 0,
              offset: 10,
              child: Card(
                margin: EdgeInsetsDirectional.fromSTEB(16 + depth * 18.0, 0, 16, 8),
                child: ListTile(
                  leading: depth == 0
                      ? NetImage(c['image']?.toString(), size: 42)
                      : Icon(Icons.subdirectory_arrow_left_rounded, color: cs.outline, textDirection: ar ? TextDirection.ltr : TextDirection.rtl),
                  title: Text(c['name_ar'].toString(), style: TextStyle(color: active ? null : cs.outline)),
                  subtitle: Text('${c['products']} ${ar ? 'منتج' : 'products'}${active ? '' : (ar ? ' · مخفي' : ' · hidden')}'),
                  onTap: can ? () => _edit(c) : null,
                  trailing: !can
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch.adaptive(
                              value: active,
                              onChanged: (v) async {
                                final r = await run(apiOf(context).patch('admin/categories/${c['id']}/active', {'is_active': v}));
                                if (r != null) reload();
                              },
                            ),
                            PopupMenuButton<String>(
                              onSelected: (v) async {
                                if (v == 'up' || v == 'down') {
                                  final r = await run(apiOf(context).post('admin/categories/${c['id']}/move', {'dir': v}), toastOk: false);
                                  if (r != null) reload();
                                } else if (v == 'sub') {
                                  _edit(null, (c['id'] as num).toInt());
                                } else if (v == 'delete') {
                                  final msg = ar ? 'حذف قسم «${c['name_ar']}»؟ المنتجات تبقى بدون قسم، والفروع تنتقل للقسم الأعلى.' : 'Delete "${c['name_ar']}"? Products stay without a category.';
                                  if (await confirm(context, msg, danger: true) && context.mounted) {
                                    final r = await run(apiOf(context).delete('admin/categories/${c['id']}'));
                                    if (r != null) reload();
                                  }
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'up',
                                  child: ListTile(leading: const Icon(Icons.arrow_upward_rounded), title: Text(ar ? 'تحريك للأعلى' : 'Move up')),
                                ),
                                PopupMenuItem(
                                  value: 'down',
                                  child: ListTile(leading: const Icon(Icons.arrow_downward_rounded), title: Text(ar ? 'تحريك للأسفل' : 'Move down')),
                                ),
                                PopupMenuItem(
                                  value: 'sub',
                                  child: ListTile(leading: const Icon(Icons.add_rounded), title: Text(ar ? 'قسم فرعي' : 'Subcategory')),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: ListTile(
                                    leading: const Icon(Icons.delete_outline, color: Brand.red),
                                    title: Text(ar ? 'حذف' : 'Delete'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                ),
              ),
            );
          },
        );
      }),
    );
  }
}
