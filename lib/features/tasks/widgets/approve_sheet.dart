import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/navigation/app_nav.dart';
import '../../../core/plan/plan_access.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/theme/app_radius.dart';
import '../../subscription/plan_gate.dart';

// 🔧 طبق درخواست: تأیید و رد در تمامِ صفحه‌ها باتم‌شیت و یک‌شکل است؛ برای
// تأیید/ردِ تازه هم همین‌ها را صدا بزنید، نه یک پنجره‌ی جدا. «تأیید کار» و «رد»
// شکلِ منو دارند (_openMenuSheet)؛ «بررسی درخواست» سربرگ و دکمه دارد (_openSheet).

/// یک دکمه‌ی فوترِ شیت
Widget _sheetButton({
  required String label,
  IconData? icon,
  required Color background,
  required Color foreground,
  Color? border,
  required VoidCallback onTap,
}) {
  return SizedBox(
    height: 38,
    child: TextButton.icon(
      onPressed: onTap,
      icon: icon == null ? null : Icon(icon, size: 16, color: foreground),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: foreground,
        ),
      ),
      style: TextButton.styleFrom(
        backgroundColor: background,
        padding: EdgeInsets.symmetric(horizontal: icon == null ? 14 : 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.button + 3),
          side: border == null ? BorderSide.none : BorderSide(color: border),
        ),
      ),
    ),
  );
}

Widget _cancelButton() => _sheetButton(
  label: 'انصراف',
  background: const Color(0xFF6C757D),
  foreground: Colors.white,
  onTap: () => AppNav.back(),
);

/// فیلدِ چندخطیِ توضیح/دلیل. 🔧 طبق درخواست: برچسبِ بالایِ کادر ندارد؛
/// اختیاری/الزامی‌بودن در متنِ راهنمای داخلِ کادر می‌آید
Widget _notesField(
  AppColors c, {
  required String hint,
  required TextEditingController controller,
  required Color focusColor,
  required ValueNotifier<String?> error,
}) => ValueListenableBuilder<String?>(
  valueListenable: error,
  builder: (_, errorText, _) => TextField(
    cursorWidth: 3,
    controller: controller,
    onChanged: (_) => error.value = null,
    minLines: 3,
    maxLines: 5,
    keyboardType: TextInputType.multiline,
    style: TextStyle(color: c.textStrong, fontSize: 15),
    decoration: InputDecoration(
      hintText: hint,
      errorText: errorText,
      hintStyle: TextStyle(color: c.textMuted, fontSize: 13),
      contentPadding: const EdgeInsets.all(12),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: c.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: c.danger),
      ),
      errorStyle: TextStyle(color: c.danger, fontSize: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: c.borderSoft),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: focusColor),
      ),
    ),
  ),
);

/// بدنه‌ی مشترک: دستگیره، سربرگ با آیکن و بستن، عنوانِ کار، محتوا، دکمه‌ها.
/// فاصله‌ی صفحه‌کلید را خودِ Get.bottomSheet اضافه می‌کند (اینجا دوباره نه).
void _openSheet({
  required IconData icon,
  required Color Function(AppColors c) iconColor,
  required String title,
  required dynamic task,
  required List<Widget> Function(AppColors c) body,
  required List<Widget> Function(AppColors c) buttons,
}) {
  final taskTitle = (task == null ? '' : (task['title'] ?? '')).toString();

  Get.bottomSheet(
    Builder(
      builder: (ctx) {
        final c = AppColors.of(ctx);
        return GlassSheet(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              bottom: 8 + MediaQuery.viewPaddingOf(ctx).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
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
                // سربرگ
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                  child: Row(
                    children: [
                      Icon(icon, color: iconColor(c), size: 20),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.textStrong,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => AppNav.back(),
                        icon: Icon(Icons.close_rounded, color: c.textMuted),
                        tooltip: 'بستن',
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: c.borderSoft),
                // بدنه
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (taskTitle.isNotEmpty) ...[
                        Text(
                          taskTitle,
                          style: TextStyle(fontSize: 12.5, color: c.textMuted),
                        ),
                        const SizedBox(height: 10),
                      ],
                      ...body(c),
                    ],
                  ),
                ),
                Divider(height: 1, color: c.borderSoft),
                // دکمه‌ها — مثلِ فوترِ وب، چسبیده به سمتِ چپ
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 6,
                    children: [_cancelButton(), ...buttons(c)],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
  );
}

/// باتم‌شیتِ منومانند: دستگیره، عنوانِ وسط‌چین و زیرش [children]
void _openMenuSheet({
  required String title,
  required List<Widget> Function(AppColors c) children,
}) {
  Get.bottomSheet(
    Builder(
      builder: (ctx) {
        final c = AppColors.of(ctx);
        return GlassSheet(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              top: 12,
              bottom: 12 + MediaQuery.viewPaddingOf(ctx).bottom,
            ),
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
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: c.textStrong,
                  ),
                ),
                const SizedBox(height: 12),
                ...children(c),
              ],
            ),
          ),
        );
      },
    ),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
  );
}

