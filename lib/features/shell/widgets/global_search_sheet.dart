import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/task_labels.dart';
import '../../../core/utils/task_search.dart';
import '../../tasks/task_detail_page.dart';
import '../../tasks/widgets/task_quick_actions_sheet.dart';
import '../../../core/widgets/app_snack.dart';
import '../../../core/widgets/glass.dart';

/// کادرِ جستجویِ سراسری — با دکمه‌ی «فلش رو به بالا»ی شناور در همه‌ی
/// صفحات باز می‌شود. بین «کارها» و «اعلامیه‌ها» جستجو می‌کند (داده‌ی
/// خودش را مستقل از صفحه‌ی جاری می‌گیرد، چون این دکمه در پوسته‌ی اصلی
/// است، نه داخل یک تبِ خاص).
///
/// 🔧 توجه: فیلتر «فرآیندهای جاری» که در طرح اولیه بود، فعلاً کنار
/// گذاشته شده چون هیچ داده‌ی معادلی در اپ نداریم.
Future<void> showGlobalSearchSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    // 🔧 طبق درخواست (۱۴۰۵/۰۹/۲۱): پشتِ همه‌ی شیت‌ها فقط تاریک شود، نه تار —
    // barrierِ پیش‌فرضِ مودال (تم: bottomSheetTheme.modalBarrierColor)
    builder: (ctx) => Stack(
      children: [
        // پس‌زمینه‌ی مات‌شده — با ضربه هم بسته می‌شود، مثل بیرونِ کادر
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.of(ctx).pop(),
            child: const SizedBox.expand(),
          ),
        ),
        const _GlobalSearchSheet(),
      ],
    ),
  );
}

class _GlobalSearchSheet extends StatefulWidget {
  const _GlobalSearchSheet();

  @override
  State<_GlobalSearchSheet> createState() => _GlobalSearchSheetState();
}

