import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../notifications/metrix_service.dart';
import '../update/app_build.dart';
import '../notifications/notification_tray.dart';
import '../plan/plan_access.dart';
import '../theme/starred_tasks_preference.dart';
import '../refresh/app_refresh.dart';

/// درخواست‌های غیر GET که بعدشان صفحه تازه نمی‌شود: گفتگو، خوانده‌شدنِ
/// اعلان، تنظیماتِ داشبورد و گزارش‌های پس‌زمینه
const _noRefreshPaths = [
  '/chat/',
  'mark-read',
  'mark-all-read',
  'prefs-set',
  'report-version',
  'ping',
];

class ApiClient {
  // پیش‌فرض: سرورِ اصلی. فقط برایِ پیش‌نمایشِ وب رویِ همین سیستم
  // (--dart-define=API_BASE=http://127.0.0.1:8090 + پروکسیِ محلی) عوض می‌شود
  static const String baseUrl = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://bpm.itmalek.com',
  );
  static const _storage = FlutterSecureStorage();

  // ════════════════════════════════════════════════════════
  // توکن در حافظه نگه داشته می‌شود (کلید حل باگ race condition)
  // ════════════════════════════════════════════════════════
  static String? _cachedToken;

  // ════════════════════════════════════════════════════════
  // شناسه کاربر جاری — سراسری، یک‌بار موقع لاگین ذخیره می‌شود
  // ════════════════════════════════════════════════════════
  static int? currentUserId;

  /// 🔧 کپیِ کاملِ آخرین کاربرِ لاگین‌شده، به‌صورتِ همزمان (sync) در دسترس —
  /// برایِ ویجت‌هایی مثلِ دکمه‌ی شناورِ «افزودنِ کار» که در صفحاتِ مختلف
  /// (بدونِ آن‌که user به‌عنوانِ پارامتر بهشان پاس داده شده باشد) هم باید
  /// نقش/شناسه‌ی کاربر را بدانند
  static Map<String, dynamic>? currentUser;

  /// پاسخِ 403 با کد PLAN_RESTRICTED؛ UI (شِل) نمایشِ شیتِ ارتقا را تنظیم می‌کند
  static void Function(String? message)? onPlanRestricted;

  /// پاسخِ 403 با کد PLAN_EXPIRED (سازمان قفل شده)؛ شِل دیالوگِ خرید را نشان می‌دهد
  static void Function(String? message)? onPlanExpired;

  /// پاسخ با کدِ APP_OUTDATED (نسخه‌ی اپ بسته شده — api/app-outdated.php)؛
  /// main.dart پنجره‌ی «دانلود نسخهٔ جدید» را نشان می‌دهد
  static void Function(String? message, String? url)? onAppOutdated;

  static bool _isOutdated(dynamic data) =>
      data is Map && data['code'] == 'APP_OUTDATED';

  // ════════════════════════════════════════════════════════
  // اگر سرور توکن را نامعتبر/منقضی اعلام کند (۴۰۱/۴۰۳)، این callback
  // صدا زده می‌شود تا برنامه کاربر را به صفحه‌ی ورود برگرداند — به‌جای
  // این‌که صفحات مختلف بی‌صدا خالی/خراب بمانند (مثلاً بعد از ورود
  // خودکار با «مرا به خاطر بسپار» وقتی توکن ذخیره‌شده دیگر معتبر نیست).
  // ════════════════════════════════════════════════════════
  static void Function()? onSessionExpired;

  /// یک بار در شروع اپ صدا زده می‌شود تا توکن از حافظه امن خوانده شود
  static Future<void> init() async {
    try {
      _cachedToken = await _storage.read(key: 'access_token');
    } catch (e) {
      _cachedToken = null;
    }
    // 🔧 شماره‌ی بیلدِ اپ در همه‌ی درخواست‌ها فرستاده می‌شود (X-App-Build) تا
    // سرور بتواند نسخه‌های قدیمی را تشخیص دهد و در صورت نیاز ببندد.
    // روی وب فرستاده نمی‌شود (هدرِ سفارشیِ تازه، پیش‌درخواستِ CORS را رد می‌کند).
    if (!kIsWeb) {
      try {
        _appBuild = (await AppBuild.current()).toString();
      } catch (_) {
        _appBuild = null;
      }
    }
  }

  /// شماره‌ی بیلدِ اپ (فقط موبایل/دسکتاپ)؛ در init خوانده می‌شود
  static String? _appBuild;

  // پاسخ را امن به Map تبدیل می‌کند (چه String باشد چه Map)
  static Map<String, dynamic> parseResponse(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
        return {'success': false, 'message': 'پاسخ نامعتبر'};
      } catch (_) {
        return {'success': false, 'message': 'پاسخ نامعتبر'};
      }
    }
    return {'success': false, 'message': 'پاسخ نامعتبر'};
  }

  // 🔧 رفعِ باگِ تکرارشده در چند صفحه: چون Dio به‌صورتِ پیش‌فرض رویِ هر
  // status code غیرِ ۲xx (۴۰۰/۴۰۳/۴۰۹/۵۰۰...) Exception پرتاب می‌کند،
  // پیامِ واقعیِ سرور (که در بدنه‌ی JSON پاسخ است) اگر در catch مستقیم
  // یک پیامِ ثابتِ عمومی نمایش داده شود، هرگز دیده نمی‌شود — حتی وقتی
  // سرور دقیقاً توضیح داده چرا رد کرده (مثلاً «موعد این کار گذشته است»).
  // این تابع پیامِ واقعی را (اگر موجود باشد) استخراج می‌کند.
  static String errorMessage(Object e, String fallback) {
    if (e is DioException && e.response?.data is Map) {
      final msg = (e.response!.data as Map)['message'];
      if (msg != null && msg.toString().trim().isNotEmpty) {
        return msg.toString();
      }
    }
    return fallback;
  }

  // ════════════════════════════════════════════════════════
  // یک نمونه Dio ثابت (نه getter که هر بار بسازد)
  // ════════════════════════════════════════════════════════
  static final Dio _dio = _createDio();

  static Dio get dio => _dio;

  static Dio _createDio() {
    final d = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 20),
        headers: {'Content-Type': 'application/json', 'X-Client': 'app'},
        responseType: ResponseType.json,
      ),
    );

    d.interceptors.add(
      InterceptorsWrapper(
        // این تابع async نیست و هیچ عملیات دیسکی ندارد → بدون رقابت
        onRequest: (options, handler) {
          final token = _cachedToken;
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          final build = _appBuild;
          if (build != null && build.isNotEmpty) {
            options.headers['X-App-Build'] = build;
          }
          return handler.next(options);
        },
        // 🔧 بعد از هر عملیاتِ موفق، صفحه‌ی دیده‌شده بی‌صدا تازه می‌شود
        // (درخواست‌های پرتکرار و بی‌اثر روی داده‌ها مستثنا هستند)
        onResponse: (response, handler) {
          // نسخه‌ی بسته‌شده — مسیرهای ورود ۲۰۰ با این کد برمی‌گردند
          if (_isOutdated(response.data)) {
            final d = response.data as Map;
            onAppOutdated?.call(
              d['message']?.toString(),
              d['download_url']?.toString(),
            );
          }
          final o = response.requestOptions;
          if (o.method != 'GET' &&
              !_noRefreshPaths.any((p) => o.path.contains(p))) {
            // 🔧 فقط اگر خودِ سرور موفقیت گزارش کرده (پاسخ‌های success=false
            // چیزی را عوض نکرده‌اند)
            final body = response.data;
            final failed = body is Map && body['success'] == false;
            if (!failed) {
              AppRefresh.recordChange(
                taskId: _taskIdOf(o),
                gone: _goneHint(o),
              );
              AppRefresh.request(RefreshReason.action);
            }
          }
          return handler.next(response);
        },
        onError: (error, handler) {
          final status = error.response?.statusCode;
          final data = error.response?.data;
          final isPlanRestricted =
              data is Map && data['code'] == 'PLAN_RESTRICTED';
          // 🔧 رفعِ باگ: قبلاً هر ۴۰۳ای (مثلاً «دسترسی غیرمجاز» در گزارشِ حقوق)
          // کاربر را با پیامِ «نشست منقضی شد» بیرون می‌انداخت. طبقِ سرور، فقط
          // ۴۰۱ یعنی توکنِ نامعتبر؛ ۴۰۳ یعنی «مجاز نیستی» و صفحه خودش پیامِ
          // سرور را نشان می‌دهد — جز حالتِ «کاربر پیدا نشد» (حذف‌شده) در
          // middleware.php که واقعاً نشست را بی‌اعتبار می‌کند
          final msg = data is Map ? data['message']?.toString() ?? '' : '';
          final userGone = status == 403 && msg.contains('User not found');
          // 🔧 نسخه‌ی بسته‌شده: به‌جای خروج از حساب، پنجره‌ی دانلود
          if (_isOutdated(data)) {
            onAppOutdated?.call(
              (data as Map)['message']?.toString(),
              data['download_url']?.toString(),
            );
          } else if (status == 401 || userGone) {
            onSessionExpired?.call();
          }
          // 🔧 خطای پلن: کاربر خارج نمی‌شود؛ فقط پیامِ سرور نشان داده می‌شود
          if (isPlanRestricted) {
            onPlanRestricted?.call(data['message']?.toString());
          }
          // سازمان قفل شده (پایان دورهٔ رایگان/پلن) — includes/plan-access.php
          if (status == 403 && data is Map && data['code'] == 'PLAN_EXPIRED') {
            onPlanExpired?.call(data['message']?.toString());
          }
          return handler.next(error);
        },
      ),
    );

    return d;
  }

  /// شماره‌ی کارِ یک درخواستِ تغییر (task_id در بدنه یا آدرس) — برایِ
  /// تازه‌سازیِ جزئیِ فهرست‌ها (AppRefresh). null = نامعلوم → تازه‌سازیِ کامل
  static int? _taskIdOf(RequestOptions o) {
    dynamic v;
    final d = o.data;
    if (d is Map) {
      v = d['task_id'];
    } else if (d is FormData) {
      for (final f in d.fields) {
        if (f.key == 'task_id') v = f.value;
      }
    }
    v ??= o.queryParameters['task_id'];
    return int.tryParse(v?.toString() ?? '');
  }

  /// عملیات‌هایی که معمولاً کار را از فهرستِ کاربر بیرون می‌برند — فهرست‌ها
  /// ردیف را تا رسیدنِ جوابِ سرور پنهان می‌کنند (اگر هنوز بود، برمی‌گردد)
  static bool _goneHint(RequestOptions o) {
    const paths = [
      '/api/tasks/approve.php',
      '/api/tasks/approve-and-delegate.php',
      '/api/tasks/delegate.php',
      '/api/tasks/delete.php',
    ];
    return paths.any(o.path.endsWith);
  }

  // ── ذخیره توکن (هم در حافظه، هم روی دیسک) ──
  static Future<void> saveToken(String token) async {
    _cachedToken = token;
    await _storage.write(key: 'access_token', value: token);
    NotificationTray.setSyncAuth(token, baseUrl);
  }

  // ── خواندن توکن ──
  static Future<String?> getToken() async {
    if (_cachedToken != null) return _cachedToken;
    _cachedToken = await _storage.read(key: 'access_token');
    return _cachedToken;
  }

  // ════════════════════════════════════════════════════════
  // «مرا به خاطر بسپار»
  // اگر کاربر این گزینه را هنگام ورود فعال کرده باشد، دفعه‌ی بعد که
  // اپ باز شود، بدون نیاز به ورود مجدد مستقیم به صفحه‌ی اصلی می‌رود.
  // ════════════════════════════════════════════════════════

  // مدت اعتبار «مرا به خاطر بسپار»: ۱ ماه از آخرین ورود
  static const Duration rememberMeDuration = Duration(days: 30);

  static Future<void> saveRememberMe(bool value) async {
    await _storage.write(key: 'remember_me', value: value.toString());
    if (value) {
      final expiry = DateTime.now().add(rememberMeDuration);
      await _storage.write(
        key: 'remember_me_expiry',
        value: expiry.millisecondsSinceEpoch.toString(),
      );
    } else {
      await _storage.delete(key: 'remember_me_expiry');
    }
  }

  /// 🔧 رفعِ باگِ دسترسی: نقش/پلن تا الان فقط موقعِ ورود ذخیره می‌شد و
  /// اگر بعداً سمتِ سرور عوض می‌شد (مثلاً سرپرست → کارمند)، اپ با همان
  /// نقشِ قدیمی منوها را باز نگه می‌داشت؛ وب هر بار از دیتابیس می‌خواند.
  /// این تابع پروفایلِ فعلی را از سرور می‌گیرد و رویِ نسخه‌ی ذخیره‌شده
  /// ادغام می‌کند. اگر کاربر غیرفعال شده باشد، سرور ۴۰۱ می‌دهد و همان
  /// مسیرِ «نشست منقضی شد» اجرا می‌شود.
  static Future<bool> refreshCurrentUser() async {
    try {
      final res = await dio.get('/api/auth/profile.php');
      final data = parseResponse(res.data);
      if (data['success'] == true && data['user'] is Map) {
        final fresh = Map<String, dynamic>.from(data['user']);
        await saveCachedUser({...?currentUser, ...fresh});
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// 🔧 طبق درخواست: بعد از تصمیم رویِ یک کار (تأیید/رد/بررسیِ تمدیدِ موعد)،
  /// اعلان‌هایِ خوانده‌نشده‌ی همان کار برایِ کاربرِ جاری «خوانده» می‌شوند —
  /// api/notifications/mark-read.php با task_id (حالتِ ۲). بی‌صدا؛ شکستش
  /// روی عملیاتِ اصلی اثری ندارد
  static Future<void> markTaskNotificationsRead(dynamic taskId) async {
    if (taskId == null) return;
    try {
      await dio.post(
        '/api/notifications/mark-read.php',
        data: {'task_id': int.tryParse(taskId.toString()) ?? taskId},
      );
    } catch (_) {}
    await _clearTaskPushes(taskId);
  }

  /// پوش‌های همین کار را از نوارِ اعلانِ گوشی برمی‌دارد؛ اگر نوار خالی باشد
  /// درخواستی به سرور نمی‌رود
  static Future<void> _clearTaskPushes(dynamic taskId) async {
    if (!await NotificationTray.hasActive()) return;
    try {
      final res = await dio.get(
        '/api/notifications/list.php',
        queryParameters: {'limit': 50},
      );
      final data = parseResponse(res.data);
      final id = int.tryParse(taskId.toString());
      final items = <Map<String, String>>[
        for (final n in (data['notifications'] as List? ?? []))
          if (n is Map && taskIdOfNotification(n) == id)
            {
              'title': n['title']?.toString() ?? '',
              'message': n['message']?.toString() ?? '',
            },
      ];
      await NotificationTray.cancelMatching(items);
    } catch (_) {}
  }

  static Future<void> saveCachedUser(Map<String, dynamic> user) async {
    PlanAccess.setFromUser(user);
    currentUser = user;
    await _storage.write(key: 'cached_user', value: jsonEncode(user));
    // 🔧 طبق درخواست: شناساییِ کاربرِ جاری برایِ متریکس — تا بک‌اند
    // بتواند با همین ID، دقیقاً به همین کاربر Push بفرستد
    final id = user['id'];
    if (id != null) MetrixService.identify(id);
  }

  /// اگر «مرا به خاطر بسپار» فعال بوده، هنوز یک ماه از آن نگذشته باشد و
  /// توکن معتبری ذخیره شده باشد، اطلاعات کاربر ذخیره‌شده را برمی‌گرداند
  /// تا ورود خودکار انجام شود. در غیر این صورت null برمی‌گرداند
  /// (یعنی باید صفحه‌ی ورود نمایش داده شود).
  static Future<Map<String, dynamic>?> getAutoLoginUser() async {
    try {
      final remember = await _storage.read(key: 'remember_me');
      if (remember != 'true') return null;

      final expiryStr = await _storage.read(key: 'remember_me_expiry');
      final expiryMs = int.tryParse(expiryStr ?? '');
      if (expiryMs == null ||
          DateTime.now().isAfter(
            DateTime.fromMillisecondsSinceEpoch(expiryMs),
          )) {
        await clearToken();
        return null;
      }

      final token = await getToken();
      if (token == null || token.isEmpty) return null;

      final userJson = await _storage.read(key: 'cached_user');
      if (userJson == null) return null;

      final decoded = jsonDecode(userJson);
      if (decoded is Map) {
        final userMap = Map<String, dynamic>.from(decoded);
        currentUserId = userMap['id'] is int
            ? userMap['id']
            : int.tryParse(userMap['id']?.toString() ?? '');
        currentUser = userMap;
        PlanAccess.setFromUser(userMap);
        // 🔧 ورودِ خودکار هم باید همان شناساییِ متریکس را انجام دهد —
        // چون این مسیر از saveCachedUser رد نمی‌شود
        final id = userMap['id'];
        if (id != null) MetrixService.identify(id);
        return userMap;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ════════════════════════════════════════════════════════
  // «آفلاین سبک» — کش آخرین داده‌ی موفق هر صفحه، فقط برای مشاهده وقتی
  // اینترنت نیست. هیچ نوشتنی (تکمیل کار، ارجاع و...) آفلاین ذخیره
  // نمی‌شود؛ این فقط حالت مشاهده‌ی آخرین اطلاعات است.
  // ════════════════════════════════════════════════════════
  // 🔧 کارایی: کشِ آفلاین از حافظه‌ی رمزگذاری‌شده به فایل در پوشه‌ی خصوصیِ اپ
  // منتقل شد. flutter_secure_storage برایِ متنِ بزرگ و نوشتنِ پشتِ‌سرهم ساخته
  // نشده و هر کار (با تاریخچه‌اش) این‌جا نوشته می‌شد. توکن و اطلاعاتِ ورود
  // همچنان در حافظه‌ی رمزگذاری‌شده می‌مانند. وب پوشه‌ی فایل ندارد.
  static Directory? _cacheDir;

  static Future<File> _cacheFile(String key) async {
    final dir = _cacheDir ??= Directory(
      '${(await getApplicationSupportDirectory()).path}/offline_cache',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/${key.replaceAll(RegExp(r'[^\w]'), '_')}.json');
  }

  static Future<void> saveOfflineCache(String key, dynamic data) async {
    try {
      final value = jsonEncode({
        'data': data,
        'cached_at': DateTime.now().toIso8601String(),
      });
      if (kIsWeb) {
        await _storage.write(key: 'offline_cache_$key', value: value);
        return;
      }
      // نوشتن در فایلِ موقت و جایگزینی، تا فایلِ نصفه‌نیمه هرگز خوانده نشود
      final file = await _cacheFile(key);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(value, flush: false);
      await tmp.rename(file.path);
    } catch (_) {
      // خطای کش نباید کل اپ را مختل کند
    }
  }

  /// اگر کشی برای این کلید وجود داشته باشد، {'data':..., 'cachedAt':...}
  /// برمی‌گرداند؛ وگرنه null.
  static Future<Map<String, dynamic>?> readOfflineCache(String key) async {
    try {
      String? raw;
      if (kIsWeb) {
        raw = await _storage.read(key: 'offline_cache_$key');
      } else {
        final file = await _cacheFile(key);
        if (await file.exists()) raw = await file.readAsString();
      }
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return {
          'data': decoded['data'],
          'cachedAt': DateTime.tryParse(decoded['cached_at']?.toString() ?? ''),
        };
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ── پاک کردن کامل جلسه (خروج) ──
  static Future<void> clearToken() async {
    _cachedToken = null;
    NotificationTray.setSyncAuth(null, baseUrl);
    currentUserId = null; // شناسه کاربر هم پاک شود
    currentUser = null;
    PlanAccess.reset();
    // منتخبِ کاربرِ قبلی رویِ صفحه نماند (فهرستِ هر کاربر رویِ سرور است)
    StarredTasksPreference.clearSession();
    // 🔧 با خروج، شناساییِ متریکس هم باید پاک شود تا کاربرِ بعدی که با
    // همین گوشی لاگین می‌کند، اشتباهاً پیامِ کاربرِ قبلی را نگیرد
    MetrixService.clearIdentity();
    await _storage.delete(key: 'access_token');
    await _storage.delete(key: 'remember_me');
    await _storage.delete(key: 'remember_me_expiry');
    await _storage.delete(key: 'cached_user');
    // کش‌های آفلاین هم پاک شوند — کاربر بعدی روی همین گوشی نباید
    // اطلاعات کاربر قبلی را (حتی به‌صورت آفلاین) ببیند
    for (final key in [
      'dashboard',
      'my_tasks',
      'delegated_tasks',
      'notifications',
    ]) {
      await _storage.delete(key: 'offline_cache_$key');
    }
    // 🔧 رفعِ باگ: کشِ جزئیاتِ هر کار و «مدیریت کارها» قبلاً با خروج پاک نمی‌شد
    // و کاربرِ بعدی رویِ همان گوشی می‌توانست آفلاین آن‌ها را ببیند
    if (!kIsWeb) {
      try {
        final file = await _cacheFile('x');
        await file.parent.delete(recursive: true);
      } catch (_) {}
    }
    await purgeLegacyOfflineCache(force: true);
  }

  /// پاک‌کردنِ کش‌هایِ قدیمی از حافظه‌ی رمزگذاری‌شده (یک‌بار بعد از به‌روزرسانی)
  static Future<void> purgeLegacyOfflineCache({bool force = false}) async {
    if (kIsWeb) return;
    try {
      const flag = 'offline_cache_moved_to_files';
      if (!force && await _storage.read(key: flag) == 'yes') return;
      final all = await _storage.readAll();
      for (final k in all.keys) {
        if (k.startsWith('offline_cache_') && k != flag) {
          await _storage.delete(key: k);
        }
      }
      await _storage.write(key: flag, value: 'yes');
    } catch (_) {}
  }
}
