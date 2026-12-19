import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/widgets/app_snack.dart';
import '../../core/network/api_client.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:dio/dio.dart' as dio;
import 'package:file_picker/file_picker.dart';
import '../../core/utils/persian_number.dart';
import '../../core/utils/task_search.dart';
import '../../core/theme/app_colors.dart';
import '../../core/plan/plan_access.dart';
import '../../core/plan/org_permissions.dart';
import '../subscription/plan_gate.dart';
import '../../core/widgets/app_switch.dart';
import 'widgets/persian_date_picker_sheet.dart';
import 'widgets/task_group_management_sheet.dart';
import 'widgets/attachment_picker.dart';
import '../../core/navigation/app_nav.dart';
import '../../core/widgets/glass.dart';

/// صفحه‌ی «تعریف کار جدید» — طبق طرح ارسالی (روشن + تاریک).
/// 🔧 طبق درخواستِ صریح، ترتیبِ بخش‌ها با خودِ عکس یک تفاوت دارد: چک‌لیست
/// بلافاصله بعد از «عنوان کار» می‌آید (نه پایینِ فرم مثلِ عکس).
class CreateTaskPage extends StatefulWidget {
  final String userRole;
  final int? currentUserId;
  // 🔧 «بازتعریفِ کار» — وقتی از جزئیاتِ یک تسکِ موجود باز می‌شود، این
  // مپ عنوان/توضیح/نوع/اولویت/گروه/چک‌لیست/پیوست‌هایِ تسکِ اصلی را حمل
  // می‌کند تا فرم از قبل پر شود؛ در نهایت هنوز همان create.php صدا زده
  // می‌شود (دقیقاً مثل نسخهٔ دسکتاپ — فیلد ویژه‌ای برایِ «بازتعریف» در
  // بک‌اند وجود ندارد).
  final Map<String, dynamic>? redefineFrom;

  /// «تعریف کار» از رویِ پیامِ چت: متنِ پیام در توضیحات می‌نشیند (مثلِ وب)
  final String? initialDescription;
  const CreateTaskPage({
    super.key,
    this.userRole = '',
    this.currentUserId,
    this.redefineFrom,
    this.initialDescription,
  });

  @override
  State<CreateTaskPage> createState() => _CreateTaskPageState();
}

class _CreateTaskPageState extends State<CreateTaskPage> {
  // فیلدهای اصلی
  final _titleController = TextEditingController();
  final _descController = TextEditingController();

  String _taskType = 'periodic'; // periodic | continuous
  String _priority = 'medium';
  String _periodType = 'daily';
  // روزهای خاص هفته (DateTime.weekday نیست — شمارهٔ PHP date('w'): ۰=یکشنبه … ۶=شنبه؛ جمعه ندارد)
  final Set<int> _periodWeekdays = {};
  final _intervalController = TextEditingController();

  DateTime? _dueDate;
  DateTime? _startDate;
  DateTime? _endDate;
  // گروه‌ها
  List<dynamic> _groups = [];
  int? _selectedGroupId;
  String _groupLabel = 'بدون گروه';
  bool _isLoading = false;
  // 🔧 طبق درخواست: بعد از ذخیره صفحه بسته نمی‌شود و فرم خالی می‌شود؛ این
  // پرچم می‌گوید در این نوبت دست‌کم یک کار ساخته شده، تا موقعِ برگشتن
  // صفحه‌ی قبلی (داشبورد/کارها) لیستش را تازه کند
  bool _createdAny = false;
  // چک‌لیست
  // 🔧 طبق درخواست: هر آیتم علاوه‌بر عنوان، توضیحِ اختیاری هم دارد —
  // دقیقاً مثلِ نسخه‌ی وب که با آیکنِ گفتگو کنارِ هر آیتم اضافه می‌شود
  final List<({String title, String description})> _checklistItems = [];
  final _checklistController = TextEditingController();
  // داده‌های assignee
  List<dynamic> _users = [];
  List<dynamic> _sections = [];
  String _myRole = '';
  bool get _isSupervisor => _myRole == 'supervisor';
  // فایل‌های پیوست (موقت تا قبل از ساخت کار)
  final List<PlatformFile> _pickedFiles = [];
  // انتخاب فعلی: نوع و مقدار
  // type: 'self' | 'user' | 'section' | 'all_users' | 'all_sections'
  String _assigneeType = 'self';
  dynamic _assigneeValue; // id کاربر یا section_key
  String _assigneeLabel = 'خودم';
  // 🔧 اشتراکِ تاریخچه با ارجاع‌شوندگان — endpoint از قبل پشتیبانی
  // می‌کند (share_history)، فقط تا الان در فرمِ موبایل نبود
  bool _shareHistory = true;

  // 🔧 طبق درخواست: عیناً طبقِ نسخه‌ی وب — وقتی کار برایِ خودِ
  // تعریف‌کننده است (نه ارجاع به کسِ دیگر)، موعد اختیاری می‌شود
  bool get _isSelfTask =>
      _assigneeType == 'self' ||
      (_assigneeType == 'user' && _assigneeValue == widget.currentUserId);

  @override
  void initState() {
    super.initState();
    _loadAssigneeData();
    _descController.text = widget.initialDescription ?? '';
    final rf = widget.redefineFrom;
    if (rf != null) {
      _titleController.text = (rf['title'] ?? '').toString();
      _descController.text = (rf['description'] ?? '').toString();
      _taskType = (rf['task_type'] ?? 'periodic').toString();
      _priority = (rf['priority'] ?? 'medium').toString();
      if (rf['group_id'] != null) {
        _selectedGroupId = rf['group_id'];
        _groupLabel = (rf['group_name'] ?? '').toString().isNotEmpty
            ? rf['group_name'].toString()
            : 'بدون گروه';
      }
      final checklistTitles = (rf['checklist_titles'] as List?) ?? [];
      _checklistItems.addAll(
        checklistTitles.map((e) => (title: e.toString(), description: '')),
      );
      // 🔧 تاریخ/موعد و مسئولِ انجام عمداً خالی می‌مانند — باید تازه
      // انتخاب شوند، درست مثلِ رفتارِ «بازتعریف» در نسخهٔ دسکتاپ
    }
  }

  Future<void> _loadAssigneeData() async {
    // نقشِ تازه‌شده از سرور (ApiClient.refreshCurrentUser)، نه نسخه‌ی موقعِ ورود
    _myRole = ApiClient.currentUser?['role']?.toString() ?? widget.userRole;

    try {
      final r = await ApiClient.dio.get(
        '/api/organization/activity-sections.php',
      );
      if (r.data['success'] == true) _sections = r.data['sections'] ?? [];
    } catch (_) {}

    try {
      final r = await ApiClient.dio.get('/api/users/list.php');
      if (r.data['success'] == true) {
        final all = r.data['users'] as List? ?? [];
        _users = all.where((u) => u['id'] != widget.currentUserId).toList();
      }
    } catch (_) {}
    await _loadGroups();

    setState(() {});
  }

  Future<void> _loadGroups() async {
    try {
      // 🔧 list.php (نه list-all.php) — همان قابلِ دسترسِ همه‌ی کاربران
      final r = await ApiClient.dio.get('/api/task-groups/list.php');
      if (r.data['success'] == true) {
        final all = r.data['groups'] as List? ?? [];
        setState(() {
          _groups = all.where((g) {
            if (g['scope'] == 'org') return true;
            return g['created_by']?.toString() ==
                widget.currentUserId.toString();
          }).toList();
        });
      }
    } catch (_) {}
  }

