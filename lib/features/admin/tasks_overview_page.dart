import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/task_status_filters.dart';
import '../../core/utils/task_search.dart';
import '../tasks/task_detail_page.dart';
import '../tasks/widgets/task_list_card.dart';
import '../shell/widgets/app_bottom_nav.dart';
import '../../core/navigation/app_nav.dart';
import '../../core/widgets/glass.dart';

/// «نظارت بر کارها» — پورتِ pages/tasks-overview.php برایِ موبایل.
/// همان API وب: GET /api/tasks/overview.php?include_my_tasks=0|1
/// برایِ supervisor/is_manager=1: همه‌ی کارهایِ سازمان. برایِ manager:
/// فقط کارهایِ زیردستانِ مستقیم+غیرمستقیم (+خودش).
class TasksOverviewPage extends StatefulWidget {
  const TasksOverviewPage({super.key});

  @override
  State<TasksOverviewPage> createState() => _TasksOverviewPageState();
}

class _TasksOverviewPageState extends State<TasksOverviewPage> {
  bool _isLoading = true;
  String? _error;
  List<dynamic> _tasks = [];
  List<dynamic> _users = [];
  String? _userRole; // 'supervisor' | 'manager' — از پاسخِ سرور
  int? _subordinatesCount;

  String _query = '';
  bool _includeMyTasks = true;
  String? _filterCreatorId;
  String? _filterAssigneeId;
  String? _filterStatus;
  String? _filterType;

  // 🔧 طبق درخواست: این وضعیت‌ها به‌صورتِ پیش‌فرض نمایش داده نشوند
  static const _hiddenByDefaultStatuses = {'completed', 'rejected', 'stopped'};

  // 🔧 سرعت: اول فقط موارد باز می‌آیند (۹۴٪ داده بسته‌شده است)؛ بسته‌شده‌ها
  // فقط وقتی کاربر فیلترش را بزند
  bool _closedLoaded = false;
  bool _closedLoading = false;
  bool _closedFailed = false;
  int _loadSeq = 0;

  /// فیلترهایی که هیچ کارِ بسته‌شده‌ای نشان نمی‌دهند
  static const _openOnlyFilters = {
    'open',
    't_not_started',
    't_in_progress',
    't_deleg_by_me',
    't_deleg_to_me',
    't_pending',
    't_termination',
    't_period_today',
    't_approved',
    'wf_not_started',
    'wf_active',
    'wf_pending',
    'wf_approved',
  };

