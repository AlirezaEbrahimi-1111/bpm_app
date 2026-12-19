import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_switch.dart';
import '../../core/theme/app_radius.dart';
import '../../core/utils/persian_number.dart';
import '../../core/utils/task_search.dart';
import '../../core/widgets/app_snack.dart';
import '../shell/widgets/app_bottom_nav.dart';
import '../../core/navigation/app_nav.dart';
import '../../core/widgets/glass.dart';

/// «نظارت بر روتین‌های فعال» — پورتِ pages/workflow-monitor.php برایِ
/// موبایل. آدرسِ داده دقیقاً همان API نسخه‌ی وب است:
///   GET  /api/workflows/list.php            فهرستِ همه‌ی نمونه‌های روتین
///   GET  /api/workflows/routines-list.php   فهرستِ قالب‌ها (برایِ فیلتر)
///   GET  /api/workflows/detail.php?id=      جزئیات + مراحل یک نمونه
///   POST /api/workflows/delete.php          حذفِ نرم {instance_id}
///   POST /api/workflows/restore.php         بازگردانی {instance_id}
///
/// 🔧 محدودیتِ عمدی: نسخه‌ی وب مراحلِ روتین را با یک نمودارِ گرافیکیِ
/// قابلِ‌کشیدن (drawflow.js) نشان می‌دهد — یک کتابخانه‌ی ترسیمِ فلوچارتِ
/// دسکتاپی که معادلِ موبایلی معنادار ندارد. به‌جایش این‌جا همان اطلاعات
/// (وضعیتِ هر مرحله، مسئول، مدت، تأخیر) به‌صورتِ یک تایم‌لاینِ عمودی
/// نشان داده می‌شود — از نظرِ محتوا کامل، فقط شکلِ نمایش ساده‌تر است.
/// جزئیاتِ یک روتین از بیرونِ صفحه‌ی نظارت (مثلاً اعلانِ «روتین تکمیل شد»).
/// دکمه‌ی حذف فقط در خودِ صفحه‌ی نظارت است.
void showWorkflowDetailSheet(dynamic instanceId) {
  Get.bottomSheet(
    _WorkflowDetailSheet(
      instanceId: instanceId,
      onDeleted: () {},
      allowDelete: false,
    ),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
  );
}

class WorkflowMonitorPage extends StatefulWidget {
  const WorkflowMonitorPage({super.key});

  @override
  State<WorkflowMonitorPage> createState() => _WorkflowMonitorPageState();
}

const _statusLabels = {
  'in_progress': 'جاری',
  'delayed': 'دارای تأخیر',
  'completed': 'تکمیل شده',
  'cancelled': 'لغو شده',
};
const _stepStatusLabels = {
  'completed': 'تکمیل شده',
  'active': 'در حال انجام',
  'delayed': 'تأخیر',
  'pending': 'در انتظار',
};

Color _statusColor(AppColors c, String s) {
  switch (s) {
    case 'in_progress':
      return c.info;
    case 'delayed':
      return c.danger;
    case 'completed':
      return c.success;
    case 'cancelled':
      return c.textMuted;
    default:
      return c.textMuted;
  }
}

class _WorkflowMonitorPageState extends State<WorkflowMonitorPage> {
  /// 🔧 ارتفاعِ دکمه‌هایِ «فیلتر»، «پاک‌سازی» و «اعمال فیلتر» (پیکسل) —
  /// برایِ بلندتر/کوتاه‌تر کردنِ هر سه، فقط همین عدد را عوض کنید
  static const double _buttonHeight = 52;

  bool _isLoading = true;
  String? _error;
  List<dynamic> _workflows = [];
  List<dynamic> _routines = [];

  String _filter =
      'active'; // all|active|delayed|completed|cancelled («جاری» = در حال اجرا + دارای تأخیر)
  String? _creatorId; // فیلتر ایجادکنندهٔ روتین
  String? _routineId;
  // 🔧 طبق درخواست (مثلِ وب — فیلترِ «واحد»): واحدِ مرحله‌ی فعلیِ روتین
  // (current_section)، فهرست از activity-sections.php
  List<dynamic> _sections = [];
  String? _sectionKey;
  bool _onlyMine = false;
  String _query = '';

  // 🔧 سرعت: اول فقط موارد باز می‌آیند (۹۴٪ داده بسته‌شده است)؛ بسته‌شده‌ها
  // فقط وقتی کاربر فیلترش را بزند
  bool _closedLoaded = false;
  bool _closedLoading = false;
  bool _closedFailed = false;
  int _loadSeq = 0;
  Map? _stats; // آمار کل از سرور (همه، نه فقط جاری‌ها)
  List<dynamic> _creatorRows = []; // ایجادکننده‌های همه‌ی روتین‌ها

