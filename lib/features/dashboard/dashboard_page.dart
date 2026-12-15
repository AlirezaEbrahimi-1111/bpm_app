import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/persian_number.dart';
import '../tasks/task_detail_page.dart';
import '../../core/network/connectivity_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass.dart';
import '../../core/plan/plan_access.dart';
import '../../core/theme/starred_tasks_preference.dart';
import '../../core/theme/dashboard_filter_pin_preference.dart';
import '../../core/widgets/app_snack.dart';
import '../subscription/plan_gate.dart';
import '../tasks/widgets/task_badges.dart';
import '../tasks/widgets/task_quick_actions_sheet.dart';
import '../shell/widgets/nav_bar_metrics.dart';
import 'widgets/plan_modals.dart';
import '../../core/refresh/app_refresh.dart';
import '../shell/main_shell.dart';

class DashboardPage extends StatefulWidget {
  final Map<String, dynamic> user;
  // 🔧 برای دکمه‌ی «مشاهده همه کارها» در مودال‌های برنامه‌ی فردا/هفته/ماه
  // — پوسته‌ی اصلی این را برای جابه‌جایی به تبِ «کارها» پاس می‌دهد
  final VoidCallback? onSeeAllTasks;
  const DashboardPage({super.key, required this.user, this.onSeeAllTasks});

  /// 🔧 پوشِ صبحگاهی (malekbpm://today): داشبورد را رویِ «همه کارها» با فیلترِ
  /// «امروز» می‌برد. هر افزایشِ این عدد یک درخواست است.
  static final ValueNotifier<int> showTodayRequest = ValueNotifier<int>(0);

  @override
  State<DashboardPage> createState() => DashboardPageState();
}