class _GlobalSearchSheetState extends State<_GlobalSearchSheet> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  String _query = '';
  String _filter = 'کارها'; // پیش‌فرض مثل طرح
  bool _isLoading = true;

  List<dynamic> _tasks = [];
  List<dynamic> _notifications = [];

  // 🔧 اصلاح: جستجویِ کارها — طبقِ وب، باید در کلِ کارهایِ سازمان بگردد
  // اگر کاربر نقشِ ناظر/مدیر دارد (نه فقط کارهایِ خودش). این را با همان
  // endpointِ جستجویِ سراسریِ وب (api/search/global.php) انجام می‌دهیم که
  // دامنه‌ی دسترسی را خودِ سرور (بر اساسِ نقش) تعیین می‌کند — نه با
  // all-tasks.php، چون آن endpoint طبقِ پلن محدود به طلایی است، ولی خودِ
  // جستجو باید برایِ همه‌ی پلن‌ها باز بماند.
  Timer? _searchDebounce;
  List<dynamic>? _serverTaskResults;
  bool _serverSearching = false;

  // 🔧 طبق درخواست: کشیدنِ نوارِ بالا به بالا، کادر را تمام‌صفحه می‌کند و
  // فیلدِ متن فوکوس نمی‌گیرد تا صفحه‌کلید باز نشود
  bool _expanded = false;
  bool _settling = false;
  double? _dragHeight;
  double _dragDelta = 0;

  void _onHandleDragUpdate(
    DragUpdateDetails d, {
    required double half,
    required double full,
    required bool keyboardOpen,
  }) {
    _dragDelta += d.delta.dy;
    if (keyboardOpen) return;
    setState(() {
      _settling = false;
      final current = _dragHeight ?? (_expanded ? full : half);
      _dragHeight = (current - d.delta.dy).clamp(half, full);
    });
  }

  void _onHandleDragEnd(
    DragEndDetails d, {
    required double half,
    required double full,
    required bool keyboardOpen,
  }) {
    final velocity = d.primaryVelocity ?? 0;
    final delta = _dragDelta;
    final height = _dragHeight ?? (_expanded ? full : half);
    _dragDelta = 0;
    final pulledDown = delta > 40 || velocity > 300;
    // از حالتِ عادی یا با صفحه‌کلیدِ باز، کشیدن به پایین مثلِ قبل می‌بندد
    if (pulledDown && (!_expanded || keyboardOpen)) {
      Navigator.of(context).pop();
      return;
    }
    if (keyboardOpen) return;
    setState(() {
      if (velocity < -300) {
        _expanded = true;
      } else if (velocity > 300) {
        _expanded = false;
      } else {
        _expanded = height > (half + full) / 2;
      }
      _dragHeight = null;
      _settling = true;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([_fetchTasks(), _fetchNotifications()]);
      if (!mounted) return;
      setState(() {
        _tasks = results[0];
        _notifications = results[1];
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<List<dynamic>> _fetchTasks() async {
    try {
      final res = await ApiClient.dio.get('/api/tasks/my-tasks.php');
      final data = ApiClient.parseResponse(res.data);
      if (data['success'] == true) {
        final list = data['data']?['tasks'];
        return list is List ? list : [];
      }
    } catch (_) {}
    return [];
  }

  void _onQueryChanged(String v) {
    setState(() => _query = v);
    _searchDebounce?.cancel();
    final trimmed = v.trim();
    if (trimmed.length < 2) {
      // کوتاه‌تر از ۲ حرف: خودِ سرور هم خالی برمی‌گرداند؛ به فهرستِ محلی
      // (کارهایِ خودم) برمی‌گردیم تا تجربه‌ی تایپِ اول خالی نماند
      setState(() => _serverTaskResults = null);
      return;
    }
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => _searchTasksOnServer(trimmed),
    );
  }

  Future<void> _searchTasksOnServer(String query) async {
    setState(() => _serverSearching = true);
    try {
      final res = await ApiClient.dio.get(
        '/api/search/global.php',
        // 🔧 عیناً پارامترهایِ جستجویِ سراسریِ وب (pages/header.php)
        queryParameters: {
          'q': query,
          'types': 'task',
          'rank': 1,
          'sort': 'title',
        },
      );
      final data = ApiClient.parseResponse(res.data);
      if (!mounted || _query.trim() != query) return; // کوئری عوض شده
      if (data['success'] == true) {
        final list = data['results'];
        setState(() {
          _serverTaskResults = list is List ? list : [];
          _serverSearching = false;
        });
      } else {
        setState(() => _serverSearching = false);
      }
    } catch (_) {
      // خطای شبکه: به فیلترِ محلیِ کارهایِ خودم برمی‌گردیم (fallback)
      if (mounted) {
        setState(() {
          _serverTaskResults = null;
          _serverSearching = false;
        });
      }
    }
  }

  Future<List<dynamic>> _fetchNotifications() async {
    try {
      final res = await ApiClient.dio.get('/api/notifications/list.php');
      final data = ApiClient.parseResponse(res.data);
      if (data['success'] == true) {
        final list = data['notifications'];
        return list is List ? list : [];
      }
    } catch (_) {}
    return [];
  }

  /// شناسه‌ی کاری که اطلاعاتش برای باز شدنِ منویِ سه‌نقطه در حالِ دریافت است
  int? _menuLoadingId;

  /// 🔧 طبق درخواست: سه‌نقطه‌ی هر کار همان منویِ داشبورد را باز می‌کند.
  /// نتیجه‌ی جستجویِ سرور فقط عنوان دارد و گزینه‌های منو به وضعیت و مسئولِ کار
  /// وابسته‌اند؛ پس ردیفِ کاملِ همان کار از منبعِ داشبورد (my-tasks) گرفته
  /// می‌شود. اگر کار در فهرستِ کاربر نباشد، منو «عملیاتی موجود نیست» می‌گوید.
  Future<void> _openTaskMenu(dynamic task) async {
    if (_menuLoadingId != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final id = int.tryParse(task['id']?.toString() ?? '');
    if (id == null) return;
    bool same(dynamic t) => t['id']?.toString() == id.toString();

    dynamic full = task['status'] != null
        ? task
        : _tasks.where(same).firstOrNull;
    if (full == null) {
      setState(() => _menuLoadingId = id);
      try {
        final res = await ApiClient.dio.get(
          '/api/tasks/my-tasks.php',
          queryParameters: {'task_id': id},
        );
        final data = ApiClient.parseResponse(res.data);
        if (data['success'] != true) throw Exception();
        final list = data['data']?['tasks'];
        full = (list is List ? list.where(same).firstOrNull : null) ?? task;
      } catch (e) {
        AppSnack.error(
          'خطا',
          ApiClient.errorMessage(e, 'خطا در اتصال به سرور'),
        );
        return;
      } finally {
        if (mounted) setState(() => _menuLoadingId = null);
      }
    }
    if (!mounted) return;
    showTaskQuickActionsSheet(
      context,
      task: full,
      onChanged: _reloadAfterAction,
    );
  }

  /// پس از عملیات از منو، نتیجه‌های همین کادر هم تازه شوند
  void _reloadAfterAction() {
    if (!mounted) return;
    _load();
    final query = _query.trim();
    if (query.length >= 2) _searchTasksOnServer(query);
  }

  List<String> _notifFields(dynamic n) => [
    (n['title'] ?? '').toString(),
    (n['message'] ?? '').toString(),
  ];

  List<dynamic> get _results {
    if (_filter == 'کارها') {
      if (_query.trim().isEmpty) return _tasks.take(5).toList();
      // 🔧 اگر نتیجه‌ی سرور (کلِ کارهایِ قابل‌دسترسِ کاربر، طبقِ نقش) آماده
      // باشد، همان استفاده می‌شود؛ وگرنه (هنوز درحالِ بارگذاری یا خطا)
      // فیلترِ محلیِ قبلی روی کارهایِ خودم به‌عنوانِ fallback باقی می‌ماند
      // ترتیبِ سرور همان ترتیبِ وب است؛ دوباره مرتب نمی‌شود
      if (_serverTaskResults != null) return _serverTaskResults!;
      return rankTasksBySearch(
        _tasks.where((t) => taskMatchesQuery(t, _query)),
        _query,
      );
    }
    if (_query.trim().isEmpty) return _notifications.take(5).toList();
    return rankBySearch<dynamic>(
      _notifications.where((n) => searchMatches(_query, _notifFields(n))),
      _query,
      _notifFields,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom;
    final keyboardOpen = keyboard > 0;
    // 🔧 رفعِ خطای «bottom overflowed» و پنهان‌شدن زیرِ صفحه‌کلید: فاصله‌ی
    // صفحه‌کلید حالا «بیرونِ» DraggableScrollableSheet اعمال می‌شود، پس
    // ارتفاعِ کادر (کسری از فضای باقی‌مانده) خودش کوچک می‌شود و ستونِ
    // داخلش هرگز از جایش بیشتر نمی‌گیرد. وقتی صفحه‌کلید باز است، کادر
    // ۱۵٪ ارتفاعِ صفحه هم بالاتر از صفحه‌کلید می‌نشیند (عدد ۰.۱۵ پایین)
    // تا در گوشی‌هایی که صفحه‌کلیدشان کمی بالاتر می‌آید هم پنهان نشود.
    // فاصله‌ی اضافه‌ی کادر از صفحه‌کلید، به‌صورت کسری از ارتفاعِ صفحه. ۰ یعنی
    // کادر مستقیم روی صفحه‌کلید می‌نشیند؛ اگر در گوشی‌ای زیرِ صفحه‌کلید
    // رفت، عددی مثل ۰.۰۵ بگذارید.
    const liftFraction = 0.0;
    final lift = keyboardOpen ? mq.size.height * liftFraction : 0.0;
    // نوارِ وضعیتِ واقعی (مودال padding بالا را حذف می‌کند)
    final view = View.of(context);
    final statusBar = view.padding.top / view.devicePixelRatio;
    // 🔧 رفعِ پرشِ کیبورد: قبلاً با عوض‌شدنِ key، کلِ کادر (و فیلدِ متن)
    // هر بار ساخته و فوکوس گم می‌شد و کیبورد بلافاصله بسته می‌شد. حالا
    // درخت ثابت است و فقط ارتفاعِ کادر عوض می‌شود.
    final availableHeight = mq.size.height - keyboard - lift - statusBar - 8;
    final halfHeight = mq.size.height * 0.5;
    final fullHeight = mq.size.height - statusBar - 8;
    final sheetHeight = keyboardOpen
        ? availableHeight
        : _dragHeight ?? (_expanded ? fullHeight : halfHeight);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard + lift),
        child: AnimatedContainer(
          height: sheetHeight,
          duration: _settling
              ? const Duration(milliseconds: 220)
              : Duration.zero,
          curve: Curves.easeOut,
          onEnd: () => _settling = false,
          child: Builder(
            builder: (ctx) => GlassSheet(
              child: Container(
                decoration: BoxDecoration(
                  // 🔧 طبق M3، شیت پایین‌رونده باید سطحی مرتفع‌تر از bgPage باشد
                  color: Colors.transparent,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                ),
                child: Column(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: (d) => _onHandleDragUpdate(
                        d,
                        half: halfHeight,
                        full: fullHeight,
                        keyboardOpen: keyboardOpen,
                      ),
                      onVerticalDragEnd: (d) => _onHandleDragEnd(
                        d,
                        half: halfHeight,
                        full: fullHeight,
                        keyboardOpen: keyboardOpen,
                      ),
                      child: Column(
                        children: [
                          const SizedBox(height: 10),
                          Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: c.borderSoft,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                            child: Row(
                              children: [
                                GestureDetector(
                                  onTap: () => Navigator.of(context).pop(),
                                  child: Icon(
                                    Icons.close_rounded,
                                    color: c.textMuted,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    'جستجو',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: c.textStrong,
                                    ),
                                  ),
                                ),
                                const SizedBox(
                                  width: 24,
                                ), // موازنه با دکمه‌ی بستن
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        cursorWidth: 3,
                        controller: _controller,
                        onChanged: _onQueryChanged,
                        style: TextStyle(color: c.textStrong, fontSize: 15),
                        decoration: InputDecoration(
                          hintText: 'جستجوی وظیفه یا اطلاعیه',
                          hintStyle: TextStyle(
                            color: c.textMuted,
                            fontSize: 13,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: c.textMuted,
                          ),
                          suffixIcon: _query.isEmpty
                              ? null
                              : _serverSearching && _filter == 'کارها'
                              ? Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: c.primary,
                                    ),
                                  ),
                                )
                              : IconButton(
                                  icon: Icon(
                                    Icons.close_rounded,
                                    color: c.textMuted,
                                    size: 18,
                                  ),
                                  onPressed: () {
                                    _controller.clear();
                                    _searchDebounce?.cancel();
                                    setState(() {
                                      _query = '';
                                      _serverTaskResults = null;
                                    });
                                  },
                                ),
                          filled: true,
                          fillColor: c.surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 4,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          _chip(c, 'کارها'),
                          const SizedBox(width: 8),
                          _chip(c, 'اطلاعیه‌ها'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_query.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Row(
                          children: [
                            Icon(
                              Icons.access_time_rounded,
                              size: 15,
                              color: c.textMuted,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'پیشنهادات اخیر',
                              style: TextStyle(
                                fontSize: 12,
                                color: c.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: _isLoading
                          ? Center(
                              child: CircularProgressIndicator(
                                color: c.primary,
                              ),
                            )
                          : _buildResults(c, _scrollController),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(AppColors c, String label) {
    final selected = _filter == label;
    return GestureDetector(
      onTap: () => setState(() => _filter = label),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? c.primary : c.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : c.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _buildResults(AppColors c, ScrollController scrollController) {
    final results = _results;
    if (results.isEmpty) {
      return Center(
        child: Text(
          'نتیجه‌ای یافت نشد',
          style: TextStyle(color: c.textMuted, fontSize: 13),
        ),
      );
    }
    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: results.length,
      itemBuilder: (ctx, i) => _filter == 'کارها'
          ? _taskResultRow(c, results[i])
          : _notifResultRow(c, results[i]),
    );
  }

  Widget _taskResultRow(AppColors c, dynamic task) {
    // 🔧 نتیجه‌ی سرور وضعیت/اولویت ندارد ولی یک گزیده از توضیحاتِ منطبق
    // (snippet) می‌دهد؛ نتیجه‌ی محلی (کارهایِ خودم) وضعیت/اولویت دارد
    const sourceLabels = {'checklist': 'چک‌لیست: ', 'history': 'تاریخچه: '};
    final serverSnippet =
        (sourceLabels[task['snippet_source']] ?? '') +
        (task['snippet'] ?? '').toString();
    final subtitle = task['status'] != null
        ? _statusSubtitle(task)
        : serverSnippet;
    return _resultRow(
      c: c,
      icon: Icons.task_alt_rounded,
      title: task['title'] ?? '',
      subtitle: subtitle,
      onTap: () {
        Navigator.of(context).pop();
        Get.to(() => TaskDetailPage(taskId: task['id']));
      },
      onMore: () => _openTaskMenu(task),
      moreLoading:
          _menuLoadingId != null &&
          _menuLoadingId.toString() == task['id']?.toString(),
    );
  }

  String _statusSubtitle(dynamic task) {
    final status = task['status'];
    final priority = task['priority'];
    const priorityLabels = {
      'high': 'اولویت بالا',
      'medium': 'اولویت متوسط',
      'low': 'اولویت پایین',
    };
    final parts = [
      TaskLabels.statusLabel(status?.toString()),
      if (priorityLabels.containsKey(priority)) priorityLabels[priority]!,
    ].where((s) => s.isNotEmpty).toList();
    return parts.join(' • ');
  }

  Widget _notifResultRow(AppColors c, dynamic notif) {
    return _resultRow(
      c: c,
      icon: Icons.notifications_rounded,
      title: notif['title'] ?? '',
      subtitle: (notif['message'] ?? '').toString(),
      onTap: () {
        Navigator.of(context).pop();
        final taskId = int.tryParse(notif['related_id']?.toString() ?? '');
        if (notif['related_type'] == 'task' && taskId != null) {
          Get.to(() => TaskDetailPage(taskId: taskId));
        }
      },
    );
  }

  Widget _resultRow({
    required AppColors c,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    VoidCallback? onMore,
    bool moreLoading = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        // ناحیه‌ی لمسِ سه‌نقطه (۳۶×۴۰) تا نزدیکِ لبه‌ی ردیف می‌آید؛ فاصله‌ها
        // به‌همان اندازه کم شده‌اند تا ظاهرِ ردیف عوض نشود
        padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 5, 8),
        decoration: BoxDecoration(
          color: glassFieldFill(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: glassFieldBorder(context)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: c.iconAccent, size: 16),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.textStrong,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 11, color: c.textMuted),
                        // گزیده‌ی متنِ منطبق دو خط جا دارد (مثلِ نتایجِ گوگل)
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // فقط کارها منو دارند؛ ردیفِ اطلاعیه سه‌نقطه ندارد
            if (onMore != null) ...[
              const SizedBox(width: 1),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onMore,
                child: SizedBox(
                  width: 36,
                  height: 40,
                  child: Center(
                    child: moreLoading
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.primary,
                            ),
                          )
                        : Icon(
                            Icons.more_vert_rounded,
                            color: c.textMuted,
                            size: 18,
                          ),
                  ),
                ),
              ),
            ] else
              const SizedBox(width: 9),
          ],
        ),
      ),
    );
  }
}