  String _toApiDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _toShamsi(DateTime d) {
    final j = Jalali.fromDateTime(d);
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
    return toPersianDigits('${j.day} ${mo[j.month - 1]} ${j.year}');
  }

  // 🔧 به‌جای پکیج persian_datetime_picker (که گاهی ارقام را انگلیسی
  // نشان می‌داد)، انتخابگر اختصاصیِ خودمان استفاده می‌شود
  // 🔧 فوکوسِ فیلدِ عنوان/توضیحات قبل از بازشدنِ انتخابگر/شیت برداشته می‌شود،
  // وگرنه بعد از بسته‌شدن (انتخاب یا Back) فوکوس دوباره روی عنوان می‌افتد
  void _dismissKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  Future<DateTime?> _pickDate({DateTime? initial}) async {
    _dismissKeyboard();
    return showCustomPersianDatePicker(
      context,
      initialDate: initial,
      // 🔧 موعدِ کار نباید در گذشته باشد؛ روزهای قبل از امروز خاکستری/
      // غیرقابل‌انتخاب می‌شوند
      firstDate: Jalali.now(),
      lastDate: Jalali(1410, 12, 29),
      // 🔧 طبق درخواست: یک لمس روی روز = انتخاب (بدونِ دکمه‌ی «تأیید»)
      pickOnTap: true,
    );
  }

  Future<void> _submit() async {
    // 🔧 رفعِ باگِ «دو کار ساخته شد»: قفلِ هم‌زمان (نه فقط غیرفعال‌شدنِ
    // دکمه که بعد از rebuild اعمال می‌شود) — ضربه‌ی دوم قبل از rebuild هم رد می‌شود
    if (_isLoading) return;
    if (_titleController.text.trim().isEmpty) {
      AppSnack.error('خطا', 'عنوان کار الزامی است');
      return;
    }
    // 🔧 طبق درخواست: عیناً طبقِ نسخه‌ی وب — موعد فقط وقتی الزامی است که
    // کار به کسِ دیگری ارجاع داده شود؛ اگر خودِ تعریف‌کننده مسئولِ
    // انجامش هم باشد، می‌تواند بدونِ موعد ثبت کند
    if (_taskType == 'periodic' && _dueDate == null && !_isSelfTask) {
      AppSnack.error(
        'خطا',
        'تاریخ انجام برای کارهای مقطعی ارجاع‌داده‌شده الزامی است',
      );
      return;
    }
    if (_taskType == 'continuous' && _startDate == null) {
      AppSnack.error('خطا', 'تاریخ شروع الزامی است');
      return;
    }
    // الگوی تکرار — همان قواعد سرور (pe_normalizePeriodInput)
    int? intervalDays;
    if (_taskType == 'continuous' &&
        _periodType == 'weekdays' &&
        _periodWeekdays.isEmpty) {
      AppSnack.error('خطا', 'دست‌کم یک روز از هفته را برای تکرار انتخاب کنید');
      return;
    }
    if (_taskType == 'continuous' && _periodType == 'interval') {
      intervalDays = int.tryParse(
        toEnglishDigits(_intervalController.text.trim()),
      );
      if (intervalDays == null || intervalDays < 2 || intervalDays > 365) {
        AppSnack.error('خطا', 'فاصلهٔ تکرار باید عددی بین ۲ تا ۳۶۵ روز باشد');
        return;
      }
    }

    _isLoading = true;
    setState(() {});

    final body = <String, dynamic>{
      'title': _titleController.text.trim(),
      'task_type': _taskType,
      'priority': _priority,
      'share_history': _shareHistory,
    };

    if (_descController.text.trim().isNotEmpty) {
      body['description'] = _descController.text.trim();
    }
    if (_assigneeType == 'user' && _assigneeValue != null) {
      body['assignee_id'] = _assigneeValue;
    }
    if (_selectedGroupId != null) {
      body['group_id'] = _selectedGroupId;
    }
    if (_taskType == 'periodic' && _dueDate != null) {
      body['due_date'] = _toApiDate(_dueDate!);
    }
    if (_taskType == 'continuous') {
      if (_startDate != null) body['start_date'] = _toApiDate(_startDate!);
      if (_endDate != null) body['end_date'] = _toApiDate(_endDate!);
      body['period_type'] = _periodType;
      if (_periodType == 'weekdays') {
        body['period_weekdays'] = (_periodWeekdays.toList()..sort()).join(',');
      }
      if (_periodType == 'interval')
        body['period_interval_days'] = intervalDays;
    }
    final redefineAttachmentIds =
        widget.redefineFrom?['attachment_ids'] as List?;
    if (redefineAttachmentIds != null && redefineAttachmentIds.isNotEmpty) {
      body['copy_attachment_ids'] = redefineAttachmentIds;
    }

    try {
      final res = await ApiClient.dio.post('/api/tasks/create.php', data: body);

      if (res.data['success'] == true) {
        // 🔧 رفعِ باگ: قبلاً لودینگ همین‌جا (پیش از ذخیره‌ی چک‌لیست و
        // آپلودِ پیوست‌ها) خاموش می‌شد و دکمه دوباره فعال می‌شد — ضربه‌ی
        // دوبار در همین فاصله کارِ دوم می‌ساخت. حالا تا پایانِ کل کار قفل است
        final newTaskId = res.data['task_id'];
        if (newTaskId != null && _checklistItems.isNotEmpty) {
          await _saveChecklist(newTaskId);
        }
        if (newTaskId != null && _pickedFiles.isNotEmpty) {
          await _uploadFiles(newTaskId);
        }
        if (!mounted) return;
        final wasRedefine = widget.redefineFrom != null;
        _createdAny = true;
        // 🔧 طبق درخواست: بعد از ذخیره به صفحه‌ی قبلی برمی‌گردد (با نتیجه‌ی
        // true تا داشبورد/کارها لیستشان را تازه کنند)
        _close();
        AppSnack.success(
          '✅ موفق',
          wasRedefine ? 'کار بازتعریف شد' : 'کار با موفقیت ایجاد شد',
        );
      } else {
        AppSnack.error('خطا', res.data['message'] ?? 'خطا در ایجاد کار');
      }
    } catch (e) {
      AppSnack.error('خطا', 'خطا در اتصال به سرور');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _close() => Navigator.of(context).pop(_createdAny ? true : null);

  // 🔧 طبقِ بک‌اند (api/tasks/upload-attachment.php): عکس/سند، صوتی
  // (mp3/m4a/ogg) و حالا ویدیو (mp4/mov) هم پشتیبانی می‌شود
  static const _allowedAttachmentExtensions = [
    'jpg',
    'jpeg',
    'png',
    'pdf',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'mp3',
    'm4a',
    'ogg',
    'mp4',
    'mov',
  ];

  // 🔧 طبق درخواست: علاوه‌بر انتخاب از فایل‌ها، گرفتنِ عکسِ مستقیم با
  // دوربین و ضبطِ صدای مستقیم هم به‌عنوانِ پیوست امکان‌پذیر شد — هر سه
  // مسیر به یک PlatformFile می‌رسند
  Future<void> _openAttachmentSheet() async {
    try {
      final file = await showAttachmentSourceSheet(
        context,
        allowedExtensions: _allowedAttachmentExtensions,
      );
      if (file == null) return;
      final ext = (file.extension ?? file.name.split('.').last).toLowerCase();
      // 🔧 رفعِ باگ: برخی پیکرهای فایل (مخصوصاً وقتی کاربر از «Browse»ی
      // سیستمی به‌جای فیلترِ اپ استفاده می‌کند) فیلترِ allowedExtensions
      // را رعایت نمی‌کنند — پس خودمان هم باید اینجا چک کنیم، نه فقط
      // منتظرِ ردِ سرور بمانیم
      if (!_allowedAttachmentExtensions.contains(ext)) {
        AppSnack.error(
          'فرمت فایل پشتیبانی نمی‌شود',
          'فقط عکس، PDF، Word، Excel، فایل صوتی mp3/m4a/ogg و ویدیوی mp4/mov مجاز است.',
        );
        return;
      }
      setState(() => _pickedFiles.add(file));
    } catch (_) {
      AppSnack.error('خطا', 'خطا در انتخاب فایل');
    }
  }

  Future<void> _uploadFiles(dynamic taskId) async {
    // 🔧 رفعِ باگ: قبلاً خطای آپلود کاملاً بی‌صدا نادیده گرفته می‌شد — کار
    // ساخته می‌شد اما پیوست (مثلاً ویدیو که سمتِ سرور پشتیبانی نمی‌شود، یا
    // فایلِ حجیم) بدون هیچ پیامی گم می‌شد. حالا خطای هر فایل به کاربر
    // نشان داده می‌شود
    for (final file in _pickedFiles) {
      try {
        final formData = dio.FormData.fromMap({
          'task_id': taskId,
          'file': dio.MultipartFile.fromBytes(file.bytes!, filename: file.name),
        });
        await ApiClient.dio.post(
          '/api/tasks/upload-attachment.php',
          data: formData,
        );
      } catch (e) {
        AppSnack.error(
          'خطا در پیوست',
          '«${file.name}»: ${ApiClient.errorMessage(e, 'آپلود نشد')}',
        );
      }
    }
  }

  void _addChecklistItem() {
    final text = _checklistController.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _checklistItems.add((title: text, description: ''));
      _checklistController.clear();
    });
  }