  bool get _needsClosed => _filter != 'active' && _filter != 'delayed';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() {
      _isLoading = true;
      _closedLoaded = _closedLoading = _closedFailed = false;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ApiClient.dio.get(
          '/api/workflows/list.php',
          queryParameters: {'scope': 'open'},
        ),
        ApiClient.dio.get('/api/workflows/routines-list.php'),
      ]);
      if (!mounted || seq != _loadSeq) return;
      final data = results[0].data;
      if (data['success'] == true) {
        setState(() {
          _workflows = data['workflows'] as List? ?? [];
          _stats = data['stats'] as Map?;
          _creatorRows = data['creators'] as List? ?? [];
          _isLoading = false;
          // سرورِ قدیمی scope را نمی‌شناسد و همه را می‌دهد
          _closedLoaded = data['scope'] == null;
        });
        _ensureClosed();
      } else {
        setState(() {
          _error = data['message']?.toString() ?? 'خطا در دریافت روتین‌ها';
          _isLoading = false;
        });
      }
      final routinesData = results[1].data;
      if (routinesData['success'] == true) {
        _routines = routinesData['routines'] as List? ?? [];
      }
      _loadSections();
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = ApiClient.errorMessage(e, 'خطا در اتصال به سرور');
        _isLoading = false;
      });
    }
  }

  Future<void> _loadClosed() async {
    if (_closedLoaded || _closedLoading) return;
    final seq = _loadSeq;
    setState(() {
      _closedLoading = true;
      _closedFailed = false;
    });
    try {
      final res = await ApiClient.dio.get(
        '/api/workflows/list.php',
        queryParameters: {'scope': 'closed'},
      );
      if (!mounted || seq != _loadSeq) return;
      if (res.data['success'] != true) throw Exception('closed');
      final closed = res.data['workflows'] as List? ?? [];
      final openIds = {for (final x in _workflows) x['id'].toString()};
      setState(() {
        _workflows = [
          ..._workflows,
          ...closed.where((x) => !openIds.contains(x['id'].toString())),
        ];
        _closedLoaded = true;
        _closedLoading = false;
      });
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _closedLoading = false;
        _closedFailed = true;
      });
    }
  }

  /// بعد از تغییر فیلتر: اگر فیلتر موارد بسته‌شده را هم می‌خواهد، بیاورشان
  void _ensureClosed() {
    if (_needsClosed) _loadClosed();
  }

  /// خطِ وضعیتِ موارد بسته‌شده (در حال آمدن / خطا)؛ null = چیزی برای نمایش نیست
  Widget? _closedHint(AppColors c) {
    if (!_needsClosed || (!_closedLoading && !_closedFailed)) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: _closedLoading
            ? [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: c.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'در حال بارگذاری روتین‌های بسته‌شده…',
                  style: TextStyle(fontSize: 12.5, color: c.textMuted),
                ),
              ]
            : [
                Text(
                  'روتین‌های بسته‌شده بارگذاری نشد',
                  style: TextStyle(fontSize: 12.5, color: c.textMuted),
                ),
                TextButton(
                  onPressed: _loadClosed,
                  child: const Text('تلاش دوباره'),
                ),
              ],
      ),
    );
  }

  // جدا و بی‌صدا — اگر نیامد، فقط فیلترِ «واحد» نمایش داده نمی‌شود
  Future<void> _loadSections() async {
    try {
      final res = await ApiClient.dio.get(
        '/api/organization/activity-sections.php',
      );
      if (res.data['success'] == true && mounted) {
        setState(() => _sections = res.data['sections'] as List? ?? []);
      }
    } catch (_) {}
  }

  List<dynamic> get _filtered {
    var list = _workflows;
    if (_filter == 'active') {
      list = list
          .where(
            (w) => w['status'] == 'in_progress' || w['status'] == 'delayed',
          )
          .toList();
    } else if (_filter != 'all') {
      list = list.where((w) => w['status'] == _filter).toList();
    }
    if (_routineId != null) {
      list = list
          .where((w) => w['workflow_id']?.toString() == _routineId)
          .toList();
    }
    if (_sectionKey != null) {
      list = list
          .where((w) => w['current_section']?.toString() == _sectionKey)
          .toList();
    }
    if (_creatorId != null) {
      list = list
          .where((w) => w['created_by']?.toString() == _creatorId)
          .toList();
    }
    if (_onlyMine) {
      final myId = ApiClient.currentUserId;
      list = list
          .where((w) => w['created_by']?.toString() == myId?.toString())
          .toList();
    }
    if (_query.trim().isNotEmpty) {
      final q = normalizeSearchText(_query);
      list = rankBySearch<dynamic>(
        list.where(
          (w) =>
              searchMatches(_query, [(w['title'] ?? '').toString()]) ||
              w['id'].toString() == q,
        ),
        _query,
        (w) => [(w['title'] ?? '').toString()],
        exactKey: (w) => w['id'].toString(),
      );
    }
    return list;
  }

  int _countStatus(String status) =>
      _workflows.where((w) => w['status'] == status).length;

  /// عددِ کارت‌ها از آمارِ سرور؛ fallback فقط برای سرورِ قدیمی (فهرستِ کامل)
  int _stat(String key, int Function() fallback) =>
      int.tryParse(_stats?[key]?.toString() ?? '') ?? fallback();

  // مثلِ وب: parseInt(w.progress) || 0 — پیشرفت ممکن است رشته باشد
  int get _avgProgress {
    if (_workflows.isEmpty) return 0;
    final sum = _workflows.fold<num>(
      0,
      (s, w) => s + (num.tryParse(w['progress']?.toString() ?? '') ?? 0),
    );
    return (sum / _workflows.length).round();
  }

  Future<void> _confirmDelete(dynamic w) async {
    final c = AppColors.of(context);
    final ok = await Get.dialog<bool>(
      GlassDialog(
        child: AlertDialog(
          title: Text(
            'حذف روتین',
            style: TextStyle(color: c.textStrong, fontSize: 15),
          ),
          content: Text(
            '«${w['title'] ?? ''}» حذف شود؟ این کار قابل بازگشت است.',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => AppNav.back(result: false),
              child: const Text('انصراف'),
            ),
            TextButton(
              onPressed: () => AppNav.back(result: true),
              child: Text('حذف', style: TextStyle(color: c.danger)),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final res = await ApiClient.dio.post(
        '/api/workflows/delete.php',
        data: {'instance_id': w['id']},
      );
      final data = res.data;
      if (data['success'] == true) {
        AppSnack.success(
          '🗑️ حذف شد',
          'روتین حذف شد',
          // دکمه‌ی «بازگردانی» دارد — مثلِ «حذف شد»ِ کار، ۵ ثانیه
          duration: const Duration(seconds: 5),
          mainButton: TextButton(
            onPressed: () => _restore(w['id']),
            child: const Text(
              'بازگردانی',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        );
        _load();
      } else {
        AppSnack.error('خطا', data['message']?.toString() ?? 'خطا در حذف');
      }
    } catch (_) {
      AppSnack.error('خطا', 'خطا در اتصال به سرور');
    }
  }

  Future<void> _restore(dynamic id) async {
    try {
      final res = await ApiClient.dio.post(
        '/api/workflows/restore.php',
        data: {'instance_id': id},
      );
      final data = res.data;
      if (data['success'] == true) {
        AppSnack.success('✅ بازگردانده شد', 'روتین بازگردانی شد');
        _load();
      } else {
        AppSnack.error(
          'خطا',
          data['message']?.toString() ?? 'خطا در بازگردانی',
        );
      }
    } catch (_) {
      AppSnack.error('خطا', 'خطا در اتصال به سرور');
    }
  }

  void _openDetail(dynamic w) {
    Get.bottomSheet(
      _WorkflowDetailSheet(instanceId: w['id'], onDeleted: _load),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AppShellOverlays(
      child: Stack(
        children: [
          // 🔧 طبق درخواست: گلس‌مورفیسم با همان پس‌زمینه‌ی ثابتِ داشبورد
          const Positioned.fill(child: DashGlassBackground()),
          Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              centerTitle: true,
              iconTheme: IconThemeData(color: c.textStrong),
              title: Text(
                'نظارت بر روتین‌های فعال',
                style: TextStyle(
                  color: c.textStrong,
                  fontWeight: FontWeight.bold,
                  fontSize: 14.5,
                ),
              ),
              leading: IconButton(
                icon: Transform.rotate(
                  angle: math.pi,
                  child: const Icon(Icons.arrow_forward_ios_rounded, size: 20),
                ),
                onPressed: () => AppNav.back(),
              ),
            ),
            body: BackdropGroup(
              child: _isLoading
                  ? Center(child: CircularProgressIndicator(color: c.primary))
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 48,
                              color: c.textMuted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: c.textMuted),
                            ),
                            const SizedBox(height: 16),
                            TextButton(
                              onPressed: _load,
                              child: const Text('تلاش مجدد'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      color: c.primary,
                      onRefresh: _load,
                      child: Builder(
                        builder: (context) {
                          final items = _filtered;
                          final hint = _closedHint(c);
                          final header = <Widget>[
                            // 🔧 طبق درخواست (مثلِ وب — stats-grid): چهار کارت، آمار از
                            // روی همان فهرستِ کامل (loadStats/updateAvgProgress وب)
                            Row(
                              children: [
                                Expanded(
                                  child: _statCard(
                                    c,
                                    icon: Icons.timelapse_rounded,
                                    tint: const Color(0xFF2563EB),
                                    label: 'جاری',
                                    // همان فرمول فیلتر «جاری»
                                    value: toPersianDigits(
                                      _stat(
                                        'active',
                                        () =>
                                            _countStatus('in_progress') +
                                            _countStatus('delayed'),
                                      ),
                                    ),
                                    filterKey: 'active',
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _statCard(
                                    c,
                                    icon: Icons.warning_amber_rounded,
                                    tint: const Color(0xFFEF4444),
                                    label: 'دارای تأخیر',
                                    value: toPersianDigits(
                                      _stat(
                                        'delayed',
                                        () => _countStatus('delayed'),
                                      ),
                                    ),
                                    filterKey: 'delayed',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: _statCard(
                                    c,
                                    icon: Icons.check_circle_outline_rounded,
                                    tint: const Color(0xFF1B7B39),
                                    label: 'تکمیل شده',
                                    value: toPersianDigits(
                                      _stat(
                                        'completed',
                                        () => _countStatus('completed'),
                                      ),
                                    ),
                                    filterKey: 'completed',
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _statCard(
                                    c,
                                    icon: Icons.trending_up_rounded,
                                    tint: const Color(0xFFF59E0B),
                                    label: 'میانگین پیشرفت',
                                    value: toPersianDigits(
                                      '${_stat('avg_progress', () => _avgProgress)}٪',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              cursorWidth: 3,
                              onChanged: (v) => setState(() => _query = v),
                              style: TextStyle(
                                color: c.textStrong,
                                fontSize: 15,
                              ),
                              decoration: InputDecoration(
                                hintText: 'جستجو بر اساس عنوان یا شناسه...',
                                hintStyle: TextStyle(
                                  color: c.textMuted,
                                  fontSize: 13,
                                ),
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  color: c.textMuted,
                                ),
                                filled: true,
                                fillColor: glassFieldFill(context),
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: glassFieldBorder(context),
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: glassFieldBorder(context),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: c.primary,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            // 🔧 طبق درخواست (مثلِ صفحه‌ی «کارها»): همه‌ی فیلترها داخلِ
                            // یک bottom sheet — وضعیت، روتین، واحد، ایجادکننده، روتین‌های من
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () => _showFilterSheet(c),
                                icon: Icon(
                                  Icons.tune_rounded,
                                  size: 18,
                                  color: c.primary,
                                ),
                                label: Text(
                                  _hasActiveFilters ? 'فیلتر (فعال)' : 'فیلتر',
                                  style: TextStyle(
                                    color: c.primary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(
                                    color: c.primary.withValues(alpha: 0.5),
                                  ),
                                  minimumSize: const Size.fromHeight(
                                    _buttonHeight,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            ?hint,
                            if (items.isEmpty && hint == null)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 60,
                                ),
                                child: Center(
                                  child: Text(
                                    'روتینی یافت نشد',
                                    style: TextStyle(color: c.textMuted),
                                  ),
                                ),
                              ),
                          ];
                          // فقط کارت‌های روی صفحه ساخته می‌شوند
                          return ListView.builder(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              12,
                              16,
                              24 + navBarFootprint(context),
                            ),
                            itemCount: header.length + items.length,
                            itemBuilder: (_, i) => i < header.length
                                ? header[i]
                                : _workflowCard(c, items[i - header.length]),
                          );
                        },
                      ),
                    ),
            ),
            // 🔧 طبق درخواست: نوارِ ناوبرییِ پایین در همه‌ی صفحاتِ اپ — چون این صفحه با Get.to باز می‌شود، Scaffoldِ پوسته‌ی اصلی را نمی‌بیند
            // 🔧 طبق درخواست: دکمهِ شناورِ افزودنِ کار هم مثلِ پوستهِ اصلی
            floatingActionButton: const AppCreateTaskFab(),
            floatingActionButtonLocation: const LoweredDockedFabLocation(),
            // محتوا زیرِ نوار هم ادامه دارد تا محوشدنِ دورِ نوار دیده شود
            extendBody: true,
            bottomNavigationBar: const AppBottomNav(),
          ),
        ],
      ),
    );
  }

  /// کارتِ آمار — مثلِ .stat-tile وب: آیکن در مربعِ رنگیِ کم‌رنگ + عدد و برچسب
  static const _statusOptions = [
    ('all', 'همه'),
    ('active', 'جاری'),
    ('delayed', 'دارای تأخیر'),
    ('completed', 'تکمیل‌شده'),
    ('cancelled', 'لغوشده'),
  ];

  bool get _hasActiveFilters =>
      _filter != 'active' ||
      _routineId != null ||
      _sectionKey != null ||
      _creatorId != null ||
      _onlyMine;

  Widget _filterRow(
    AppColors c, {
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: glassFieldFill(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? c.primary.withValues(alpha: 0.5) : c.borderSoft,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: c.textMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  color: active ? c.primary : c.textStrong,
                  fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            // سوییچ بلندتر از آیکن است و ردیف را بلندتر از بقیه می‌کرد؛ جای
            // ثابت می‌گیرد تا کادرِ همه‌ی ردیف‌ها هم‌اندازه بماند
            if (trailing != null)
              SizedBox(
                width: 38,
                height: 18,
                child: OverflowBox(
                  minWidth: 0,
                  minHeight: 0,
                  maxWidth: 60,
                  maxHeight: 48,
                  child: trailing,
                ),
              )
            else
              Icon(Icons.expand_more_rounded, size: 18, color: c.textMuted),
          ],
        ),
      ),
    );
  }

  void _showFilterSheet(AppColors c) {
    var status = _filter;
    String? routineId = _routineId;
    String? sectionKey = _sectionKey;
    String? creatorId = _creatorId;
    var onlyMine = _onlyMine;
    final creators = _creators;

    String routineLabel(String? id) => id == null
        ? 'همه روتین‌ها'
        : (_routines.firstWhere(
                    (r) => r['id'].toString() == id,
                    orElse: () => null,
                  )?['name'] ??
                  'همه روتین‌ها')
              .toString();
    String sectionLabel(String? key) => key == null
        ? 'همه واحدها'
        : (_sections.firstWhere(
                    (x) => x['section_key'].toString() == key,
                    orElse: () => null,
                  )?['section_label'] ??
                  key)
              .toString();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: GlassSheet(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.sheet),
                ),
              ),
              child: SafeArea(
                top: false,
                // 🔧 فاصله‌ی استاندارد از پایین: ارتفاعِ دکمه‌هایِ گوشی + ۱۲
                minimum: EdgeInsets.only(
                  bottom: MediaQuery.viewPaddingOf(context).bottom + 12,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                    const SizedBox(height: 14),
                    Text(
                      'فیلترها',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: c.textStrong,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                        children: [
                          // 🔧 طبق درخواست: وضعیت در یک فهرستِ کشوییِ مجزا
                          _filterRow(
                            c,
                            icon: Icons.flag_outlined,
                            label: _statusOptions
                                .firstWhere(
                                  (o) => o.$1 == status,
                                  orElse: () => _statusOptions.first,
                                )
                                .$2,
                            active: status != 'active',
                            onTap: () async {
                              final picked = await showModalBottomSheet<String>(
                                context: ctx,
                                backgroundColor: Colors.transparent,
                                builder: (pc) => GlassSheet(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Colors.transparent,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(AppRadius.sheet),
                                      ),
                                    ),
                                    child: SafeArea(
                                      top: false,
                                      // 🔧 فاصله‌ی استاندارد از پایین: ارتفاعِ دکمه‌هایِ گوشی + ۱۲
                                      minimum: EdgeInsets.only(
                                        bottom:
                                            MediaQuery.viewPaddingOf(
                                              context,
                                            ).bottom +
                                            12,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              16,
                                              16,
                                              16,
                                              6,
                                            ),
                                            child: Text(
                                              'انتخاب وضعیت',
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15,
                                                color: c.textStrong,
                                              ),
                                            ),
                                          ),
                                          for (final o in _statusOptions)
                                            ListTile(
                                              title: Text(
                                                o.$2,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  color: c.textStrong,
                                                ),
                                              ),
                                              trailing: status == o.$1
                                                  ? Icon(
                                                      Icons.check_rounded,
                                                      color: c.primary,
                                                    )
                                                  : null,
                                              onTap: () =>
                                                  Navigator.of(pc).pop(o.$1),
                                            ),
                                          const SizedBox(height: 8),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                              if (picked != null)
                                setSheet(() => status = picked);
                            },
                          ),
                          if (_routines.isNotEmpty)
                            _filterRow(
                              c,
                              icon: Icons.account_tree_outlined,
                              label: routineLabel(routineId),
                              active: routineId != null,
                              onTap: () async {
                                final v = await _pickFromSheet(
                                  c,
                                  title: 'انتخاب روتین',
                                  allLabel: 'همه روتین‌ها',
                                  current: routineId,
                                  options: [
                                    for (final r in _routines)
                                      (
                                        r['id'].toString(),
                                        r['name']?.toString() ?? '',
                                      ),
                                  ],
                                );
                                if (v != _unset) setSheet(() => routineId = v);
                              },
                            ),
                          if (_sections.isNotEmpty)
                            _filterRow(
                              c,
                              icon: Icons.apartment_rounded,
                              label: sectionLabel(sectionKey),
                              active: sectionKey != null,
                              onTap: () async {
                                final v = await _pickFromSheet(
                                  c,
                                  title: 'انتخاب واحد',
                                  allLabel: 'همه واحدها',
                                  current: sectionKey,
                                  options: [
                                    for (final x in _sections)
                                      (
                                        x['section_key'].toString(),
                                        x['section_label']?.toString() ??
                                            x['section_key'].toString(),
                                      ),
                                  ],
                                );
                                if (v != _unset) setSheet(() => sectionKey = v);
                              },
                            ),
                          if (creators.isNotEmpty)
                            _filterRow(
                              c,
                              icon: Icons.person_outline_rounded,
                              label: creatorId == null
                                  ? 'همه ایجادکننده‌ها'
                                  : (creators[creatorId] ??
                                        'همه ایجادکننده‌ها'),
                              active: creatorId != null,
                              onTap: () async {
                                final v = await _pickFromSheet(
                                  c,
                                  title: 'انتخاب ایجادکننده',
                                  allLabel: 'همه ایجادکننده‌ها',
                                  current: creatorId,
                                  options: [
                                    for (final e in creators.entries)
                                      (e.key, e.value),
                                  ],
                                );
                                if (v != _unset) setSheet(() => creatorId = v);
                              },
                            ),
                          _filterRow(
                            c,
                            icon: Icons.person_pin_outlined,
                            label: 'روتین‌های من',
                            active: onlyMine,
                            onTap: () => setSheet(() => onlyMine = !onlyMine),
                            trailing: AppSwitch(
                              value: onlyMine,
                              activeColor: c.primary,
                              onChanged: (v) => setSheet(() => onlyMine = v),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // 🔧 طبق درخواست: «پاک‌سازی» و «اعمال فیلتر» کنارِ هم و
                    // عریض؛ «اعمال فیلتر» سمتِ چپ
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => setSheet(() {
                                status = 'active';
                                routineId = null;
                                sectionKey = null;
                                creatorId = null;
                                onlyMine = false;
                              }),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: c.primary,
                                side: BorderSide(color: c.primary),
                                minimumSize: const Size.fromHeight(
                                  _buttonHeight,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const Text(
                                'پاک‌سازی',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                setState(() {
                                  _filter = status;
                                  _routineId = routineId;
                                  _sectionKey = sectionKey;
                                  _creatorId = creatorId;
                                  _onlyMine = onlyMine;
                                });
                                _ensureClosed();
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: c.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                minimumSize: const Size.fromHeight(
                                  _buttonHeight,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const Text(
                                'اعمال فیلتر',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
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

  /// ایجادکننده‌های روتین‌های همین فهرست: id → نام (مرتب بر اساس نام)
  Map<String, String> get _creators {
    final m = <String, String>{};
    for (final w in [..._workflows, ..._creatorRows]) {
      final id = w['created_by']?.toString();
      if (id == null || id.isEmpty) continue;
      final name =
          '${w['creator_first_name'] ?? ''} ${w['creator_last_name'] ?? ''}'
              .trim();
      m[id] = name.isEmpty ? 'کاربر $id' : name;
    }
    final entries = m.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    return Map.fromEntries(entries);
  }

  /// کارت آمار؛ با filterKey قابل کلیک است و همان فیلتر هم‌نام را می‌زند
  Widget _statCard(
    AppColors c, {
    required IconData icon,
    required Color tint,
    required String label,
    required String value,
    String? filterKey,
  }) {
    final selected = filterKey != null && _filter == filterKey;
    final card = _statCardBody(
      c,
      icon: icon,
      tint: tint,
      label: label,
      value: value,
      selected: selected,
    );
    if (filterKey == null) return card;
    return GestureDetector(
      onTap: () {
        setState(() => _filter = filterKey);
        _ensureClosed();
      },
      child: card,
    );
  }

  Widget _statCardBody(
    AppColors c, {
    required IconData icon,
    required Color tint,
    required String label,
    required String value,
    required bool selected,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    decoration: BoxDecoration(
      color: glassFieldFill(context),
      borderRadius: BorderRadius.circular(AppRadius.card),
      border: Border.all(
        color: selected ? c.primary : c.borderSoft,
        width: selected ? 1.5 : 1,
      ),
    ),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(AppRadius.chip + 3),
          ),
          child: Icon(icon, size: 20, color: tint),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: c.textStrong,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: c.textMuted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  static const _unset = '__unset__';

  /// فهرستِ انتخاب به‌صورتِ bottom sheet — «همه» برابرِ null؛ بستن بدونِ
  /// انتخاب = [_unset] (هیچ تغییری)
  Future<String?> _pickFromSheet(
    AppColors c, {
    required String title,
    required String allLabel,
    required String? current,
    required List<(String, String)> options,
  }) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.7,
        ),
        child: GlassSheet(
          child: Container(
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.sheet),
              ),
            ),
            child: SafeArea(
              top: false,
              // 🔧 فاصله‌ی استاندارد از پایین: ارتفاعِ دکمه‌هایِ گوشی + ۱۲
              minimum: EdgeInsets.only(
                bottom: MediaQuery.viewPaddingOf(context).bottom + 12,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: c.textStrong,
                      ),
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                      children: [
                        for (final o in [('', allLabel), ...options])
                          ListTile(
                            title: Text(
                              o.$2,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: c.textStrong,
                              ),
                            ),
                            trailing: (current ?? '') == o.$1
                                ? Icon(Icons.check_rounded, color: c.primary)
                                : null,
                            onTap: () => Navigator.of(ctx).pop(o.$1),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (picked == null) return _unset;
    return picked.isEmpty ? null : picked;
  }

  Widget _workflowCard(AppColors c, dynamic w) {
    final status = (w['status'] ?? '').toString();
    // 🔧 رفعِ باگ: سرور درصد را رشته می‌دهد ("40")؛ قبلاً فقط عدد پذیرفته
    // می‌شد و نوار همیشه صفر می‌ماند
    final progress = (num.tryParse(w['progress']?.toString() ?? '') ?? 0)
        .toDouble();
    final assignee =
        '${w['assignee_first_name'] ?? ''} ${w['assignee_last_name'] ?? ''}'
            .trim();
    return GestureDetector(
      onTap: () => _openDetail(w),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: dashGlassDecoration(context, radius: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    (w['title'] ?? '').toString(),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: c.textStrong,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _statusColor(c, status).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _statusLabels[status] ?? status,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: _statusColor(c, status),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => _confirmDelete(w),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 17,
                      color: c.danger,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'مرحله فعلی: ${w['current_stage_name'] ?? '—'}',
              style: TextStyle(fontSize: 12, color: c.textMuted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (assignee.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                'مسئول فعلی: $assignee',
                style: TextStyle(fontSize: 12, color: c.textMuted),
              ),
            ],
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: (progress / 100).clamp(0, 1),
                minHeight: 8,
                // 🔧 طبق درخواست: زمینه‌ی نوار کم‌رنگِ همان رنگِ وضعیت، تا روی
                // کارتِ روشن حتی با صفر درصد هم دیده شود
                backgroundColor: _statusColor(
                  c,
                  status,
                ).withValues(alpha: 0.22),
                valueColor: AlwaysStoppedAnimation(_statusColor(c, status)),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  toPersianDigits('${w['total_stages'] ?? '—'} مرحله'),
                  style: TextStyle(fontSize: 10.5, color: c.textMuted),
                ),
                Text(
                  toPersianDigits('${progress.round()}٪'),
                  style: TextStyle(fontSize: 10.5, color: c.textMuted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// شیتِ جزئیاتِ یک نمونه‌ی روتین — اطلاعاتِ کلی + تایم‌لاینِ عمودیِ مراحل
/// (به‌جایِ نمودارِ درگ‌اند‌دراپِ وب که معادلِ موبایلی ندارد)
class _WorkflowDetailSheet extends StatefulWidget {
  final dynamic instanceId;
  final VoidCallback onDeleted;
  final bool allowDelete;
  const _WorkflowDetailSheet({
    required this.instanceId,
    required this.onDeleted,
    this.allowDelete = true,
  });

  @override
  State<_WorkflowDetailSheet> createState() => _WorkflowDetailSheetState();
}

class _WorkflowDetailSheetState extends State<_WorkflowDetailSheet> {
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic>? _workflow;
  List<dynamic> _steps = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await ApiClient.dio.get(
        '/api/workflows/detail.php',
        queryParameters: {'id': widget.instanceId},
      );
      final data = res.data;
      if (data['success'] == true) {
        setState(() {
          _workflow = (data['workflow'] as Map).cast<String, dynamic>();
          _steps = data['steps'] as List? ?? [];
          _isLoading = false;
        });
      } else {
        setState(() {
          _error = data['message']?.toString() ?? 'خطا در دریافت جزئیات';
          _isLoading = false;
        });
      }
    } catch (_) {
      setState(() {
        _error = 'خطا در اتصال به سرور';
        _isLoading = false;
      });
    }
  }

  String _toShamsi(String? gregorian) {
    if (gregorian == null || gregorian.isEmpty) return '—';
    try {
      final date = DateTime.parse(gregorian.replaceFirst(' ', 'T'));
      final j = Jalali.fromDateTime(date);
      const mo = [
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
      final h = date.hour.toString().padLeft(2, '0');
      final m = date.minute.toString().padLeft(2, '0');
      return toPersianDigits('${j.day} ${mo[j.month - 1]} $h:$m');
    } catch (_) {
      return '—';
    }
  }

  String get _creatorName =>
      '${_workflow?['creator_first_name'] ?? ''} ${_workflow?['creator_last_name'] ?? ''}'
          .trim();

  String _duration(dynamic mins) {
    final m = mins is num ? mins.round() : 0;
    if (m <= 0) return '—';
    final h = m ~/ 60;
    final r = m % 60;
    if (h >= 24) {
      final d = h ~/ 24;
      final rh = h % 24;
      return toPersianDigits('$d روز${rh > 0 ? ' $rh ساعت' : ''}');
    }
    if (h > 0) return toPersianDigits('$h ساعت${r > 0 ? ' $r دقیقه' : ''}');
    return toPersianDigits('$m دقیقه');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      child: GlassSheet(
        child: Container(
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            top: false,
            // 🔧 فاصله‌ی استاندارد از پایین: ارتفاعِ دکمه‌هایِ گوشی + ۱۲
            minimum: EdgeInsets.only(
              bottom: MediaQuery.viewPaddingOf(context).bottom + 12,
            ),
            child: _isLoading
                ? SizedBox(
                    height: 200,
                    child: Center(
                      child: CircularProgressIndicator(color: c.primary),
                    ),
                  )
                : _error != null
                ? SizedBox(
                    height: 200,
                    child: Center(
                      child: Text(
                        _error!,
                        style: TextStyle(color: c.textMuted),
                      ),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 12),
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: c.borderSoft,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text(
                          (_workflow?['title'] ?? '').toString(),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: c.textStrong,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        toPersianDigits(
                          '${_workflow?['progress'] ?? 0}٪ پیشرفت',
                        ),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: c.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      // 🔧 طبق درخواست: نامِ ایجادکننده در جزئیاتِ روتین
                      if (_creatorName.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Text(
                            'ایجادکننده: $_creatorName',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.textMuted,
                            ),
                          ),
                        ),
                      ],
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (int i = 0; i < _steps.length; i++)
                                _stepTile(
                                  c,
                                  _steps[i],
                                  isLast: i == _steps.length - 1,
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (!widget.allowDelete)
                        SizedBox(
                          height: 12 + MediaQuery.of(context).padding.bottom,
                        )
                      else
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            20,
                            0,
                            20,
                            12 + MediaQuery.of(context).padding.bottom,
                          ),
                          child: OutlinedButton.icon(
                            onPressed: () {
                              AppNav.back();
                              _confirmDeleteFromSheet(context);
                            },
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: c.danger,
                            ),
                            label: Text(
                              'حذف این روتین',
                              style: TextStyle(color: c.danger),
                            ),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: c.danger.withValues(alpha: 0.4),
                              ),
                              minimumSize: const Size(double.infinity, 46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  void _confirmDeleteFromSheet(BuildContext parentContext) async {
    final c = AppColors.of(parentContext);
    final ok = await Get.dialog<bool>(
      GlassDialog(
        child: AlertDialog(
          title: Text(
            'حذف روتین',
            style: TextStyle(color: c.textStrong, fontSize: 15),
          ),
          content: Text(
            'این روتین حذف شود؟',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => AppNav.back(result: false),
              child: const Text('انصراف'),
            ),
            TextButton(
              onPressed: () => AppNav.back(result: true),
              child: Text('حذف', style: TextStyle(color: c.danger)),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final res = await ApiClient.dio.post(
        '/api/workflows/delete.php',
        data: {'instance_id': widget.instanceId},
      );
      final data = res.data;
      if (data['success'] == true) {
        AppSnack.success('🗑️ حذف شد', 'روتین حذف شد');
        widget.onDeleted();
      } else {
        AppSnack.error('خطا', data['message']?.toString() ?? 'خطا در حذف');
      }
    } catch (_) {
      AppSnack.error('خطا', 'خطا در اتصال به سرور');
    }
  }

  Widget _stepTile(AppColors c, dynamic step, {required bool isLast}) {
    final status = (step['status'] ?? 'pending').toString();
    final color = status == 'completed'
        ? c.success
        : status == 'active'
        ? c.info
        : status == 'delayed'
        ? c.danger
        : c.textMuted;
    final assignee =
        '${step['assignee_first_name'] ?? ''} ${step['assignee_last_name'] ?? ''}'
            .trim();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 1.5),
                ),
                child: status == 'completed'
                    ? Icon(Icons.check, size: 14, color: color)
                    : null,
              ),
              if (!isLast)
                Expanded(child: Container(width: 2, color: c.borderSoft)),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          (step['step_name'] ?? '').toString(),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: c.textStrong,
                          ),
                        ),
                      ),
                      Text(
                        _stepStatusLabels[status] ?? status,
                        style: TextStyle(
                          fontSize: 11,
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (assignee.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      'مسئول: $assignee',
                      style: TextStyle(fontSize: 11.5, color: c.textMuted),
                    ),
                  ],
                  if (step['started_at'] != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      'شروع: ${_toShamsi(step['started_at']?.toString())}',
                      style: TextStyle(fontSize: 11, color: c.textMuted),
                    ),
                  ],
                  if (step['completed_at'] != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      'پایان: ${_toShamsi(step['completed_at']?.toString())}',
                      style: TextStyle(fontSize: 11, color: c.textMuted),
                    ),
                  ],
                  if (step['duration_minutes'] != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      'مدت: ${_duration(step['duration_minutes'])}',
                      style: TextStyle(fontSize: 11, color: c.textMuted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