/// یک ردیفِ گزینه — هم‌شکلِ منویِ سه‌نقطه (task_quick_actions_sheet.dart)
Widget _actionRow(
  AppColors c, {
  required IconData icon,
  required String label,
  required Color color,
  required VoidCallback onTap,
}) => ListTile(
  leading: Icon(icon, color: color),
  title: Text(
    label,
    style: TextStyle(
      color: c.textStrong,
      fontWeight: FontWeight.w600,
      fontSize: 14,
    ),
  ),
  onTap: onTap,
);

/// گرفتنِ توضیح/دلیل: عنوانِ وسط‌چین، نامِ کار، کادرِ متن و دکمه‌ی انجام در سمتِ چپ
void _openNotesSheet({
  required String title,
  required dynamic task,
  required String hint,
  required IconData icon,
  required String actionLabel,
  required Color Function(AppColors c) color,
  required void Function(String notes) onSubmit,
  bool notesRequired = false,
}) {
  final controller = TextEditingController();
  // خطا زیرِ خودِ کادر؛ اسنک‌بار رویِ دکمه‌ی انجام می‌افتاد و آن را می‌پوشاند
  final error = ValueNotifier<String?>(null);
  final taskTitle = (task == null ? '' : (task['title'] ?? '')).toString();

  _openMenuSheet(
    title: title,
    children: (c) => [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (taskTitle.isNotEmpty) ...[
              Text(
                taskTitle,
                style: TextStyle(fontSize: 12.5, color: c.textMuted),
              ),
              const SizedBox(height: 10),
            ],
            _notesField(
              c,
              hint: hint,
              controller: controller,
              focusColor: color(c),
              error: error,
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
        child: Align(
          // سمتِ چپ (انتهایِ سطر در راست‌به‌چپ)
          alignment: AlignmentDirectional.centerEnd,
          child: _sheetButton(
            icon: icon,
            label: actionLabel,
            background: color(c),
            foreground: Colors.white,
            onTap: () {
              final notes = controller.text.trim();
              if (notesRequired && notes.isEmpty) {
                error.value = 'دلیل رد الزامی است';
                return;
              }
              AppNav.back();
              onSubmit(notes);
            },
          ),
        ),
      ),
    ],
  );
}

