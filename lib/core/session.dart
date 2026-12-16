import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'storage.dart';
import 'theme.dart';

/// حالة التطبيق: المتجر، المدير المسجّل وصلاحياته، اللغة
class Session extends ChangeNotifier {
  Session({required this.api, required this.storage}) {
    api.onUnauthorized = () => expire();
    api.onDevLocked = _devLocked;
  }

  final ApiClient api;
  final AppStorage storage;

  static const defaultStore = 'https://fenesiphone.store';
  static const appVersion = '0.0.1';

  bool ready = false;
  Map<String, dynamic>? admin;
  Map<String, dynamic> permissions = {};
  Locale locale = const Locale('ar');
  String font = AppFont.defaultId;
  ThemeMode themeMode = ThemeMode.system;
  String storeUrl = defaultStore;
  String gate = '';
  String deviceId = '';
  String? sessionExpiredMessage;

  bool get signedIn => api.token != null && admin != null;
  String get role => (admin?['role'] ?? 'staff').toString();
  bool can(String perm) => permissions[perm] == true;

  /// الأقسام المقفولة من حساب المطوّر (auth/me ← locks)؛ [] = كل شيء مفعّل
  List<String> locks = [];

  /// حساب المطوّر يرى كل شيء ويتجاهل locks
  bool get developer => admin?['developer'] == true;

  /// حساب الكاشير (role=cashier): نقطة البيع فقط، والصلاحيات من الخادم (login/me ← pos)
  bool get cashier => role == 'cashier';

  /// صلاحيات الكاشير من الخادم: {user, pages[], can{see_cost, void, override, returns, collect, delete}}؛ null لغير الكاشير
  Map<String, dynamic>? pos;

  /// صفحات نقطة البيع المسموحة للكاشير (sell sales customers search …)
  List<String> get posPages => pos?['pages'] is List ? (pos!['pages'] as List).map((e) => e.toString()).toList() : const [];

  /// صلاحية في نقطة البيع: غير الكاشير ← الخادم يقرر (true)، والكاشير ← pos.can فقط
  bool posCan(String key) {
    if (!cashier) return true;
    final c = pos?['can'];
    return c is Map && c[key] == true;
  }

  /// القسم مقفول؟ صفحة نقطة البيع (pos:x) مقفولة أيضاً إذا كانت نقطة البيع كلها (pos) مقفولة
  /// الكاشير: كل شيء مقفول عدا صفحات pos.pages (والمطوّر لا يتجاوز هذا)
  bool locked(String key) {
    if (cashier) {
      if (key.startsWith('pos:') && locks.contains(key)) return true;
      return !(key.startsWith('pos:') && posPages.contains(key.substring(4)));
    }
    if (developer || locks.isEmpty) return false;
    if (locks.contains(key)) return true;
    return key.startsWith('pos:') && locks.contains('pos');
  }

  /// 403 dev_locked من الخادم: نخفي القسم فوراً ثم نعيد قراءة me (بدون تسجيل خروج)
  /// يزيد مع كل رد dev_locked من الخادم (HomeShell يعرض الرسالة ويرجع للرئيسية)
  int devLockHits = 0;

  void _devLocked(String? section) {
    devLockHits++;
    if (section != null && section.isNotEmpty && !locks.contains(section)) {
      locks = [...locks, section];
    }
    notifyListeners();
    refreshMe().catchError((_) {});
  }

