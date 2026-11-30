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
class AppRefresh {
  AppRefresh._();

  static final ValueNotifier<int> _tick = ValueNotifier<int>(0);
  static final Set<RefreshReason> _pending = {};
  static Set<RefreshReason> _lastReasons = {};
  static Timer? _debounce;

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
/// باز نیست و [autoRefreshVisible] درست است) [onAutoRefresh] صدا زده می‌شود.
mixin AutoRefresh<T extends StatefulWidget> on State<T> {
  /// علت‌هایی که این صفحه به آن‌ها واکنش نشان می‌دهد
  Set<RefreshReason> get autoRefreshReasons => RefreshReason.values.toSet();

  /// مثلاً برایِ تب‌هایِ پوسته: فقط تبِ نمایش‌داده‌شده
  bool get autoRefreshVisible => true;

  void onAutoRefresh();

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
    if (!AppRefresh._lastReasons.any(autoRefreshReasons.contains)) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    if (!autoRefreshVisible) return;
    onAutoRefresh();
  }
}