/// 🔧 طبق درخواست: «تأیید کار» اول فقط گزینه‌ها را مثلِ منو نشان می‌دهد (تأیید،
/// تأیید و نگه‌داری، تأیید و ارجاع)؛ بعد از انتخاب، توضیحِ اختیاری گرفته می‌شود.
/// «ارجاع» مستقیم به انتخابِ همکار می‌رود که خودش کادرِ توضیح دارد.
///
/// شرط‌ها مثلِ وب: «نگهداری» فقط کارِ مقطعیِ غیرروتین، «ارجاع» فقط کارِ غیرروتین.
void showApproveSheet({
  required dynamic task,
  required void Function(String notes) onApprove,
  required void Function(String notes) onKeep,
  required void Function(String notes) onDelegate,
}) {
  final isWorkflow =
      task['is_workflow_task'] == 1 || task['is_workflow_task'] == true;
  final canKeep = !isWorkflow && task['task_type'] == 'periodic';

  void askNotes(
    String title,
    IconData icon,
    Color Function(AppColors c) color,
    void Function(String notes) onSubmit,
  ) => _openNotesSheet(
    title: title,
    task: task,
    hint: 'توضیحات (اختیاری)...',
    icon: icon,
    actionLabel: title,
    color: color,
    onSubmit: onSubmit,
  );

  void approve() => askNotes(
    'تأیید کار',
    Icons.check_circle_outline_rounded,
    (c) => c.success,
    onApprove,
  );

  // کارِ روتین فقط «تأیید» دارد؛ منویِ تک‌گزینه‌ای نشان داده نمی‌شود
  if (isWorkflow) {
    approve();
    return;
  }

  _openMenuSheet(
    title: 'تأیید کار',
    children: (c) => [
      _actionRow(
        c,
        icon: Icons.check_circle_outline_rounded,
        label: 'تأیید',
        color: c.success,
        onTap: () {
          AppNav.back();
          approve();
        },
      ),
      if (canKeep)
        _actionRow(
          c,
          icon: Icons.person_outline_rounded,
          label: 'تأیید و نگه‌داری',
          color: c.primary,
          onTap: () {
            AppNav.back();
            askNotes(
              'تأیید و نگه‌داری',
              Icons.person_outline_rounded,
              (c) => c.primary,
              onKeep,
            );
          },
        ),
      _actionRow(
        c,
        icon: Icons.send_rounded,
        label: 'تأیید و ارجاع',
        color: const Color(0xFFF59E0B),
        onTap: () {
          if (!checkPlanAccess(PlanFeature.delegate, label: 'ارجاع کار')) {
            return;
          }
          AppNav.back();
          onDelegate('');
        },
      ),
    ],
  );
}

/// 🔧 طبق درخواست: «رد» هم‌شکلِ «تأیید کار»: عنوانِ وسط‌چین، کادرِ دلیل و دکمه‌ی
/// «رد کردن». دلیل الزامی است؛ شیت قبل از اجرای [onReject] بسته می‌شود.
///
/// همین شیت برای ردِ درخواست‌ها هم استفاده می‌شود (اتمام کار، تمدید موعد،
/// رفع تأخیر، تمدید دوره) — با [title] و [reasonRequired] خودشان.
void showRejectSheet({
  required dynamic task,
  required void Function(String notes) onReject,
  String title = 'رد کار',
  bool reasonRequired = true,
}) => _openNotesSheet(
  title: title,
  task: task,
  hint: reasonRequired ? 'دلیل رد (الزامی)...' : 'دلیل رد (اختیاری)...',
  icon: Icons.cancel_outlined,
  actionLabel: 'رد کردن',
  color: (c) => c.danger,
  onSubmit: onReject,
  notesRequired: reasonRequired,
);

/// بررسیِ یک درخواست (تمدید موعد، رفع تأخیر، تمدید دوره، اتمام کار):
/// اطلاعاتِ درخواست + انصراف / تأیید / رد. «رد» شیتِ [showRejectSheet] را با
/// [rejectTitle] باز می‌کند. سطرهایِ خالیِ [info] نمایش داده نمی‌شوند.
void showReviewRequestSheet({
  required dynamic task,
  required String title,
  required List<(String, String)> info,
  required VoidCallback onApprove,
  required String rejectTitle,
  required void Function(String reason) onReject,
  bool reasonRequired = true,
}) {
  _openSheet(
    icon: Icons.hourglass_bottom_rounded,
    iconColor: (c) => const Color(0xFFF59E0B),
    title: title,
    task: task,
    body: (c) => [
      for (final (label, value) in info)
        if (value.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 110,
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 12.5, color: c.textMuted),
                  ),
                ),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.textStrong,
                    ),
                  ),
                ),
              ],
            ),
          ),
    ],
    buttons: (c) => [
      _sheetButton(
        label: 'تأیید',
        icon: Icons.check_circle_outline_rounded,
        background: c.success,
        foreground: Colors.white,
        onTap: () {
          AppNav.back();
          onApprove();
        },
      ),
      _sheetButton(
        label: 'رد',
        icon: Icons.cancel_outlined,
        background: c.danger,
        foreground: Colors.white,
        onTap: () {
          AppNav.back();
          showRejectSheet(
            task: task,
            title: rejectTitle,
            reasonRequired: reasonRequired,
            onReject: onReject,
          );
        },
      ),
    ],
  );
}