  Future<void> load() async {
    storeUrl = await storage.read('store_url') ?? defaultStore;
    gate = await storage.read('gate') ?? '';
    final lang = await storage.read('lang');
    locale = Locale(lang == 'en' ? 'en' : 'ar');
    font = AppFont.of(await storage.read('font')).id;
    themeMode = switch (await storage.read('theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    deviceId = await storage.readSecret('device_id') ?? '';
    if (deviceId.isEmpty) {
      final r = Random.secure();
      deviceId = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
      await storage.writeSecret('device_id', deviceId);
    }
    api.baseUrl = storeUrl;
    api.lang = locale.languageCode;
    api.token = await storage.readSecret('token');
    if (api.token != null) {
      try {
        final me = await api.get('auth/me');
        _setAdmin(me);
      } on ApiException catch (e) {
        if (e.isAuth) {
          await _clear();
        } else {
          // بدون إنترنت: نفتح بالبيانات المحفوظة ونعيد المحاولة لاحقاً
          admin = {'name': await storage.read('admin_name') ?? '', 'role': await storage.read('admin_role') ?? 'staff', 'developer': await storage.read('admin_dev') == '1'};
          permissions = _cachedPerms(await storage.read('admin_role') ?? 'staff');
          locks = (await storage.read('locks') ?? '').split(',').where((e) => e.isNotEmpty).toList();
          pos = _decodePos(await storage.read('pos_json'));
        }
      }
    }
    ready = true;
    notifyListeners();
  }

  Future<void> setLocale(String code) async {
    locale = Locale(code);
    api.lang = code;
    await storage.write('lang', code);
    notifyListeners();
  }

  Future<void> setFont(String id) async {
    font = AppFont.of(id).id;
    await storage.write('font', font);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode = m;
    await storage.write('theme', m.name);
    notifyListeners();
  }

  /// يرجع null عند الدخول، أو {pending, email_hint} عند طلب رمز التحقق
  Future<Map<String, dynamic>?> login({required String url, required String gate, required String login, required String password, String deviceName = 'iPhone'}) async {
    storeUrl = ApiClient.normalizeBase(url);
    this.gate = gate.trim().replaceAll('/', '');
    api.baseUrl = storeUrl;
    api.token = null;
    final res = await api.post('auth/login', {
      'login': login.trim(),
      'password': password,
      if (this.gate.isNotEmpty) 'gate': this.gate,
      'device_id': deviceId,
      'device_name': deviceName,
      'platform': 'ios',
      'app_version': appVersion,
      'trust_token': await storage.readSecret('trust_token') ?? '',
    });
    await storage.write('store_url', storeUrl);
    await storage.write('gate', this.gate);
    if (res['two_factor'] == true) return res;
    await _complete(res);
    return null;
  }

  Future<void> verify(String pending, String code, {String deviceName = 'iPhone'}) async {
    final res = await api.post('auth/verify', {'pending': pending, 'code': code, 'device_id': deviceId, 'device_name': deviceName, 'platform': 'ios', 'app_version': appVersion});
    await _complete(res);
  }

  Future<void> resend(String pending) => api.post('auth/resend', {'pending': pending});

  Future<void> _complete(Map<String, dynamic> res) async {
    api.token = res['token'] as String;
    await storage.writeSecret('token', api.token);
    if (res['trust_token'] is String) await storage.writeSecret('trust_token', res['trust_token'] as String);
    _setAdmin(res);
    sessionExpiredMessage = null;
    notifyListeners();
  }

  void _setAdmin(Map<String, dynamic> res) {
    admin = Map<String, dynamic>.from(res['admin'] as Map);
    permissions = Map<String, dynamic>.from((res['permissions'] ?? {}) as Map);
    locks = res['locks'] is List ? (res['locks'] as List).map((e) => e.toString()).toList() : [];
    storage.write('admin_name', admin?['name']?.toString());
    storage.write('admin_role', admin?['role']?.toString());
    storage.write('admin_dev', developer ? '1' : '0');
    storage.write('locks', locks.join(','));
    pos = res['pos'] is Map ? Map<String, dynamic>.from(res['pos'] as Map) : null;
    storage.write('pos_json', pos == null ? null : jsonEncode(pos));
  }

  Future<void> refreshMe() async {
    final me = await api.get('auth/me');
    _setAdmin(me);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await api.post('auth/logout');
    } catch (_) {}
    await _clear();
    notifyListeners();
  }

  Future<void> expire() async {
    if (api.token == null) return;
    await _clear();
    sessionExpiredMessage = 'انتهت الجلسة. سجّل الدخول من جديد.';
    notifyListeners();
  }

  Future<void> _clear() async {
    api.token = null;
    api.extraHeaders.clear(); // جلسة الكاشير (X-POS-User) تنتهي مع الخروج

    admin = null;
    permissions = {};
    locks = [];
    pos = null;
    await storage.write('pos_json', null);
    await storage.writeSecret('token', null);
  }

  static Map<String, dynamic>? _decodePos(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final v = jsonDecode(raw);
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _cachedPerms(String role) {
    if (role == 'cashier') return {'role': 'cashier', 'pos_only': true};
    final manage = role == 'owner' || role == 'manager';
    return {
      'role': role,
      'orders_view': true,
      'orders_status': true,
      'orders_edit': manage,
      'orders_delete': manage,
      'products_view': true,
      'products_edit': manage,
      'stock_edit': manage,
      'customers_view': true,
      'customers_edit': manage,
      'reviews_view': true,
      'reviews_manage': manage,
      'settings_view': true,
      'settings_edit': manage,
      'payments_edit': manage,
      'store_status_edit': manage,
      'notifications_manage': manage,
      'app_push_send': manage,
      'activity_view': manage,
      'security_manage': role == 'owner',
      'backups': role == 'owner',
      'apns_manage': role == 'owner',
      'system_migrate': role == 'owner',
    };
  }
}