class DashboardPageState extends State<DashboardPage>
    with AutoRefresh<DashboardPage> {
  @override
  bool get autoRefreshVisible => MainShell.currentTab.value == 0;

  @override
  void onAutoRefresh() => _loadData(silent: true);

  // 🔧 (۱۴۰۵/۰۹/۲۱) بعد از عملیات روی چند کارِ مشخص، فقط همان‌ها از سرور
  @override
  bool onTasksChanged(Set<int> ids, Set<int> gone) {
    _refreshTasks(ids, gone);
    return true;
  }

  /// ردیف‌هایی که تا رسیدنِ جوابِ سرور پنهان شده‌اند: شناسه → (جای قبلی، کار)
  final Map<int, (int, dynamic)> _hidden = {};

  int? _idOf(dynamic t) => int.tryParse(t['id']?.toString() ?? '');

  Future<void> _refreshTasks(Set<int> ids, Set<int> gone) async {
    if (!mounted) return;
    // ۱) کاری که احتمالاً از فهرست رفته، همان لحظه پنهان شود
    final toHide = gone.where((id) => !_hidden.containsKey(id));
    if (toHide.isNotEmpty) {
      setState(() {
        _tasks = List<dynamic>.from(_tasks);
        for (final id in toHide) {
          final i = _tasks.indexWhere((t) => _idOf(t) == id);
          if (i >= 0) _hidden[id] = (i, _tasks.removeAt(i));
        }
      });
    }
    // خیلی زیاد → یک بارگذاریِ کامل ارزان‌تر است
    if (ids.length > 5) {
      await _loadData(silent: true);
      markFullyRefreshed();
      return;
    }
    var needFull = false;
    for (final id in ids) {
      try {
        final res = await ApiClient.dio.get(
          '/api/tasks/my-tasks.php',
          queryParameters: {'task_id': id},
        );
        final data = ApiClient.parseResponse(res.data);
        final d = data['data'];
        if (data['success'] != true || d is! Map) throw Exception();
        final list = d['tasks'] is List ? d['tasks'] as List : const [];
        if (d['only_task_id'] == null) {
          // سرورِ قدیمی کلِ فهرست را داد — همان را بگذار
          if (!mounted) return;
          setState(() {
            _hidden.clear();
            _tasks = List<dynamic>.from(list);
          });
          markFullyRefreshed();
          ApiClient.saveOfflineCache('dashboard', _cachePayload());
          return;
        }
        if (!mounted) return;
        setState(() {
          _tasks = List<dynamic>.from(_tasks);
          final i = _tasks.indexWhere((t) => _idOf(t) == id);
          final hidden = _hidden.remove(id);
          if (list.isEmpty) {
            if (i >= 0) _tasks.removeAt(i);
          } else if (i >= 0) {
            _tasks[i] = list.first;
          } else if (hidden != null) {
            _tasks.insert(hidden.$1.clamp(0, _tasks.length), list.first);
          } else {
            needFull = true; // کارِ تازه — جایش را سرور تعیین می‌کند
          }
        });
      } catch (_) {
        // جواب نیامد: ردیفِ پنهان برگردد؛ بارِ بعد کامل تازه می‌شود
        if (!mounted) return;
        final hidden = _hidden.remove(id);
        if (hidden != null) {
          setState(() {
            _tasks = List<dynamic>.from(_tasks)
              ..insert(hidden.$1.clamp(0, _tasks.length), hidden.$2);
          });
        }
      }
    }
    if (needFull) {
      await _loadData(silent: true);
      markFullyRefreshed();
    } else {
      ApiClient.saveOfflineCache('dashboard', _cachePayload());
    }
  }

  Map<String, dynamic> _cachePayload() => {
    'tasks': _tasks,
    'user_id': ApiClient.currentUserId,
  };

  List<dynamic> _tasks = [];
  bool _isLoading = true;
  // 🔧 null یعنی هیچ‌کدام از فیلترهای همه/امروز/عقب‌افتاده فعال نیست
  // (چون یک روزِ خاص از نوارِ تقویم انتخاب شده)
  // 🔧 طبق درخواست: دو تب «همه کارها» (۰) و «منتخب» (۱)؛ هر تب فیلترِ
  // جدایِ خودش (همه/امروز/عقب افتاده) و پینِ جدایِ خودش را دارد
  int _tab = 0;
  // اگر کاربر خودش تب را عوض کرده، پینِ سرور او را جابه‌جا نکند
  bool _tabTouched = false;
  String? _filterAll = 'همه';
  String? _filterStarred = 'همه';
  String? get _filter => _tab == 0 ? _filterAll : _filterStarred;
  set _filter(String? v) {
    if (_tab == 0) {
      _filterAll = v;
    } else {
      _filterStarred = v;
    }
  }

  // 🔧 روزِ انتخاب‌شده از نوارِ تقویم — null یعنی هیچ روزی به‌طورِ خاص
  // انتخاب نشده و فیلترِ همه/امروز/عقب‌افتاده حاکم است
  DateTime? _selectedDay;
  // 🔧 طبق درخواست: نوارِ تقویم حالا شبیهِ یک چرخِ تاریخ است — همیشه
  // دقیقاً ۵ روز دیده می‌شود (۲ قبل + وسط + ۲ بعد)، با اسکرول روزِ
  // وسط عوض می‌شود و بزرگ/پررنگ می‌ماند؛ PageViewِ با viewportFraction
  // ۰.۲ دقیقاً همین جلوه را می‌سازد (صفحه‌ی جاری همیشه در وسطِ‌ویوپورت)
  late final PageController _dayPageController;
  // 🔧 ValueNotifier به‌جایِ setState: حینِ اسکرولِ تقویم فقط همین نوارِ
  // کوچک دوباره ساخته شود، نه کلِ صفحه (که باعثِ پریدنِ دکمه‌ی فیلترِ
  // «همه» در پایینِ بخشِ «همه کارها» می‌شد)
  final ValueNotifier<double> _dayPageValue = ValueNotifier(
    _dayWindowRadius.toDouble(),
  );
  static const _dayWindowRadius = 60; // ۶۰ روز قبل تا ۶۰ روز بعد

  // 🔧 ریشه‌یِ واقعیِ «پریدن»: با انتخابِ یک روز، لیستِ کارها (که در همان
  // SingleChildScrollView زیرِ دکمه‌هاست) ناگهان کوتاه می‌شود؛ اگر کاربر
  // کمی پایین‌تر اسکرول کرده باشد، چون محتوا دیگر به آن اندازه بلند نیست،
  // خودِ اسکرول‌ویو به‌صورتِ ناگهانی (نه نرم) به بالا کلمپ/پَرت می‌شود —
  // همین است که دکمه‌ی فیلترِ «همه» را بالا می‌پراند. راه‌حل: با هر
  // انتخابِ روز، خودمان صفحه را نرم به بالا برگردانیم تا آن پرشِ ناگهانی
  // هرگز اتفاق نیفتد
  final ScrollController _pageScrollController = ScrollController();

  void _scrollPageToTopIfNeeded() {
    if (!_pageScrollController.hasClients) return;
    if (_pageScrollController.offset <= 0) return;
    _pageScrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  // 🔧 آفلاین سبک: وقتی اینترنت نیست، آخرین داده‌ی ذخیره‌شده نمایش داده می‌شود
  bool _isOfflineData = false;

  static const _weekdays = [
    'شنبه',
    'یکشنبه',
    'دوشنبه',
    'سه‌شنبه',
    'چهارشنبه',
    'پنجشنبه',
    'جمعه',
  ];
  static const _months = [
    'فروردین',
    'اردیبهشت',
    'خرداد',
    'تیر',
    'مرداد',
    'شهریور',
    'مهر',
    'آبان',
    'آذر',
    'دی',
    'بهمن',
    'اسفند',
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
    // 🔧 طبق درخواست: اگر کاربر یکی از فیلترها را پین کرده، همان به‌عنوانِ
    // پیش‌فرضِ داشبورد بارگذاری شود — چون خواندنِ ذخیره‌سازیِ محلی async
    // است، اگر از قبل آماده بود همین‌جا، وگرنه با یک شنونده‌ی یک‌باره
    // به‌محضِ آماده‌شدن اعمال می‌شود
    _applyInitialPin(DashboardFilterPinPreference.pinnedNotifier, (p) {
      _filterAll = p;
    });
    _applyInitialPin(DashboardFilterPinPreference.starredPinnedNotifier, (p) {
      _filterStarred = p;
    });
    // 🔧 با viewportFraction=۰.۲ (=۱/۵)، صفحه‌ی جاری همیشه خودش در
    // وسطِ ویوپورت می‌نشیند — یعنی «امروز» از همان اول، وسطِ ۵تایی است
    _dayPageController = PageController(
      viewportFraction: 0.2,
      initialPage: _dayWindowRadius,
    );
    _dayPageController.addListener(_onDayPageScroll);
    DashboardPage.showTodayRequest.addListener(_showToday);
    _applyPinnedTab();
  }

  Future<void> _applyPinnedTab() async {
    await DashboardTabPin.load();
    if (!mounted || _tabTouched || _selectedDay != null) return;
    if (DashboardTabPin.notifier.value == DashboardTabPin.starred) {
      setState(() => _tab = 1);
    }
  }

  @override
  void dispose() {
    DashboardPage.showTodayRequest.removeListener(_showToday);
    _dayPageController.removeListener(_onDayPageScroll);
    _dayPageController.dispose();
    _dayPageValue.dispose();
    _pageScrollController.dispose();
    super.dispose();
  }

  void _onDayPageScroll() {
    final page = _dayPageController.page;
    if (page == null) return;
    _dayPageValue.value = page;
  }

  void reload() => _loadData();

  void _goToTasksTab() => widget.onSeeAllTasks?.call();

  // 🔧 طبق درخواست: انتخابِ یک روز از مودالِ هفته/ماه، هم لیستِ کارها
  // را فیلتر می‌کند (قبلاً بود) و هم خودِ چرخِ تقویمِ بالای داشبورد را
  // به همان روز می‌برد (قبلاً فقط لیست تغییر می‌کرد، چرخ ثابت می‌ماند)
  /// پینِ ذخیره‌شده را (اگر هنوز از حافظه خوانده نشده، به‌محضِ آماده‌شدن)
  /// به‌عنوانِ فیلترِ پیش‌فرضِ همان تب اعمال می‌کند
  void _applyInitialPin(
    ValueNotifier<String?> notifier,
    void Function(String) apply,
  ) {
    final pinned = notifier.value;
    if (pinned != null) {
      apply(pinned);
      return;
    }
    late final VoidCallback listener;
    listener = () {
      final p = notifier.value;
      if (p != null && mounted) setState(() => apply(p));
      notifier.removeListener(listener);
    };
    notifier.addListener(listener);
  }

  void _showToday() {
    if (!mounted) return;
    setState(() {
      _tab = 0;
      _tabTouched = true;
      _selectedDay = null;
      _filterAll = 'امروز';
    });
    if (_dayPageController.hasClients) {
      _dayPageController.animateToPage(
        _dayWindowRadius,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  void _selectDay(DateTime day) {
    final base = DateTime.now();
    final baseMidnight = DateTime(base.year, base.month, base.day);
    final dayMidnight = DateTime(day.year, day.month, day.day);
    final offset = dayMidnight.difference(baseMidnight).inDays;
    final index = (_dayWindowRadius + offset).clamp(0, _dayWindowRadius * 2);
    setState(() {
      _selectedDay = dayMidnight;
      // طبق درخواست: انتخابِ روز همیشه رویِ «همه کارها»
      _tab = 0;
      _filterAll = null;
    });
    _scrollPageToTopIfNeeded();
    if (_dayPageController.hasClients) {
      _dayPageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _loadData({bool silent = false}) async {
    // 🔧 (۱۴۰۵/۰۹/۲۱) اسپینر فقط وقتی چیزی برای نشان دادن نداریم: آخرین فهرستِ
    // ذخیره‌شده‌ی همین کاربر همان لحظه نشان داده می‌شود و نسخه‌ی تازه پشتِ
    // صحنه جایش را می‌گیرد
    if (!silent && _tasks.isEmpty) {
      final cached = await ApiClient.readOfflineCache('dashboard');
      final data = cached?['data'];
      if (data is Map &&
          data['user_id'] != null &&
          data['user_id'] == ApiClient.currentUserId &&
          data['tasks'] is List) {
        if (mounted) {
          setState(() {
            _tasks = List<dynamic>.from(data['tasks']);
            _isLoading = false;
          });
        }
      } else if (mounted) {
        setState(() => _isLoading = true);
      }
    }
    // منتخب مشترک با وب — هم‌زمان با کارها، بدونِ معطل کردنِ صفحه
    StarredTasksPreference.sync();
    try {
      final res = await ApiClient.dio.get('/api/tasks/my-tasks.php');
      final data = ApiClient.parseResponse(res.data);
      if (data['success'] != true) {
        throw Exception(data['message']?.toString() ?? 'خطا در دریافت کارها');
      }
      final list = data['data']?['tasks'];
      final tasks = list is List ? List<dynamic>.from(list) : [];
      if (mounted) {
        setState(() {
          _tasks = tasks;
          _isOfflineData = false;
          _isLoading = false;
        });
      }
      // 🔧 آفلاین سبک: کش آخرین لیست موفق، فقط برای مشاهده وقتی
      // بعداً اینترنت نبود
      _hidden.clear();
      ApiClient.saveOfflineCache('dashboard', _cachePayload());
    } catch (_) {
      // تازه‌سازیِ بی‌صدا: داده‌ی فعلی می‌ماند
      if (silent) return;
      final cached = await ApiClient.readOfflineCache('dashboard');
      if (!mounted) return;
      if (cached != null && cached['data'] is Map) {
        final data = cached['data'] as Map;
        setState(() {
          _tasks = data['tasks'] ?? [];
          _isOfflineData = true;
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    }
  }

  // ── کمکی‌های تاریخ ──────────────────────────────────────────

  int? _daysRemaining(dynamic task) {
    final v = task['days_remaining'];
    if (v == null) return null;
    return v is int ? v : int.tryParse(v.toString());
  }

  bool _isDone(dynamic task) =>
      task['status'] == 'completed' || task['status'] == 'approved';

  // 🔧 طبق درخواست: کارهایِ تکمیل‌شده، لغوشده(rejected) یا متوقف‌شده
  // (stopped) نباید در داشبورد نمایش داده شوند — نه فقط در شمارش‌ها.
  // داشبورد هیچ فیلترِ «تکمیل‌شده»ای ندارد (برخلافِ تبِ «کارها»)، پس
  // این کارها همیشه باید حذف شوند، نه فقط ته‌لیست بروند
  bool _isClosed(dynamic task) {
    final s = task['status'];
    return s == 'completed' ||
        s == 'approved' ||
        s == 'period_done' ||
        s == 'rejected' ||
        s == 'stopped';
  }

  DateTime? _dueDateOf(dynamic task) {
    final days = _daysRemaining(task);
    if (days == null) return null;
    final d = DateTime.now().add(Duration(days: days));
    return DateTime(d.year, d.month, d.day);
  }

  // 🔧 بازه‌ی روزهایِ نوارِ تقویمِ اسکرول‌شونده: ۶۰ روز قبل تا ۶۰ روز بعد از امروز
  List<DateTime> _dayWindow() {
    final today = DateTime.now();
    final base = DateTime(today.year, today.month, today.day);
    return List.generate(
      _dayWindowRadius * 2 + 1,
      (i) => base.add(Duration(days: i - _dayWindowRadius)),
    );
  }

  int _countThisMonth() {
    final todayJ = Jalali.now();
    return _tasks.where((t) {
      if (_isDone(t)) return false;
      final days = _daysRemaining(t);
      if (days == null) return false;
      final due = Jalali.fromDateTime(DateTime.now().add(Duration(days: days)));
      return due.year == todayJ.year && due.month == todayJ.month;
    }).length;
  }

  int _countThisWeek() {
    final today = DateTime.now();
    final todayJ = Jalali.fromDateTime(today);
    final weekStart = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(Duration(days: todayJ.weekDay - 1));
    final weekEnd = weekStart.add(const Duration(days: 6));
    return _tasks.where((t) {
      if (_isDone(t)) return false;
      final days = _daysRemaining(t);
      if (days == null) return false;
      final due = DateTime.now().add(Duration(days: days));
      final dd = DateTime(due.year, due.month, due.day);
      return !dd.isBefore(weekStart) && !dd.isAfter(weekEnd);
    }).length;
  }

  int _countTomorrow() {
    return _tasks.where((t) {
      if (_isDone(t)) return false;
      return _daysRemaining(t) == 1;
    }).length;
  }

  // 🔧 طبق درخواست (مثلِ نسخه‌ی وب — applyFilter در dashboard-user.php):
  // ترتیب بر اساسِ موعدِ مؤثر (TF.effectiveDue) از قدیم به جدید؛ کارهایِ
  // بی‌موعد آخرِ لیست. ترتیبِ کارهایِ هم‌تاریخ همان ترتیبِ سرور می‌ماند
  // (sortِ جاوااسکریپت پایدار است، sortِ دارت نه — برای همین ایندکس هم مقایسه می‌شود)
  List<dynamic> get _filteredTasks {
    final list = _unsortedFilteredTasks;
    final indexed = List.generate(list.length, (i) => (i, list[i]));
    indexed.sort((a, b) {
      // 🔧 طبق درخواست: اول کارهایِ «در انتظار تأیید» یا «درخواست تمدید
      // موعد»، بعد بقیه — هر گروه به ترتیبِ تاریخ
      final wa = taskAwaitsDecision(a.$2) ? 0 : 1;
      final wb = taskAwaitsDecision(b.$2) ? 0 : 1;
      if (wa != wb) return wa.compareTo(wb);
      final da = taskEffectiveDue(a.$2) ?? '9999-99-99';
      final db = taskEffectiveDue(b.$2) ?? '9999-99-99';
      final cmp = da.compareTo(db);
      return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
    });
    return indexed.map((e) => e.$2).toList();
  }

  List<dynamic> get _unsortedFilteredTasks {
    // 🔧 وقتی روزی از نوارِ تقویم انتخاب شده، اولویت با همان روز است —
    // فیلترهای همه/امروز/عقب‌افتاده در این حالت غیرفعال (خاموش) می‌شوند
    if (_selectedDay != null) {
      final sel = _selectedDay!;
      return _tasks.where((t) {
        if (_isClosed(t)) return false;
        final due = _dueDateOf(t);
        return due != null &&
            due.year == sel.year &&
            due.month == sel.month &&
            due.day == sel.day;
      }).toList();
    }
    // تبِ «منتخب» فقط کارهایِ ستاره‌دار؛ فیلترها رویِ همان اعمال می‌شوند
    final base = _tab == 1
        ? _tasks.where((t) => StarredTasksPreference.isStarred(t['id']))
        : _tasks;
    if (_filter == 'امروز') {
      return base.where((t) => taskIsDueToday(t)).toList();
    }
    if (_filter == 'عقب افتاده') {
      return base.where((t) => taskIsOverdue(t)).toList();
    }
    return base.where((t) => !_isClosed(t)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    // 🔧 طبق درخواست: سبکِ گلس‌مورفیسم (فقط داشبورد) — پس‌زمینه‌ی بنفشِ
    // کم‌رنگ با لکه‌هایِ رنگیِ نرم که از پشتِ کارت‌هایِ شیشه‌ای مات دیده می‌شوند.
    // BackdropGroup: همه‌ی blurها یک‌جا حساب می‌شوند (کارایی بهتر در لیست)
    return BackdropGroup(
      // پس‌زمینه (DashGlassBackground) را پوسته (main_shell) پشتِ کلِ صفحه می‌کشد
      child: _buildBody(c),
    );
  }

  Widget _buildBody(AppColors c) {
    return Container(
      color: Colors.transparent,
      child: _isLoading
          ? Center(child: CircularProgressIndicator(color: c.primary))
          : SafeArea(
              bottom: false,
              child: RefreshIndicator(
                color: c.primary,
                onRefresh: _loadData,
                child: SingleChildScrollView(
                  controller: _pageScrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    4,
                    20,
                    bottomNavClearance(context),
                  ),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: ConnectivityService.instance.isOnline,
                    builder: (context, online, _) {
                      final hasNothingToShow =
                          !online && !_isOfflineData && _tasks.isEmpty;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: hasNothingToShow
                            ? [_buildOfflineEmptyState(c)]
                            : [
                                _buildCalendarStrip(c),
                                const SizedBox(height: 24),
                                PlanGate(
                                  feature: PlanFeature.dailyPlan,
                                  label: 'برنامه کاری',
                                  child: _buildScheduleCards(c),
                                ),
                                const SizedBox(height: 24),
                                _buildTaskListHeader(c),
                                const SizedBox(height: 14),
                                // 🔧 فیلترِ «منتخب» (ستاره) محلیِ گوشی است، نه
                                // داده‌ای که با _loadData می‌آید — پس خودِ لیست
                                // باید مستقیماً به تغییرش گوش بدهد تا با زدنِ
                                // ستاره از جزئیاتِ کار، همین‌جا هم فوری به‌روز شود
                                ValueListenableBuilder<Set<String>>(
                                  valueListenable:
                                      StarredTasksPreference.idsNotifier,
                                  builder: (context, _, _) => Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: _buildTaskList(c),
                                  ),
                                ),
                              ],
                      );
                    },
                  ),
                ),
              ),
            ),
    );
  }

  // ── حالتی که هنوز هیچ کشی نداریم و آفلاین هم هستیم ──
  Widget _buildOfflineEmptyState(AppColors c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 60),
      child: Center(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: c.borderSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.wifi_off_rounded, size: 36, color: c.textMuted),
            ),
            const SizedBox(height: 12),
            Text(
              'شما آفلاین هستید',
              style: TextStyle(
                color: c.textStrong,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'هنوز داده‌ای برای نمایش آفلاین ذخیره نشده',
              style: TextStyle(color: c.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  // ── نوار تقویم بالای صفحه — طبق عکسِ ارسالی: همیشه ۵ روز دیده
  // می‌شود (۲ قبل + وسط + ۲ بعد)، با اسکرول روزِ وسط عوض/بزرگ می‌شود؛
  // با ضربه یا تسویه‌شدنِ اسکرول روی یک روز، لیستِ کارها بر همان روز
  // فیلتر می‌شود ──
  Widget _buildCalendarStrip(AppColors c) {
    final days = _dayWindow();
    // 🔧 این ValueListenableBuilder کوچک است تا حینِ اسکرولِ تقویم فقط
    // همین نوار دوباره بسازد، نه کلِ صفحه (شاملِ لیستِ کارها و دکمه‌ی
    // فیلترِ «همه» که پایین‌تر است و قبلاً با هر فریمِ اسکرول می‌پرید)
    return ValueListenableBuilder<double>(
      valueListenable: _dayPageValue,
      builder: (context, dayPageValue, _) {
        final centerIndex = dayPageValue.round().clamp(0, days.length - 1);
        final centerJ = Jalali.fromDateTime(days[centerIndex]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              toPersianDigits('${_months[centerJ.month - 1]} ${centerJ.year}'),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: c.textMuted,
              ),
            ),
            // const SizedBox(height: 10),
            SizedBox(
              height: 66,
              // 🔧 طبق درخواست: اعمالِ روزِ انتخاب‌شده/فیلتر فقط وقتی اسکرول
              // واقعاً می‌ایستد — نه با onPageChanged که با عبور از هر روزِ
              // میانی هم فایر می‌شد و با setStateِ کلِ صفحه چیپِ «همه» را
              // مدام فعال/غیرفعال می‌کرد (همان «پریدن»)
              child: NotificationListener<ScrollEndNotification>(
                onNotification: (notification) {
                  final page = _dayPageController.page?.round();
                  if (page != null) {
                    setState(() {
                      _selectedDay = days[page];
                      _tab = 0;
                      _filterAll = null;
                    });
                    _scrollPageToTopIfNeeded();
                  }
                  return false;
                },
                child: PageView.builder(
                  controller: _dayPageController,
                  itemCount: days.length,
                  itemBuilder: (context, i) {
                    final d = days[i];
                    final j = Jalali.fromDateTime(d);
                    final now = DateTime.now();
                    final isToday =
                        d.year == now.year &&
                        d.month == now.month &&
                        d.day == now.day;
                    // 🔧 فاصله‌ی زنده از مرکزِ ویوپورت (۰ = دقیقاً وسط) — برایِ
                    // انیمیشنِ نرمِ بزرگ/کوچک‌شدن حین خودِ اسکرول (نه فقط بعد از تسویه)
                    final distance = (i - dayPageValue).abs().clamp(0.0, 1.0);
                    final numberSize = 26 - (26 - 15) * distance;
                    final weekdaySize = 12 - (12 - 10) * distance;
                    final isCenter = distance < 0.05;
                    return GestureDetector(
                      onTap: () => _dayPageController.animateToPage(
                        i,
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOut,
                      ),
                      behavior: HitTestBehavior.opaque,
                      // 🔧 طبق درخواست: روزِ وسط در یک کادرِ سفید با سایه‌ی نرم؛
                      // با اسکرول، کادر نرم محو/ظاهر می‌شود
                      child: Container(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: dashGlassDecoration(
                          context,
                          radius: 18,
                          opacity: (1 - distance).clamp(0.0, 1.0),
                          small: true,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              toPersianDigits(j.day),
                              style: TextStyle(
                                fontSize: numberSize,
                                fontWeight: isCenter
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isCenter
                                    ? c.textStrong
                                    : c.textMuted.withValues(alpha: 0.55),
                              ),
                            ),
                            // const SizedBox(height: 1),
                            Text(
                              _weekdays[j.weekDay - 1],
                              style: TextStyle(
                                fontSize: weekdaySize,
                                fontWeight: isCenter
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: isCenter
                                    ? (isToday ? c.primary : c.textStrong)
                                    : c.textMuted.withValues(alpha: 0.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  // ── ردیف «برنامه کاری» (این ماه/این هفته/فردا) ──
  Widget _buildScheduleCards(AppColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'برنامه کاری',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: c.textStrong,
          ),
        ),
        const SizedBox(height: 12),
        // 🔧 اصلاح: جای «این ماه» و «فردا» عوض شد
        // 🔧 طبق درخواست: این ۳ کارت حالا قابل‌کلیک‌اند و مودالِ
        // برنامه‌ی مربوطه را باز می‌کنند
        Row(
          children: [
            Expanded(
              child: _scheduleCard(
                c: c,
                count: _countTomorrow(),
                label: 'فردا',
                color: c.primary,
                onTap: () => showTomorrowPlanModal(
                  context,
                  tasks: _tasks,
                  onSeeAll: _goToTasksTab,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _scheduleCard(
                c: c,
                count: _countThisWeek(),
                label: 'این هفته',
                color: const Color(0xFFF59E0B),
                onTap: () => showWeekPlanModal(
                  context,
                  tasks: _tasks,
                  onSeeAll: _goToTasksTab,
                  onDaySelected: _selectDay,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _scheduleCard(
                c: c,
                count: _countThisMonth(),
                label: 'این ماه',
                color: const Color(0xFF3B82F6),
                onTap: () => showMonthPlanModal(
                  context,
                  tasks: _tasks,
                  onSeeAll: _goToTasksTab,
                  onDaySelected: _selectDay,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _scheduleCard({
    required AppColors c,
    required int count,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: GlassBox(
        radius: 20,
        tint: color,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Column(
          children: [
            Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Icon(Icons.calendar_month_rounded, color: color, size: 30),
                Positioned(
                  top: -8,
                  right: -8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    constraints: const BoxConstraints(minWidth: 20),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      toPersianDigits(count),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: c.textStrong,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── هدر لیست کار: عنوان «همه کارها» در یک ردیف، فیلترها در ردیفِ بعد ──
  // 🔧 طبق درخواست: چون ۴ چیپ کنارِ عنوان جا نمی‌شد، عنوان و چیپ‌ها به
  // دو ردیفِ جدا تقسیم شدند
  Widget _buildTaskListHeader(AppColors c) {
    final starredTab = _tab == 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 🔧 طبق درخواست: دو تب به‌جایِ عنوانِ «همه کارها»
        Row(
          children: [
            _tabLabel(c, 'همه کارها', 0),
            const SizedBox(width: 4),
            _tabPin(c, DashboardTabPin.mine),
            const SizedBox(width: 18),
            _tabLabel(c, 'منتخب', 1),
            const SizedBox(width: 4),
            _tabPin(c, DashboardTabPin.starred),
          ],
        ),
        const SizedBox(height: 10),
        // 🔧 طبق درخواست: چپ‌چین — centerEnd در راست‌به‌چپ یعنی چپ
        Align(
          alignment: AlignmentDirectional.centerEnd,
          // هر فیلتر یک سنجاقِ پین دارد — پینِ هر تب جداست و با بازشدنِ
          // دوباره‌ی اپ، پیش‌فرضِ همان تب می‌ماند (محلی و دائمی روی گوشی)
          child: ValueListenableBuilder<String?>(
            valueListenable: starredTab
                ? DashboardFilterPinPreference.starredPinnedNotifier
                : DashboardFilterPinPreference.pinnedNotifier,
            builder: (context, pinned, _) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _filterChip(c, 'همه', pinned),
                const SizedBox(width: 8),
                _filterChip(c, 'امروز', pinned),
                const SizedBox(width: 8),
                _filterChip(c, 'عقب افتاده', pinned),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // 🔧 طبق درخواست: پینِ تب، مشترک با وب (DashboardTabPin)
  Widget _tabPin(AppColors c, String key) {
    return ValueListenableBuilder<String>(
      valueListenable: DashboardTabPin.notifier,
      builder: (context, pinned, _) {
        final isPinned = pinned == key;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            final saved = await DashboardTabPin.toggle(key);
            if (!saved) AppSnack.error('خطا', 'پین ذخیره نشد');
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 9),
            child: Icon(
              isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              size: 14,
              color: isPinned ? const Color(0xFFF59E0B) : c.textMuted,
            ),
          ),
        );
      },
    );
  }

  Widget _tabLabel(AppColors c, String label, int index) {
    final selected = _tab == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() {
        _tab = index;
        _tabTouched = true;
        // جابه‌جاییِ تب، انتخابِ روزِ خاص را لغو می‌کند
        _selectedDay = null;
        _filter ??= 'همه';
      }),
      // 🔧 طبق درخواست: اندازه‌ی فونت مثلِ عنوانِ «برنامه کاری» (۱۶) و خطِ
      // بنفشِ زیرِ تبِ فعال دقیقاً هم‌عرضِ خودِ متن
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: selected ? c.textStrong : c.textMuted,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 150),
              opacity: selected ? 1 : 0,
              child: Container(
                height: 3,
                decoration: BoxDecoration(
                  color: c.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(AppColors c, String label, String? pinned) {
    final selected = _filter == label;
    final isPinned = pinned == label;
    return GestureDetector(
      onTap: () => setState(() {
        _filter = label;
        // 🔧 انتخابِ یک فیلترِ ثابت، انتخابِ روزِ خاص را لغو می‌کند
        // (این دو حالت، همدیگر را نقض می‌کنند)
        _selectedDay = null;
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: dashGlassDecoration(
          context,
          radius: 12,
          small: true,
          borderColor: selected ? c.primary : null,
          tint: selected ? c.primary : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => DashboardFilterPinPreference.toggle(
                label,
                starredTab: _tab == 1,
              ),
              child: Icon(
                isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                size: 13,
                color: isPinned ? const Color(0xFFF59E0B) : c.textMuted,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? c.primary : c.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── لیست کارها ──
  List<Widget> _buildTaskList(AppColors c) {
    final tasks = _filteredTasks;
    if (tasks.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Center(
            child: Text(
              'کاری یافت نشد',
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
          ),
        ),
      ];
    }
    return tasks.map((t) => _taskRow(c, t)).toList();
  }

  Widget _taskRow(AppColors c, dynamic task) {
    final taskId = task['id'];
    return GestureDetector(
      onTap: () async {
        await Get.to(
          () =>
              TaskDetailPage(taskId: taskId, currentUserId: widget.user['id']),
        );
        // تازه‌سازیِ همان کار با AutoRefresh (برگشت از صفحه) انجام می‌شود
      },
      // 🔧 طبق درخواست: ناحیه‌ی لمسِ ستاره و سه‌نقطه بزرگ‌تر (۳۶×۴۰). فاصله‌ی
      // داخلیِ کارت به‌همان اندازه کم شده تا ظاهرِ کارت تغییری نکند
      child: GlassBox(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(4),
        radius: 18,
        // 🔧 طبق درخواست: عنوان + نشان‌ها + سه‌نقطه همه در ردیفِ اول؛
        // موعدِ انجام زیرِ همین ردیف، سمتِ چپ (زیرِ بج‌هایِ وضعیت) می‌آید —
        // دقیقاً هم‌راستا با کارتِ صفحه‌ی «کارها»
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // 🔧 طبق درخواست: ستاره‌ی «منتخب» کنارِ عنوان (مثلِ جزئیاتِ
                // کار) — با لمس، کار منتخب/غیرمنتخب می‌شود؛ لیست با
                // ValueListenableBuilderِ بالاتر خودکار تازه می‌شود
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => StarredTasksPreference.toggle(taskId),
                  child: SizedBox(
                    width: 36,
                    height: 40,
                    child: Icon(
                      StarredTasksPreference.isStarred(taskId)
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 20,
                      color: StarredTasksPreference.isStarred(taskId)
                          ? const Color(0xFFF5B94D)
                          : c.textMuted,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    task['title'] ?? '',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.textStrong,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final b in badgesForTask(task)) ...[
                      taskBadgeChip(icon: b.$1, label: b.$2, color: b.$3),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showTaskQuickActionsSheet(
                    context,
                    task: task,
                    // AutoRefresh پس از عملیات فقط همان کار را تازه می‌کند
                    onChanged: () {},
                  ),
                  child: SizedBox(
                    width: 36,
                    height: 40,
                    child: Icon(
                      Icons.more_vert_rounded,
                      color: c.textMuted,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
            // 🔧 ردیفِ موعد زیرِ بج‌ها: ۱۰ پیکسل بالاتر (جبرانِ بلندیِ ناحیه‌ی
            // لمس) و ۱۰ پیکسل تو، تا جایش مثلِ قبل بماند
            Transform.translate(
              offset: const Offset(0, -10),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: taskDueRow(c, task, trailingIconWidth: 32),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