  // 🔧 طبق درخواست: افزودن/ویرایشِ توضیحِ یک آیتمِ چک‌لیست — قبل از
  // ذخیره‌ی کار، فقط در حافظه نگه داشته می‌شود و همراهِ عنوان ارسال می‌شود
  void _editChecklistItemDescription(int index) {
    final controller = TextEditingController(
      text: _checklistItems[index].description,
    );
    final c = AppColors.of(context);
    Get.dialog(
      GlassDialog(
        child: AlertDialog(
          title: Text(
            'توضیح آیتم چک‌لیست',
            style: TextStyle(fontSize: 16, color: c.textStrong),
          ),
          content: TextField(
            cursorWidth: 3,
            controller: controller,
            autofocus: true,
            maxLines: 3,
            textAlign: TextAlign.right,
            style: TextStyle(color: c.textStrong),
            decoration: InputDecoration(
              hintText: 'توضیحات (اختیاری)...',
              hintStyle: TextStyle(color: c.textMuted, fontSize: 13),
              filled: true,
              fillColor: glassFieldFill(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => AppNav.back(),
              child: const Text('انصراف'),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _checklistItems[index] = (
                    title: _checklistItems[index].title,
                    description: controller.text.trim(),
                  );
                });
                AppNav.back();
              },
              child: const Text('ذخیره'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveChecklist(dynamic taskId) async {
    try {
      await ApiClient.dio.post(
        '/api/checklist/save.php',
        data: {
          'task_id': taskId,
          'items': _checklistItems
              .asMap()
              .entries
              .map(
                (e) => {
                  'title': e.value.title,
                  'description': e.value.description,
                  'sort_order': e.key,
                },
              )
              .toList(),
        },
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    // 🔧 طبق درخواست: دکمه‌ی جست‌وجویِ سراسری (AppShellOverlays) در این صفحه نیست
    // PopScope: دکمه‌ی برگشتِ گوشی هم مثلِ دکمه‌ی برگشتِ نوارِ بالا، اگر
    // کاری ساخته شده باشد نتیجه‌ی true برمی‌گرداند (تازه‌شدنِ لیست‌ها)،
    // و تا ذخیره در جریان است صفحه بسته نمی‌شود
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isLoading) _close();
      },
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
                widget.redefineFrom != null ? 'بازتعریف کار' : 'تعریف کار جدید',
                style: TextStyle(
                  color: c.textStrong,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              leading: IconButton(
                icon: Transform.rotate(
                  angle: math.pi, // 🔧 طبق درخواست: ۱۸۰ درجه چرخید
                  child: const Icon(Icons.arrow_forward_ios_rounded, size: 20),
                ),
                onPressed: _close,
              ),
            ),
            body: BackdropGroup(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── این یک کار روتین است؟ — فعلاً غیرفعال (به‌زودی) ──
                    // 🔧 طبق درخواست: بدونِ آیکن و بدونِ کادر/بکگراند — فقط
                    // سوییچ و برچسب، و طبقِ درخواستِ بعدی: سوییچ بلافاصله پشتِ
                    // متن (نه با فاصله‌ی زیاد تا لبه‌ی مقابل) — هر دو با هم
                    // سمتِ راست بچسبند
                    PlanGate(
                      feature: PlanFeature.routineTask,
                      label: 'کار روتین',
                      child: Opacity(
                        opacity: 0.5,
                        child: IgnorePointer(
                          child: Row(
                            children: [
                              AppSwitch(
                                value: false,
                                onChanged: (_) {},
                                activeColor: c.primary,
                              ),
                              const SizedBox(width: 10),
                              // Expanded (نه Flexible+Spacer که عرض را نصف می‌کرد و متن
                              // را دو خطی می‌کرد) — متن یک‌خطی و چسبیده به سوییچ
                              Expanded(
                                child: Text(
                                  'این یک کار روتین است (به‌زودی)',
                                  textAlign: TextAlign.right,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.textStrong,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // 🔧 طبق درخواست: عنوان/برچسبِ هر بخش با فیلد/کنترلِ خودش در
                    // یک خط (به‌جای عنوانِ جدا بالای هر فیلد)
                    _labeledRow(
                      c,
                      highlight: true,
                      icon: Icons.edit_outlined,
                      label: 'عنوان کار',
                      field: _bareTextField(
                        c,
                        controller: _titleController,
                        hint: 'عنوان کار را وارد کنید',
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 🔧 طبق درخواست: چک‌لیست بلافاصله بعد از عنوان
                    _labeledRow(
                      c,
                      icon: Icons.checklist_rounded,
                      label: 'چک‌لیست',
                      trailing: _checklistItems.isEmpty
                          ? null
                          : toPersianDigits('${_checklistItems.length} مورد'),
                      field: _checklistAddField(c),
                    ),
                    if (_checklistItems.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _checklistItemsList(c),
                    ],
                    const SizedBox(height: 16),

                    _groupPicker(c),
                    const SizedBox(height: 16),

                    _labeledRow(
                      c,
                      icon: Icons.priority_high_rounded,
                      label: 'اولویت',
                      labelFontSize: 11.5,
                      field: _prioritySelector(c),
                    ),
                    const SizedBox(height: 16),

                    _labeledRow(
                      c,
                      icon: Icons.grid_view_rounded,
                      label: 'نوع کار',
                      labelFontSize: 11.5,
                      field: _typeSelector(c),
                    ),
                    const SizedBox(height: 16),

                    // 🔧 طبق درخواست: عنوان/برچسبِ «توضیحات» داخلِ خودِ کادر آمد
                    // (نه بالای آن، جدا)
                    _descriptionField(c),
                    const SizedBox(height: 16),

                    PlanGate(
                      feature: PlanFeature.assignToOthers,
                      label: 'واگذاری کار به دیگران',
                      child: _assigneePicker(c),
                    ),
                    const SizedBox(height: 16),

                    if (_taskType == 'periodic') ...[
                      _dateTile(
                        c,
                        highlight: true,
                        icon: Icons.calendar_today_outlined,
                        label: _isSelfTask
                            ? 'موعد انجام (اختیاری)'
                            : 'موعد انجام',
                        value: _dueDate != null ? _toShamsi(_dueDate!) : null,
                        hint: _isSelfTask ? 'بدون موعد' : 'انتخاب تاریخ',
                        onTap: () async {
                          final d = await _pickDate();
                          if (d != null) setState(() => _dueDate = d);
                        },
                      ),
                    ] else ...[
                      _dateTile(
                        c,
                        icon: Icons.play_circle_outline_rounded,
                        label: 'تاریخ شروع',
                        value: _startDate != null
                            ? _toShamsi(_startDate!)
                            : null,
                        hint: 'انتخاب تاریخ',
                        onTap: () async {
                          final d = await _pickDate();
                          if (d != null) setState(() => _startDate = d);
                        },
                      ),
                      const SizedBox(height: 10),
                      _dateTile(
                        c,
                        icon: Icons.event_busy_rounded,
                        label: 'تاریخ پایان (اختیاری)',
                        value: _endDate != null ? _toShamsi(_endDate!) : null,
                        hint: 'نامحدود',
                        onTap: () async {
                          final d = await _pickDate();
                          if (d != null) setState(() => _endDate = d);
                        },
                      ),
                      const SizedBox(height: 10),
                      _labeledRow(
                        c,
                        icon: Icons.repeat_rounded,
                        label: 'دوره تکرار',
                        field: _periodSelector(c),
                      ),
                    ],
                    const SizedBox(height: 16),

                    // 🔧 طبق درخواست: آیکنِ چشم حذف شد
                    PlanGate(
                      feature: PlanFeature.historyForDelegates,
                      label: 'نمایش تاریخچه برای ارجاع‌شونده',
                      child: _toggleRow(
                        c,
                        label: 'نمایش تاریخچه کار برای کاربران ارجاع‌شونده',
                        value: _shareHistory,
                        onChanged: (v) => setState(() => _shareHistory = v),
                      ),
                    ),
                    const SizedBox(height: 16),

                    _labeledRow(
                      c,
                      icon: Icons.attach_file_rounded,
                      label: 'فایل‌های پیوست',
                      trailing: _pickedFiles.isEmpty
                          ? null
                          : toPersianDigits('${_pickedFiles.length} فایل'),
                      field: _attachmentsAddField(c),
                    ),
                    if (_pickedFiles.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _attachmentsList(c),
                    ],
                  ],
                ),
              ),
            ),
            // 🔧 طبق درخواست: دکمه‌ی ذخیره ثابت در پایینِ صفحه (تمام‌عرض)،
            // به‌جایِ دکمه‌ی گردِ شناور
            bottomNavigationBar: _saveBar(c),
          ),
        ],
      ),
    );
  }

  Widget _saveBar(AppColors c) {
    // 🔧 طبق درخواست: نوارِ ذخیره شیشه‌ای
    return GlassBar(
      topEdge: true,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: c.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: c.primary.withValues(alpha: 0.6),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2.4,
                      ),
                    )
                  : const Text(
                      'ذخیره',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  // ── ویجت‌های کمکی ─────────────────────────────────

  // 🔧 طبق درخواست: highlight = قابِ بنفش (عنوان کار، گروه کار، موعد انجام)
  // تا این سه بخشِ اصلی از بقیه مجزا دیده شوند
  Widget _rowContainer(
    AppColors c, {
    required Widget child,
    EdgeInsetsGeometry? padding,
    bool highlight = false,
  }) => Container(
    padding:
        padding ?? const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    decoration: BoxDecoration(
      color: glassFieldFill(context),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: highlight ? c.primary : glassFieldBorder(context),
        width: highlight ? 1.4 : 1,
      ),
    ),
    child: child,
  );

  // 🔧 طبق درخواست: عنوانِ هر بخش دیگر ردیفِ جداگانه‌ی بالای فیلد
  // نیست — همه در یک خط (آیکن+برچسب سمتِ راست، خودِ فیلد/کنترل
  // سمتِ چپ و Expanded)
  Widget _labeledRow(
    AppColors c, {
    required IconData icon,
    required String label,
    String? trailing,
    required Widget field,
    double labelFontSize = 13,
    bool highlight = false,
  }) {
    return _rowContainer(
      c,
      highlight: highlight,
      child: Row(
        children: [
          Icon(icon, size: 18, color: c.textMuted),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: labelFontSize,
              fontWeight: FontWeight.w600,
              color: c.textStrong,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 6),
            Text(trailing, style: TextStyle(fontSize: 11, color: c.textMuted)),
          ],
          const SizedBox(width: 10),
          Expanded(child: field),
        ],
      ),
    );
  }

  Widget _bareTextField(
    AppColors c, {
    required TextEditingController controller,
    required String hint,
  }) {
    return TextField(
      cursorWidth: 3,
      controller: controller,
      textAlign: TextAlign.right,
      style: TextStyle(fontSize: 15, color: c.textStrong),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: c.textMuted, fontSize: 13),
        isDense: true,
        contentPadding: EdgeInsets.zero,
        border: InputBorder.none,
      ),
    );
  }

  // 🔧 طبق درخواست: برچسبِ «توضیحات» داخلِ خودِ کادر (به‌عنوانِ یک
  // سرتیترِ کوچک بالای فیلد)، نه جدا و بیرون از آن
  Widget _descriptionField(AppColors c) {
    return _rowContainer(
      c,
      // 🔧 طبق درخواست: متنِ راهنمای «توضیحات کار را وارد کنید» جلوی
      // برچسبِ «توضیحات» (همان ردیف) آمد و ارتفاعِ کادر حدود ۵۰٪ کمتر شد
      // (قبلاً ۲۰+۱۰+۴۵ = ۷۵؛ حالا ۳۶). فیلد همچنان چندخطی است و اسکرول می‌خورد.
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.notes_rounded, size: 18, color: c.textMuted),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'توضیحات',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: c.textStrong,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SizedBox(
              height: 36,
              child: TextField(
                cursorWidth: 3,
                controller: _descController,
                maxLines: null,
                minLines: null,
                expands: true,
                textAlign: TextAlign.right,
                textAlignVertical: TextAlignVertical.top,
                style: TextStyle(fontSize: 15, color: c.textStrong),
                decoration: InputDecoration(
                  hintText: 'توضیحات کار را وارد کنید',
                  hintStyle: TextStyle(color: c.textMuted, fontSize: 13),
                  isDense: true,
                  // عددِ top را کمتر/منفی‌نزدیک به صفر کنید تا متن بالاتر برود
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 🔧 آیکن اختیاری شد — ردیفِ «تاریخچه» دیگر آیکن (چشم) ندارد.
  // 🔧 طبق درخواست: سوییچ بلافاصله پشتِ متن می‌آید (نه با Expanded که
  // آن را تا لبه‌ی مقابل می‌کشید) — با Flexible+Spacer هر دو با هم
  // سمتِ راست می‌چسبند
  Widget _toggleRow(
    AppColors c, {
    IconData? icon,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return _rowContainer(
      c,
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: c.textMuted),
            const SizedBox(width: 10),
          ],
          // Expanded: متن یک‌خطی و سوییچ تا لبه‌ی چپِ کادر می‌رود
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: c.textStrong),
            ),
          ),
          const SizedBox(width: 10),
          // سوییچِ کوچک‌شده هنوز جای اصلیِ خود را در Row اشغال می‌کند و
          // ~۹ پیکسل فاصله‌ی اضافه از لبه می‌سازد؛ با ۱۱- پیکسل جابه‌جایی
          // فاصله‌ی چپ نصف می‌شود (عدد را کم/زیاد کنید تا تنظیم شود)
          Transform.translate(
            offset: const Offset(-11, 0),
            child: AppSwitch(
              value: value,
              onChanged: onChanged,
              activeColor: c.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dateTile(
    AppColors c, {
    required IconData icon,
    required String label,
    String? value,
    required String hint,
    required VoidCallback onTap,
    bool highlight = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: _labeledRow(
        c,
        highlight: highlight,
        icon: icon,
        label: label,
        field: Row(
          children: [
            Expanded(
              child: Text(
                value ?? hint,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13,
                  color: value != null ? c.textStrong : c.textMuted,
                ),
              ),
            ),
            if (value != null)
              Icon(Icons.check_circle_rounded, color: c.primary, size: 15),
          ],
        ),
      ),
    );
  }

  Widget _prioritySelector(AppColors c) => Row(
    children: [
      _prioBtn(c, 'بالا', 'high', c.danger),
      const SizedBox(width: 8),
      _prioBtn(c, 'متوسط', 'medium', c.warning),
      const SizedBox(width: 8),
      _prioBtn(c, 'پایین', 'low', c.success),
    ],
  );

  Widget _prioBtn(AppColors c, String label, String val, Color color) {
    final selected = _priority == val;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _priority = val),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.14)
                : glassFieldFill(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? color : c.borderSoft),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? color : c.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _typeSelector(AppColors c) => Row(
    children: [
      _typeBtn(c, 'مقطعی', 'periodic', Icons.event_note_rounded),
      const SizedBox(width: 10),
      _typeBtn(c, 'دوره‌ای', 'continuous', Icons.repeat_rounded),
    ],
  );

  Widget _typeBtn(AppColors c, String label, String val, IconData icon) {
    final selected = _taskType == val;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _taskType = val),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: selected ? c.primary : glassFieldFill(context),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? c.primary : c.borderSoft),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : c.textMuted,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : c.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// گزینه‌هایِ «نوع دوره»: نام و آیکن
  static const Map<String, (String, IconData)> _periodOptions = {
    'daily': ('روزانه', Icons.today_rounded),
    'weekly': ('هفتگی', Icons.view_week_rounded),
    'monthly': ('ماهانه', Icons.calendar_month_rounded),
    'weekdays': ('روزهای خاص هفته', Icons.event_repeat_rounded),
    'interval': ('هر چند روز', Icons.schedule_rounded),
  };

  /// 🔧 طبق درخواست: باتم‌شیتِ «دوره تکرار» مطابقِ طرح — کارت برایِ هر گزینه،
  /// بدونِ تیک؛ «روزهای خاص هفته» و «هر چند روز» فلش دارند (تنظیمِ بیشتر
  /// بعد از انتخاب در همین صفحه)؛ انتخاب با «اعمال انتخاب» ثبت می‌شود
  void _showPeriodSheet(AppColors c) {
    _dismissKeyboard();
    var picked = _periodType;
    showModalBottomSheet(
      backgroundColor: Colors.transparent,
      context: context,
      isScrollControlled: true,

      builder: (ctx) => GlassSheet(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (ctx, setS) => SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: c.borderSoft,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'دوره تکرار',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: c.textStrong,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'این کار چند وقت یکبار تکرار شود؟',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: c.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        InkWell(
                          onTap: () => Navigator.pop(ctx),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: dashGlassDecoration(
                              context,
                              radius: 12,
                            ),
                            child: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: c.textStrong,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    for (final e in _periodOptions.entries) ...[
                      _periodCard(
                        c,
                        label: e.value.$1,
                        icon: e.value.$2,
                        selected: e.key == picked,
                        // روزهای خاص / هر چند روز تنظیمِ بیشتری دارند → فلش
                        hasMore: e.key == 'weekdays' || e.key == 'interval',
                        // «روزهای خاص هفته» → باتم‌شیتِ انتخابِ روزها
                        // «روزهای خاص هفته» / «هر چند روز» → باتم‌شیتِ خودشان
                        onTap: e.key == 'weekdays'
                            ? () {
                                Navigator.pop(ctx);
                                _showWeekdaysSheet(c);
                              }
                            : e.key == 'interval'
                            ? () {
                                Navigator.pop(ctx);
                                _showIntervalSheet(c);
                              }
                            : () => setS(() => picked = e.key),
                      ),
                      const SizedBox(height: 10),
                    ],
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 52,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF8E57FE), Color(0xFF7C4DFF)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              setState(() => _periodType = picked);
                              Navigator.pop(ctx);
                            },
                            child: const Center(
                              child: Text(
                                'اعمال انتخاب',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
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

  static const _weekdayNames = [
    (6, 'شنبه'),
    (0, 'یکشنبه'),
    (1, 'دوشنبه'),
    (2, 'سه‌شنبه'),
    (3, 'چهارشنبه'),
    (4, 'پنجشنبه'),
  ];

  /// 🔧 طبق درخواست: باتم‌شیتِ «روزهای خاص هفته» مطابقِ طرح (بدونِ بخشِ
  /// «نوع تکرار»)؛ با دکمه‌ی پایین روزها ثبت و نوعِ دوره «روزهای خاص» می‌شود
  void _showWeekdaysSheet(AppColors c) {
    _dismissKeyboard();
    final picked = {..._periodWeekdays};
    showModalBottomSheet(
      backgroundColor: Colors.transparent,
      context: context,
      isScrollControlled: true,

      builder: (ctx) => GlassSheet(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (ctx, setS) {
              final names = [
                for (final d in _weekdayNames)
                  if (picked.contains(d.$1)) d.$2,
              ];
              return SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: c.borderSoft,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'روزهای خاص هفته',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: c.textStrong,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'یک یا چند روز را انتخاب کن',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: c.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _sheetCloseButton(c, () => Navigator.pop(ctx)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: dashGlassDecoration(context, radius: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var row = 0; row < 2; row++) ...[
                              if (row > 0) const SizedBox(height: 10),
                              Row(
                                children: [
                                  for (var col = 0; col < 3; col++) ...[
                                    if (col > 0) const SizedBox(width: 10),
                                    Expanded(
                                      child: _weekdayTile(
                                        c,
                                        _weekdayNames[row * 3 + col].$2,
                                        picked.contains(
                                          _weekdayNames[row * 3 + col].$1,
                                        ),
                                        () => setS(() {
                                          final d =
                                              _weekdayNames[row * 3 + col].$1;
                                          if (!picked.remove(d)) picked.add(d);
                                        }),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                            const SizedBox(height: 14),
                            Text(
                              names.isEmpty
                                  ? 'هنوز روزی انتخاب نشده'
                                  : 'روزهای انتخاب‌شده: ${names.join('، ')}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: c.primary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'اگر یکی از روزهای انتخاب‌شده تعطیل رسمی باشد، آن روز دوره ندارد.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.textMuted,
                                height: 1.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _sheetPrimaryButton(
                        c,
                        picked.isEmpty
                            ? 'حداقل یک روز را انتخاب کن'
                            : '${toPersianDigits('${picked.length}')} روز انتخاب شد',
                        picked.isEmpty
                            ? null
                            : () {
                                setState(() {
                                  _periodType = 'weekdays';
                                  _periodWeekdays
                                    ..clear()
                                    ..addAll(picked);
                                });
                                Navigator.pop(ctx);
                              },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // هم‌خوان با PE_INTERVAL_MIN / PE_INTERVAL_MAX سرور (period-engine.php)
  static const _intervalMin = 2;
  static const _intervalMax = 365;

  /// 🔧 طبق درخواست: باتم‌شیتِ «هر چند روز» مطابقِ طرح (بدونِ «نوع تکرار»)
  void _showIntervalSheet(AppColors c) {
    _dismissKeyboard();
    var n = int.tryParse(toEnglishDigits(_intervalController.text.trim())) ?? 3;
    n = n.clamp(_intervalMin, _intervalMax);
    final field = TextEditingController(text: toPersianDigits('$n'));
    showModalBottomSheet(
      backgroundColor: Colors.transparent,
      context: context,
      isScrollControlled: true,

      builder: (ctx) => GlassSheet(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (ctx, setS) {
              void setN(int v) => setS(() {
                n = v.clamp(_intervalMin, _intervalMax);
                field.text = toPersianDigits('$n');
              });
              final typed = int.tryParse(toEnglishDigits(field.text.trim()));
              final valid =
                  typed != null &&
                  typed >= _intervalMin &&
                  typed <= _intervalMax;
              Widget stepBtn(IconData icon, VoidCallback? onTap) => Material(
                color: c.primary.withValues(alpha: onTap == null ? 0.08 : 0.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: c.primary.withValues(alpha: 0.35)),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: onTap,
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Icon(
                      icon,
                      color: onTap == null ? c.textMuted : c.textStrong,
                    ),
                  ),
                ),
              );
              return Padding(
                // کیبورد رویِ فیلد نیفتد
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(ctx).bottom,
                ),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: c.borderSoft,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'هر چند روز',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: c.textStrong,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'تعداد روز بین دو تکرار را تنظیم کنید.',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: c.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _sheetCloseButton(c, () => Navigator.pop(ctx)),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: dashGlassDecoration(context, radius: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  stepBtn(
                                    Icons.remove_rounded,
                                    n > _intervalMin ? () => setN(n - 1) : null,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: SizedBox(
                                      height: 52,
                                      child: TextField(
                                        controller: field,
                                        cursorWidth: 3,
                                        keyboardType: TextInputType.number,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                          color: c.textStrong,
                                        ),
                                        onChanged: (v) => setS(() {
                                          final t = int.tryParse(
                                            toEnglishDigits(v.trim()),
                                          );
                                          if (t != null) n = t;
                                        }),
                                        decoration: InputDecoration(
                                          filled: true,
                                          fillColor: glassFieldFill(context),
                                          contentPadding: EdgeInsets.zero,
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            borderSide: BorderSide(
                                              color: c.borderSoft,
                                            ),
                                          ),
                                          enabledBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            borderSide: BorderSide(
                                              color: c.borderSoft,
                                            ),
                                          ),
                                          focusedBorder: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            borderSide: BorderSide(
                                              color: c.primary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  stepBtn(
                                    Icons.add_rounded,
                                    n < _intervalMax ? () => setN(n + 1) : null,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Text(
                                valid
                                    ? toPersianDigits('هر $typed روز یکبار')
                                    : toPersianDigits(
                                        'عددی بین $_intervalMin تا $_intervalMax وارد کنید',
                                      ),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: valid ? c.primary : c.danger,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'تکرار از تاریخ شروع محاسبه می‌شود.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: c.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _sheetPrimaryButton(
                          c,
                          'تأیید فاصله',
                          valid
                              ? () {
                                  setState(() {
                                    _periodType = 'interval';
                                    _intervalController.text = toPersianDigits(
                                      '$typed',
                                    );
                                  });
                                  Navigator.pop(ctx);
                                }
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _weekdayTile(
    AppColors c,
    String label,
    bool selected,
    VoidCallback onTap,
  ) => Material(
    color: selected ? c.primary : glassFieldFill(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: selected ? c.primary : c.borderSoft),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SizedBox(
        height: 46,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (selected) ...[
              const Icon(
                Icons.check_circle_rounded,
                size: 17,
                color: Colors.white,
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : c.textStrong,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _sheetCloseButton(AppColors c, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      width: 40,
      height: 40,
      decoration: dashGlassDecoration(context, radius: 12),
      child: Icon(Icons.close_rounded, size: 20, color: c.textStrong),
    ),
  );

  /// دکمه‌ی اصلیِ پایینِ باتم‌شیت‌ها (بنفش)؛ onTap=null → غیرفعال
  Widget _sheetPrimaryButton(AppColors c, String label, VoidCallback? onTap) =>
      SizedBox(
        height: 52,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: onTap == null
                ? null
                : const LinearGradient(
                    colors: [Color(0xFF8E57FE), Color(0xFF7C4DFF)],
                  ),
            color: onTap == null ? c.surfaceContainerHigh : null,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    color: onTap == null ? c.textMuted : Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _periodCard(
    AppColors c, {
    required String label,
    required IconData icon,
    required bool selected,
    required bool hasMore,
    required VoidCallback onTap,
  }) => Material(
    color: selected
        ? c.primary.withValues(alpha: 0.14)
        : glassFieldFill(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(
        color: selected ? c.primary.withValues(alpha: 0.7) : c.borderSoft,
        width: selected ? 1.4 : 1,
      ),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: selected
                    ? c.primary.withValues(alpha: 0.22)
                    : c.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 18,
                color: selected ? c.primary : c.textMuted,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  color: c.textStrong,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            if (hasMore)
              // فلش رو به راست (برعکسِ طرح) — بدونِ آینه شدن در RTL
              Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: c.textMuted,
                textDirection: TextDirection.ltr,
              ),
          ],
        ),
      ),
    ),
  );

  Widget _periodSelector(AppColors c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // 🔧 طبق درخواست: به‌جایِ لیستِ کشویی، مثلِ بقیه‌ی انتخاب‌گرهایِ همین
      // صفحه (گروه، مسئول) — لمسِ کادر باتم‌شیتِ «نوع دوره» را باز می‌کند
      Material(
        color: glassFieldFill(context),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _showPeriodSheet(c),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: glassFieldBorder(context)),
            ),
            child: Row(
              children: [
                Icon(
                  _periodOptions[_periodType]?.$2 ?? Icons.repeat_rounded,
                  size: 18,
                  color: c.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _periodOptions[_periodType]?.$1 ?? '',
                    style: TextStyle(fontSize: 13, color: c.textStrong),
                  ),
                ),
                Icon(Icons.keyboard_arrow_down_rounded, color: c.textMuted),
              ],
            ),
          ),
        ),
      ),
      if (_periodType == 'weekdays') ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: const [
            [6, 'شنبه'],
            [0, 'یکشنبه'],
            [1, 'دوشنبه'],
            [2, 'سه‌شنبه'],
            [3, 'چهارشنبه'],
            [4, 'پنجشنبه'],
          ].map((d) => _weekdayChip(c, d[0] as int, d[1] as String)).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          'اگر یکی از این روزها تعطیل رسمی باشد، آن روز دوره ندارد.',
          style: TextStyle(fontSize: 11, color: c.textMuted),
        ),
      ],
      if (_periodType == 'interval') ...[
        const SizedBox(height: 10),
        Row(
          children: [
            Text('هر', style: TextStyle(fontSize: 13, color: c.textMuted)),
            const SizedBox(width: 8),
            SizedBox(
              width: 80,
              child: TextField(
                cursorWidth: 3,
                controller: _intervalController,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(isDense: true, hintText: '۹'),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'روز یک‌بار (از تاریخ شروع)',
              style: TextStyle(fontSize: 13, color: c.textMuted),
            ),
          ],
        ),
      ],
    ],
  );

  Widget _weekdayChip(AppColors c, int dow, String label) {
    final selected = _periodWeekdays.contains(dow);
    return GestureDetector(
      onTap: () => setState(() {
        if (!_periodWeekdays.remove(dow)) _periodWeekdays.add(dow);
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? c.primary : glassFieldFill(context),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? c.primary : c.borderSoft),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : c.textMuted,
          ),
        ),
      ),
    );
  }

  Color _parseGroupColor(AppColors c, String? hex) {
    if (hex == null || hex.isEmpty) return c.primary;
    try {
      return Color(int.parse('FF${hex.replaceAll('#', '')}', radix: 16));
    } catch (_) {
      return c.primary;
    }
  }

  Widget _groupPicker(AppColors c) {
    final hasSelection = _selectedGroupId != null;
    Color dotColor = c.textMuted;
    if (hasSelection) {
      final g = _groups.firstWhere(
        (e) => e['id'] == _selectedGroupId,
        orElse: () => null,
      );
      if (g != null) dotColor = _parseGroupColor(c, g['color']);
    }
    return GestureDetector(
      onTap: () => _showGroupSheet(c),
      child: _labeledRow(
        c,
        highlight: true,
        icon: Icons.folder_outlined,
        label: 'گروه کار',
        field: Row(
          children: [
            if (hasSelection) ...[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                _groupLabel,
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 13, color: c.textStrong),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(
              hasSelection ? Icons.close_rounded : Icons.expand_more_rounded,
              color: c.textMuted,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  void _showGroupSheet(AppColors c) {
    _dismissKeyboard();
    showModalBottomSheet(
      backgroundColor: Colors.transparent,
      context: context,

      builder: (_) => GlassSheet(
        child: Column(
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
            const SizedBox(height: 16),
            Text(
              'انتخاب گروه',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: c.textStrong,
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    leading: Icon(Icons.block, color: c.textMuted, size: 20),
                    title: Text(
                      'بدون گروه',
                      style: TextStyle(color: c.textStrong),
                    ),
                    onTap: () {
                      setState(() {
                        _selectedGroupId = null;
                        _groupLabel = 'بدون گروه';
                      });
                      AppNav.back();
                    },
                  ),
                  ..._groups.map((g) {
                    final color = _parseGroupColor(c, g['color']);
                    return ListTile(
                      leading: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      title: Text(
                        g['name'] ?? '',
                        style: TextStyle(color: c.textStrong),
                      ),
                      onTap: () {
                        setState(() {
                          _selectedGroupId = g['id'];
                          _groupLabel = g['name'] ?? '';
                        });
                        AppNav.back();
                      },
                    );
                  }),
                  // 🔧 این میانبر دقیقاً همان شیتِ مدیریتیِ کاملِ گروه‌هاست
                  // (مثلِ منوی کناری) — پس همان دو محورِ نقش+پلن را دارد:
                  // اگر نقش اجازه ندهد، میانبر کاملاً مخفی می‌شود؛ اگر پلن
                  // قفل کند، کم‌رنگ+قفل‌دار می‌ماند
                  if (hasOrgPermission(
                    _myRole,
                    OrgPermission.manageTaskGroups,
                  )) ...[
                    Divider(height: 12, color: glassDivider(context)),
                    PlanGate(
                      feature: PlanFeature.managementGroups,
                      label: 'مدیریت گروه‌ها',
                      child: ListTile(
                        leading: Icon(
                          Icons.settings_outlined,
                          color: c.primary,
                          size: 20,
                        ),
                        title: Text(
                          'مدیریت گروه‌ها',
                          style: TextStyle(color: c.primary),
                        ),
                        onTap: () {
                          AppNav.back();
                          showTaskGroupManagementSheet(
                            context,
                            onChanged: _loadGroups,
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _assigneePicker(AppColors c) {
    final hasSelection = _assigneeType != 'self';
    return GestureDetector(
      onTap: () => _showAssigneeSheet(c),
      child: _labeledRow(
        c,
        icon: Icons.person_outline_rounded,
        label: 'واگذاری به',
        field: Row(
          children: [
            Expanded(
              child: Text(
                _assigneeLabel,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13,
                  color: hasSelection ? c.primary : c.textStrong,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.expand_more_rounded, color: c.textMuted, size: 16),
          ],
        ),
      ),
    );
  }

  void _showAssigneeSheet(AppColors c) {
    _dismissKeyboard();
    showModalBottomSheet(
      backgroundColor: Colors.transparent,
      context: context,
      isScrollControlled: true,

      builder: (_) => GlassSheet(
        child: _AssigneeSelectSheet(
          users: _users,
          sections: _sections,
          isSupervisor: _isSupervisor,
          onSelected: _selectAssignee,
        ),
      ),
    );
  }

  void _selectAssignee(String type, dynamic value, String label) {
    setState(() {
      _assigneeType = type;
      _assigneeValue = value;
      _assigneeLabel = label;
    });
  }

  // 🔧 طبق درخواست: فقط ردیفِ «افزودنِ آیتمِ جدید» کنارِ برچسبِ
  // «چک‌لیست» در یک خط می‌آید؛ آیتم‌هایِ از قبل اضافه‌شده در فهرستِ
  // جدا (زیرش) می‌مانند
  Widget _checklistAddField(AppColors c) {
    return Row(
      children: [
        GestureDetector(
          onTap: _addChecklistItem,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: c.primary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.add, color: Colors.white, size: 16),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            cursorWidth: 3,
            controller: _checklistController,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 14.5, color: c.textStrong),
            decoration: InputDecoration(
              hintText: 'افزودن آیتم جدید...',
              hintStyle: TextStyle(color: c.textMuted, fontSize: 12.5),
              isDense: true,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
            ),
            onSubmitted: (_) => _addChecklistItem(),
          ),
        ),
      ],
    );
  }

  Widget _checklistItemsList(AppColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _checklistItems.asMap().entries.map((entry) {
        final i = entry.key;
        final item = entry.value;
        final hasDesc = item.description.trim().isNotEmpty;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: glassFieldFill(context),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => setState(() => _checklistItems.removeAt(i)),
                child: Icon(Icons.close_rounded, size: 18, color: c.textMuted),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      item.title,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 13, color: c.textStrong),
                    ),
                    if (hasDesc) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.description,
                        textAlign: TextAlign.right,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: c.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // 🔧 طبق درخواست: افزودن/ویرایشِ توضیحِ آیتم — مثلِ آیکنِ
              // گفتگویِ نسخه‌ی وب
              GestureDetector(
                onTap: () => _editChecklistItemDescription(i),
                child: Icon(
                  hasDesc
                      ? Icons.chat_bubble_rounded
                      : Icons.chat_bubble_outline_rounded,
                  size: 16,
                  color: hasDesc ? c.primary : c.textMuted,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // 🔧 طبق درخواست: به‌جای کادرِ بزرگِ «انتخاب/آپلود»، فقط یک دکمه‌ی
  // «+» کنارِ برچسبِ «فایل‌های پیوست» در یک خط
  Widget _attachmentsAddField(AppColors c) {
    return Row(
      children: [
        // 🔧 طبق درخواست: بعد از انتخابِ فایل، متنِ «برای افزودنِ فایلِ
        // دیگر…» نمایش داده نمی‌شود (دکمه‌ی + سرِ جایش می‌ماند)
        Expanded(
          child: _pickedFiles.isEmpty
              ? Text(
                  'فایلی انتخاب نشده',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 12, color: c.textMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: _openAttachmentSheet,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: c.primary,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.add, color: Colors.white, size: 16),
          ),
        ),
      ],
    );
  }

  Widget _attachmentsList(AppColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _pickedFiles.asMap().entries.map((entry) {
        final i = entry.key;
        final file = entry.value;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: glassFieldFill(context),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => setState(() => _pickedFiles.removeAt(i)),
                child: Icon(Icons.close_rounded, size: 18, color: c.textMuted),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  file.name,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 13, color: c.textStrong),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // 🔧 طبق درخواست: صدا = زمان + حجم، بقیه (عکس/ویدیو/سند) = حجم
              const SizedBox(width: 8),
              Text(
                attachmentMeta(file),
                style: TextStyle(fontSize: 11.5, color: c.textMuted),
              ),
              const SizedBox(width: 10),
              Icon(
                isAudioAttachment(file)
                    ? Icons.mic_none_rounded
                    : Icons.insert_drive_file_outlined,
                size: 18,
                color: c.textMuted,
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

// ════════════════════════════════════════════════════════════
// مودالِ انتخابِ مسئول، با قابلیتِ جستجو
// ════════════════════════════════════════════════════════════
class _AssigneeSelectSheet extends StatefulWidget {
  final List<dynamic> users;
  final List<dynamic> sections;
  final bool isSupervisor;
  final void Function(String type, dynamic value, String label) onSelected;

  const _AssigneeSelectSheet({
    required this.users,
    required this.sections,
    required this.isSupervisor,
    required this.onSelected,
  });

  @override
  State<_AssigneeSelectSheet> createState() => _AssigneeSelectSheetState();
}

class _AssigneeSelectSheetState extends State<_AssigneeSelectSheet> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _userLabel(dynamic u) {
    final name = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
    return name.isEmpty ? (u['phone']?.toString() ?? 'بدون نام') : name;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final q = _query.trim().toLowerCase();

    List<String> sectionFields(dynamic s) => [
      (s['section_label'] ?? s['section_key'] ?? '').toString(),
    ];
    List<String> userFields(dynamic u) => [
      _userLabel(u),
      (u['phone'] ?? '').toString(),
    ];
    final filteredSections = q.isEmpty
        ? widget.sections
        : rankBySearch<dynamic>(
            widget.sections.where(
              (s) => searchMatches(_query, sectionFields(s)),
            ),
            _query,
            sectionFields,
          );

    final filteredUsers = q.isEmpty
        ? widget.users
        : rankBySearch<dynamic>(
            widget.users.where((u) => searchMatches(_query, userFields(u))),
            _query,
            userFields,
          );

    final showSelfOption = q.isEmpty || 'خودم'.contains(q);
    final showGroupOptions = q.isEmpty;

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (ctx, scrollController) => Column(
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
          const SizedBox(height: 16),
          Text(
            'انتخاب مسئول',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: c.textStrong,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              cursorWidth: 3,
              controller: _searchController,
              onChanged: (v) => setState(() => _query = v),
              style: TextStyle(color: c.textStrong, fontSize: 14.5),
              decoration: InputDecoration(
                hintText: 'جستجوی نام یا واحد...',
                hintStyle: TextStyle(color: c.textMuted, fontSize: 13),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: c.textMuted,
                  size: 20,
                ),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          color: c.textMuted,
                          size: 18,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: glassFieldFill(context),
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: glassFieldBorder(context)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child:
                (filteredSections.isEmpty &&
                    filteredUsers.isEmpty &&
                    !showSelfOption)
                ? Center(
                    child: Text(
                      'نتیجه‌ای یافت نشد',
                      style: TextStyle(color: c.textMuted, fontSize: 13),
                    ),
                  )
                : ListView(
                    controller: scrollController,
                    children: [
                      if (showSelfOption)
                        _tile(
                          c,
                          icon: Icons.person,
                          color: c.textMuted,
                          label: 'خودم',
                          onTap: () => _select('self', null, 'خودم'),
                        ),
                      if (filteredSections.isNotEmpty) ...[
                        _header(c, 'واحدها'),
                        if (widget.isSupervisor && showGroupOptions)
                          _tile(
                            c,
                            icon: Icons.groups,
                            color: c.primary,
                            label: 'همه واحدها',
                            meta:
                                '${widget.users.length} نفر — یک تسک برای هر نفر',
                            onTap: () => _select(
                              'all_sections',
                              '__all__',
                              'همه واحدها',
                            ),
                          ),
                        ...filteredSections.map((s) {
                          final key = s['section_key'];
                          final label = s['section_label'] ?? key;
                          final count = widget.users
                              .where((u) => u['activity_section'] == key)
                              .length;
                          return _tile(
                            c,
                            icon: Icons.folder_outlined,
                            color: c.warning,
                            label: label,
                            meta: count > 0 ? '$count نفر' : 'بدون عضو',
                            onTap: () => _select('section', key, label),
                          );
                        }),
                      ],
                      if (filteredUsers.isNotEmpty || showGroupOptions) ...[
                        _header(c, 'کاربران'),
                        if (widget.isSupervisor && showGroupOptions)
                          _tile(
                            c,
                            icon: Icons.people,
                            color: c.primary,
                            label: 'همه کاربران',
                            meta:
                                '${widget.users.length} نفر — یک تسک برای هر نفر',
                            onTap: () => _select(
                              'all_users',
                              '__all_users__',
                              'همه کاربران',
                            ),
                          ),
                        ...filteredUsers.map((u) {
                          final display = _userLabel(u);
                          return _tile(
                            c,
                            avatar: display.isNotEmpty ? display[0] : '?',
                            label: display,
                            onTap: () => _select('user', u['id'], display),
                          );
                        }),
                      ],
                      const SizedBox(height: 20),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  void _select(String type, dynamic value, String label) {
    widget.onSelected(type, value, label);
    Navigator.of(context).pop();
  }

  Widget _header(AppColors c, String text) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    color: glassFieldFill(context),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: c.textMuted,
      ),
    ),
  );

  Widget _tile(
    AppColors c, {
    IconData? icon,
    Color? color,
    String? avatar,
    required String label,
    String? meta,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: avatar != null
          ? CircleAvatar(
              radius: 16,
              backgroundColor: c.primary.withValues(alpha: 0.1),
              child: Text(
                avatar,
                style: TextStyle(color: c.primary, fontSize: 13),
              ),
            )
          : CircleAvatar(
              radius: 16,
              backgroundColor: (color ?? c.textMuted).withValues(alpha: 0.15),
              child: Icon(icon, color: color, size: 18),
            ),
      title: Text(label, style: TextStyle(fontSize: 14, color: c.textStrong)),
      subtitle: meta != null
          ? Text(meta, style: TextStyle(fontSize: 11, color: c.textMuted))
          : null,
      onTap: onTap,
    );
  }
}