  bool get _needsClosed =>
      _filterStatus != null && !_openOnlyFilters.contains(_filterStatus);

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
          '/api/tasks/overview.php',
          queryParameters: {
            'include_my_tasks': _includeMyTasks ? '1' : '0',
            'scope': 'open',
          },
        ),
        ApiClient.dio.get('/api/users/list.php'),
      ]);
      if (!mounted || seq != _loadSeq) return;
      final data = results[0].data;
      if (data['success'] == true) {
        setState(() {
          _tasks = data['tasks'] as List? ?? [];
          _userRole = data['user_role']?.toString();
          _subordinatesCount = data['subordinates_count'] is int
              ? data['subordinates_count']
              : null;
          _isLoading = false;
          // سرورِ قدیمی scope را نمی‌شناسد و همه را می‌دهد
          _closedLoaded = data['scope'] == null;
        });
        _ensureClosed();
      } else {
        setState(() {
          _error = data['message']?.toString() ?? 'خطا در دریافت کارها';
          _isLoading = false;
        });
      }
      final usersData = results[1].data;
      if (usersData['success'] == true) {
        _users = usersData['users'] as List? ?? [];
      }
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
        '/api/tasks/overview.php',
        queryParameters: {
          'include_my_tasks': _includeMyTasks ? '1' : '0',
          'scope': 'closed',
        },
      );
      if (!mounted || seq != _loadSeq) return;
      if (res.data['success'] != true) throw Exception('closed');
      final closed = res.data['tasks'] as List? ?? [];
      final openIds = {for (final x in _tasks) x['id'].toString()};
      setState(() {
        _tasks = [
          ..._tasks,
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
                  'در حال بارگذاری کارهای بسته‌شده…',
                  style: TextStyle(fontSize: 12.5, color: c.textMuted),
                ),
              ]
            : [
                Text(
                  'کارهای بسته‌شده بارگذاری نشد',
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

  String _userLabel(dynamic u) {
    final name = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
    return name.isEmpty ? (u['phone']?.toString() ?? 'بدون نام') : name;
  }

  List<dynamic> get _filtered {
    var list = _tasks;
    if (_filterCreatorId != null) {
      list = list
          .where((t) => t['creator_id']?.toString() == _filterCreatorId)
          .toList();
    }
    if (_filterAssigneeId != null) {
      list = list
          .where((t) => t['assignee_id']?.toString() == _filterAssigneeId)
          .toList();
    }
    if (_filterStatus != null) {
      // 🔧 فیلترِ وضعیت عیناً مثلِ وب (TF.matchesStatusFilter)
      final uid = ApiClient.currentUserId;
      list = list
          .where((t) => taskMatchesStatusFilter(t, _filterStatus, uid))
          .toList();
    } else {
      // 🔧 طبق درخواست: پیش‌فرض، کارهایِ تکمیل‌شده/لغوشده/متوقف‌شده نمایش
      // داده نشوند؛ فقط با انتخابِ دستیِ وضعیت (فیلتر بالا) دیده شوند
      list = list
          .where((t) => !_hiddenByDefaultStatuses.contains(t['status']))
          .toList();
    }
    if (_filterType != null) {
      list = list.where((t) => t['task_type'] == _filterType).toList();
    }
    if (_query.trim().isNotEmpty) {
      list = rankTasksBySearch(
        list.where((t) => taskMatchesQuery(t, _query)),
        _query,
      );
    }
    return list;
  }

  bool get _hasActiveFilters =>
      _filterCreatorId != null ||
      _filterAssigneeId != null ||
      _filterStatus != null ||
      _filterType != null;

  void _openDetail(dynamic task) async {
    final result = await Get.to(() => TaskDetailPage(taskId: task['id']));
    if (result == true) _load();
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
                'نظارت بر کارها',
                style: TextStyle(
                  color: c.textStrong,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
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
                            if (_userRole == 'manager')
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Text(
                                  _subordinatesCount == null
                                      ? 'کارهای زیردستان شما'
                                      : 'کارهای زیردستان شما — $_subordinatesCount نفر',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: c.textMuted,
                                  ),
                                ),
                              ),
                            TextField(
                              cursorWidth: 3,
                              onChanged: (v) => setState(() => _query = v),
                              style: TextStyle(
                                color: c.textStrong,
                                fontSize: 15,
                              ),
                              decoration: InputDecoration(
                                hintText: 'جستجو در عنوان، توضیحات، شناسه...',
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
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () => _showFilterSheet(c),
                                icon: Icon(
                                  _hasActiveFilters
                                      ? Icons.filter_alt_rounded
                                      : Icons.filter_alt_outlined,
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
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 13,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                            // 🔧 طبق وب: فقط برایِ manager معنا دارد (supervisor خودش
                            // همه‌چیز را می‌بیند)
                            if (_userRole == 'manager') ...[
                              const SizedBox(height: 10),
                              GestureDetector(
                                onTap: () {
                                  setState(
                                    () => _includeMyTasks = !_includeMyTasks,
                                  );
                                  _load();
                                },
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: _includeMyTasks,
                                      onChanged: (v) {
                                        setState(
                                          () => _includeMyTasks = v ?? true,
                                        );
                                        _load();
                                      },
                                      activeColor: c.primary,
                                    ),
                                    Text(
                                      'نمایش کارهای من',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: c.textStrong,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            ?hint,
                            if (items.isEmpty && hint == null)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 60,
                                ),
                                child: Center(
                                  child: Text(
                                    'کاری یافت نشد',
                                    style: TextStyle(
                                      color: c.textMuted,
                                      fontSize: 14,
                                    ),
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
                            itemBuilder: (_, i) {
                              if (i < header.length) return header[i];
                              final t = items[i - header.length];
                              return TaskListCard(
                                task: t,
                                showPeople: true,
                                overview: true,
                                onTap: () => _openDetail(t),
                                onChanged: _load,
                              );
                            },
                          );
                        },
                      ),
                    ),
            ),
            // 🔧 طبق درخواست: نوارِ ناوبریِ پایین در همه‌ی صفحاتِ اپ — چون این
            // صفحه با Get.to باز می‌شود، Scaffoldِ پوسته‌ی اصلی را نمی‌بیند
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

  void _showFilterSheet(AppColors c) {
    String? creatorId = _filterCreatorId;
    String? assigneeId = _filterAssigneeId;
    String? status = _filterStatus;
    String? type = _filterType;

    Get.bottomSheet(
      StatefulBuilder(
        builder: (ctx, setSheetState) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.75,
          ),
          child: GlassSheet(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: SafeArea(
                top: false,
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
                    const SizedBox(height: 16),
                    Text(
                      'فیلترها',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: c.textStrong,
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                        child: Column(
                          children: [
                            _filterRow(
                              c: c,
                              icon: Icons.person_search_outlined,
                              label: creatorId != null
                                  ? _userLabel(
                                      _users.firstWhere(
                                        (u) => u['id'].toString() == creatorId,
                                        orElse: () => {},
                                      ),
                                    )
                                  : 'همه تعریف‌کننده‌ها',
                              active: creatorId != null,
                              onTap: () async {
                                final picked = await _pickUser(
                                  c,
                                  title: 'تعریف‌کننده',
                                  current: creatorId,
                                );
                                if (picked != _sentinel)
                                  setSheetState(() => creatorId = picked);
                              },
                            ),
                            const SizedBox(height: 10),
                            _filterRow(
                              c: c,
                              icon: Icons.person_outline_rounded,
                              label: assigneeId != null
                                  ? _userLabel(
                                      _users.firstWhere(
                                        (u) => u['id'].toString() == assigneeId,
                                        orElse: () => {},
                                      ),
                                    )
                                  : 'همه مسئولین',
                              active: assigneeId != null,
                              onTap: () async {
                                final picked = await _pickUser(
                                  c,
                                  title: 'مسئول انجام',
                                  current: assigneeId,
                                );
                                if (picked != _sentinel)
                                  setSheetState(() => assigneeId = picked);
                              },
                            ),
                            const SizedBox(height: 10),
                            _filterRow(
                              c: c,
                              icon: Icons.flag_outlined,
                              label: status != null
                                  ? taskStatusFilterLabel(status!)
                                  : 'همه وضعیت‌ها',
                              active: status != null,
                              onTap: () async {
                                final picked = await _pickFromList(
                                  c,
                                  title: 'وضعیت',
                                  options: taskStatusFilterKeys,
                                  current: status,
                                  labelBuilder: taskStatusFilterLabel,
                                  groupOf: taskStatusFilterGroup,
                                );
                                if (picked != _sentinel)
                                  setSheetState(() => status = picked);
                              },
                            ),
                            const SizedBox(height: 10),
                            _filterRow(
                              c: c,
                              icon: Icons.grid_view_rounded,
                              label: type == 'periodic'
                                  ? 'مقطعی'
                                  : type == 'continuous'
                                  ? 'دوره‌ای'
                                  : 'همه انواع',
                              active: type != null,
                              onTap: () async {
                                final picked = await _pickFromList(
                                  c,
                                  title: 'نوع کار',
                                  options: const ['periodic', 'continuous'],
                                  current: type,
                                  labelBuilder: (v) =>
                                      v == 'periodic' ? 'مقطعی' : 'دوره‌ای',
                                );
                                if (picked != _sentinel)
                                  setSheetState(() => type = picked);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      // فاصله‌ی دکمه‌های گوشی را SafeAreaیِ بالا می‌دهد؛ قبلاً این‌جا هم
                      // دوباره اضافه می‌شد و پایینِ شیت خالی می‌ماند
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                setState(() {
                                  _filterCreatorId = creatorId;
                                  _filterAssigneeId = assigneeId;
                                  _filterStatus = status;
                                  _filterType = type;
                                });
                                _ensureClosed();
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: c.primary,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const Text(
                                'اعمال فیلتر',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setSheetState(() {
                              creatorId = null;
                              assigneeId = null;
                              status = null;
                              type = null;
                            }),
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: 18,
                                bottom: 2,
                              ),
                              child: Text(
                                'پاک‌سازی',
                                style: TextStyle(
                                  color: c.primary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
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
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  static const _sentinel = '__unset__';

  Future<String?> _pickUser(
    AppColors c, {
    required String title,
    required String? current,
  }) {
    return _pickFromList(
      c,
      title: title,
      options: _users.map((u) => u['id'].toString()).toList(),
      current: current,
      labelBuilder: (id) => _userLabel(
        _users.firstWhere((u) => u['id'].toString() == id, orElse: () => {}),
      ),
    );
  }

  Future<String?> _pickFromList(
    AppColors c, {
    required String title,
    required List<String> options,
    required String? current,
    String Function(String)? labelBuilder,
    String Function(String)? groupOf,
  }) async {
    final result = await showModalBottomSheet<String>(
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
                top: Radius.circular(24),
              ),
            ),
            child: SafeArea(
              top: false,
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
                        ListTile(
                          title: Text(
                            'همه',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: c.textStrong,
                            ),
                          ),
                          trailing: current == null
                              ? Icon(Icons.check_rounded, color: c.primary)
                              : null,
                          onTap: () => Navigator.of(ctx).pop(''),
                        ),
                        ...() {
                          // 🔧 مثلِ optgroupهایِ وب: عنوانِ گروه (عمومی/کار عادی/روتین)
                          final rows = <Widget>[];
                          String? prev;
                          for (final o in options) {
                            final g = groupOf?.call(o);
                            if (g != null && g.isNotEmpty && g != prev) {
                              rows.add(
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    4,
                                  ),
                                  child: Text(
                                    g,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: c.primary,
                                    ),
                                  ),
                                ),
                              );
                              prev = g;
                            }
                            rows.add(
                              ListTile(
                                title: Text(
                                  labelBuilder?.call(o) ?? o,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: c.textStrong,
                                  ),
                                ),
                                trailing: current == o
                                    ? Icon(
                                        Icons.check_rounded,
                                        color: c.primary,
                                      )
                                    : null,
                                onTap: () => Navigator.of(ctx).pop(o),
                              ),
                            );
                          }
                          return rows;
                        }(),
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
    if (result == null) return _sentinel;
    return result.isEmpty ? null : result;
  }

  Widget _filterRow({
    required AppColors c,
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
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
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                color: active ? c.primary : c.textStrong,
                fontWeight: active ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
            const Spacer(),
            Icon(Icons.expand_more_rounded, size: 18, color: c.textMuted),
          ],
        ),
      ),
    );
  }
}
