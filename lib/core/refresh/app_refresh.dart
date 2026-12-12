import 'dart:async';
import 'package:flutter/widgets.dart';

/// علتِ یک به‌روزرسانیِ خودکار
enum RefreshReason {
  /// برگشتنِ اپ از پس‌زمینه
  resume,

  /// برگشتن از یک صفحه‌ی دیگر
  pagePop,

  /// بسته شدنِ یک شیت یا دیالوگ
  popupPop,

  /// یک عملیاتِ موفق (هر درخواستِ غیر GET به سرور)
  action,

  /// عوض شدنِ تبِ پایین
  tab,
}

/// 🔧 طبق درخواست: بعد از هر عملیات، برگشتن به یک صفحه، عوض کردنِ تب یا
/// برگشتنِ اپ از پس‌زمینه، صفحه‌ی دیده‌شده یک‌بار بی‌صدا (بدونِ اسپینر) داده‌اش را
/// از سرور تازه می‌کند. چند رویدادِ پشتِ‌سرِهم در یک به‌روزرسانی جمع می‌شوند.
///
/// 🔧 (۱۴۰۵/۰۹/۲۱، طبق درخواست: «هر بار کلِ لیست را بروز می‌کند و کند است»):
/// - هر عملیاتِ موفق در «دفترِ تغییرات» ثبت می‌شود، با شماره‌ی کارش اگر معلوم باشد
///   ([recordChange]، از api_client). صفحه‌ای که بارگذاریِ جزئی بلد است
///   ([AutoRefresh.onTasksChanged]) فقط همان کارها را از سرور می‌گیرد.
/// - بسته‌شدنِ شیت/دیالوگ بدونِ عملیات، و عوض کردنِ تب یا برگشتن به صفحه وقتی
///   چیزی عوض نشده و داده تازه است، دیگر بارگذاری نمی‌کند.
class AppRefresh {
  AppRefresh._();

  static final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  static final Set<RefreshReason> _pending = {};
  static Set<RefreshReason> _lastReasons = {};
  static Timer? _debounce;

  /// دفترِ تغییرات: آخرین عملیات‌ها (شماره‌ی کار یا null = نامعلوم/کلی)
  static int _serial = 0;
  static final List<_Change> _changes = [];
  static const _maxChanges = 200;

  static final NavigatorObserver observer = _RefreshNavObserver();

  static void start() => WidgetsBinding.instance.addObserver(_Lifecycle());

  static void request(RefreshReason reason) {
    _pending.add(reason);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () {
      _lastReasons = Set.of(_pending);
      _pending.clear();
      _tick.value++;
    });
  }

  /// یک عملیاتِ موفق روی [taskId] (null = نامعلوم → صفحه‌ها کامل تازه می‌شوند).
  /// [gone]: احتمالاً کار از فهرستِ کاربر بیرون رفته (تأیید، رد، ارجاع، حذف) —
  /// فهرست‌ها ردیف را همان لحظه پنهان می‌کنند تا جوابِ سرور برسد
  static void recordChange({int? taskId, bool gone = false}) {
    _serial++;
    _changes.add(_Change(_serial, taskId, gone));
    if (_changes.length > _maxChanges) {
      _changes.removeRange(0, _changes.length - _maxChanges);
    }
  }
}

class _Change {
  final int serial;
  final int? taskId;
  final bool gone;
  const _Change(this.serial, this.taskId, this.gone);
}

class _Lifecycle with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AppRefresh.request(RefreshReason.resume);
    }
  }
}

class _RefreshNavObserver extends NavigatorObserver {
  @override
  void didPop(Route route, Route? previousRoute) {
    AppRefresh.request(
      route is PageRoute ? RefreshReason.pagePop : RefreshReason.popupPop,
    );
  }
}

/// صفحه‌ای که این mixin را دارد، وقتی دیده می‌شود (رویِ آن صفحه یا شیتی
/// باز نیست و [autoRefreshVisible] درست است) تازه می‌شود:
/// - اگر فقط کارهای مشخصی عوض شده‌اند و صفحه [onTasksChanged] را پیاده کرده،
///   فقط همان‌ها؛
/// - وگرنه، یا اگر داده کهنه است، کامل با [onAutoRefresh].
mixin AutoRefresh<T extends StatefulWidget> on State<T> {
  /// علت‌هایی که این صفحه به آن‌ها واکنش نشان می‌دهد
  Set<RefreshReason> get autoRefreshReasons => RefreshReason.values.toSet();

  /// مثلاً برایِ تب‌هایِ پوسته: فقط تبِ نمایش‌داده‌شده
  bool get autoRefreshVisible => true;

  /// تازه‌سازیِ کامل
  void onAutoRefresh();

  /// تازه‌سازیِ جزئی: فقط کارهای [ids] ([gone]: احتمالاً از فهرست رفته‌اند).
  /// اگر صفحه بلد نیست false برگرداند تا کامل تازه شود
  bool onTasksChanged(Set<int> ids, Set<int> gone) => false;

  /// پس از برگشتن به اپ، اگر از آخرین بارگذاریِ کامل بیش از این گذشته، کامل
  static const _staleOnResume = Duration(seconds: 30);

  /// پس از عوض کردنِ تب یا برگشتن به صفحه
  static const _staleOnNavigate = Duration(minutes: 2);

  int _seenSerial = AppRefresh._serial;
  DateTime _lastFull = DateTime.now();

  /// صفحه خودش (مثلاً با کشیدنِ صفحه به پایین) کامل بارگذاری کرد
  void markFullyRefreshed() {
    _lastFull = DateTime.now();
    _seenSerial = AppRefresh._serial;
  }

  @override
  void initState() {
    super.initState();
    AppRefresh._tick.addListener(_handleRefresh);
  }

  @override
  void dispose() {
    AppRefresh._tick.removeListener(_handleRefresh);
    super.dispose();
  }

  void _handleRefresh() {
    if (!mounted) return;
    final reasons = AppRefresh._lastReasons.where(
      autoRefreshReasons.contains,
    );
    if (reasons.isEmpty) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    if (!autoRefreshVisible) return;

    final elapsed = DateTime.now().difference(_lastFull);
    var full =
        (reasons.contains(RefreshReason.resume) && elapsed > _staleOnResume) ||
        ((reasons.contains(RefreshReason.tab) ||
                reasons.contains(RefreshReason.pagePop)) &&
            elapsed > _staleOnNavigate);

    final changes = AppRefresh._changes
        .where((c) => c.serial > _seenSerial)
        .toList();
    // بخشی از دفتر پاک شده (خیلی وقت دیده نشده) → کامل
    final missed =
        AppRefresh._serial > _seenSerial &&
        (changes.isEmpty || changes.first.serial > _seenSerial + 1);
    if (missed || changes.any((c) => c.taskId == null)) full = true;

    if (!full && changes.isNotEmpty) {
      final ids = {for (final c in changes) c.taskId!};
      final gone = {
        for (final c in changes)
          if (c.gone) c.taskId!,
      };
      if (!onTasksChanged(ids, gone)) full = true;
    }
    _seenSerial = AppRefresh._serial;
    if (full) {
      _lastFull = DateTime.now();
      onAutoRefresh();
    }
  }
}
