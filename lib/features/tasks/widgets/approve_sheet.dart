import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/navigation/app_nav.dart';
import '../../../core/plan/plan_access.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/theme/app_radius.dart';
import '../../subscription/plan_gate.dart';

// 🔧 طبق درخواست: تأیید و رد در تمامِ صفحه‌ها باتم‌شیت و یک‌شکل است. هر سه شیتِ
// این فایل (تأیید کار، رد، بررسی درخواست) از همین بدنه و دکمه‌ها ساخته می‌شوند؛
// برای تأیید/ردِ تازه هم همین‌ها را صدا بزنید، نه یک پنجره‌ی جدا.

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
    height: 42,
    child: TextButton.icon(
      onPressed: onTap,
      icon: icon == null ? null : Icon(icon, size: 16, color: foreground),
      label: Text(
        label,
        maxLines: 1,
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

/// یک ردیف دکمه با عرضِ برابر
Widget _buttonRow(List<Widget> buttons) =>
    Row(spacing: 8, children: [for (final b in buttons) Expanded(child: b)]);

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
  List<Widget> Function(AppColors c)? extraButtons,
}) {
  final taskTitle = (task == null ? '' : (task['title'] ?? '')).toString();

  Get.bottomSheet(
    Builder(
      builder: (ctx) {
        final c = AppColors.of(ctx);
        final extra = extraButtons?.call(c) ?? const <Widget>[];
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
                // 🔧 طبق درخواست: ردیفِ اول کارِ اصلی و «انصراف»، ردیفِ دوم گزینه‌هایِ فرعی
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                  child: Column(
                    spacing: 8,
                    children: [
                      // 🔧 طبق درخواست: کارِ اصلی راست و «انصراف» چپِ ردیفِ اول؛
                      // گزینه‌هایِ فرعی (نگه‌داری راست، ارجاع چپ) در ردیفِ دوم
                      _buttonRow([...buttons(c), _cancelButton()]),
                      if (extra.isNotEmpty) _buttonRow(extra),
                    ],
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

/// 🔧 طبق درخواست: «تأیید کار»: عنوانِ کار، کادرِ توضیحِ اختیاری و زیرش همه‌ی
/// گزینه‌ها به‌صورتِ دکمه. شیت قبل از اجرای عملیات بسته می‌شود.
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
  final canDelegate = !isWorkflow;
  final controller = TextEditingController();
  final error = ValueNotifier<String?>(null);

  void run(void Function(String) action) {
    final notes = controller.text.trim();
    AppNav.back();
    action(notes);
  }

  _openSheet(
    icon: Icons.check_circle_outline_rounded,
    iconColor: (c) => c.success,
    title: 'تأیید کار',
    task: task,
    body: (c) => [
      _notesField(
        c,
        hint: 'توضیحات (اختیاری)...',
        controller: controller,
        focusColor: c.primary,
        error: error,
      ),
    ],
    extraButtons: (c) => [
      if (canKeep)
        _sheetButton(
          label: 'تأیید و نگهداری کار',
          icon: Icons.bookmark_added_outlined,
          background: Colors.transparent,
          foreground: c.primary,
          border: c.primary,
          onTap: () => run(onKeep),
        ),
      if (canDelegate)
        _sheetButton(
          label: 'تأیید و ارجاع',
          icon: Icons.arrow_circle_right_outlined,
          background: const Color(0xFFFFC107),
          foreground: const Color(0xFF212529),
          onTap: () {
            if (!checkPlanAccess(PlanFeature.delegate, label: 'ارجاع کار')) {
              return;
            }
            run(onDelegate);
          },
        ),
    ],
    buttons: (c) => [
      _sheetButton(
        label: 'تأیید',
        icon: Icons.check_circle_outline_rounded,
        background: c.success,
        foreground: Colors.white,
        onTap: () => run(onApprove),
      ),
    ],
  );
}

/// 🔧 طبق درخواست: «رد کار» هم مثلِ «تأیید کار» به‌صورتِ باتم‌شیت با همان ظاهر:
/// سربرگ با آیکنِ قرمز و بستن، عنوانِ کار، «دلیل رد (الزامی)» و دکمه‌های
/// انصراف / رد کردن. دلیل الزامی است؛ شیت قبل از اجرای [onReject] بسته می‌شود.
///
/// همین شیت برای ردِ درخواست‌ها هم استفاده می‌شود (اتمام کار، تمدید موعد،
/// رفع تأخیر، تمدید دوره) — با [title] و [reasonRequired] خودشان.
void showRejectSheet({
  required dynamic task,
  required void Function(String notes) onReject,
  String title = 'رد کار',
  bool reasonRequired = true,
}) {
  final controller = TextEditingController();
  final error = ValueNotifier<String?>(null);

  _openSheet(
    icon: Icons.cancel_outlined,
    iconColor: (c) => c.danger,
    title: title,
    task: task,
    body: (c) => [
      _notesField(
        c,
        hint: reasonRequired ? 'دلیل رد (الزامی)...' : 'دلیل رد (اختیاری)...',
        controller: controller,
        focusColor: c.danger,
        error: error,
      ),
    ],
    buttons: (c) => [
      _sheetButton(
        label: 'رد کردن',
        icon: Icons.cancel_outlined,
        background: c.danger,
        foreground: Colors.white,
        onTap: () {
          final notes = controller.text.trim();
          if (reasonRequired && notes.isEmpty) {
            // زیرِ خودِ کادر؛ اسنک‌بار رویِ دکمه‌ها می‌افتاد
            error.value = 'دلیل رد الزامی است';
            return;
          }
          AppNav.back();
          onReject(notes);
        },
      ),
    ],
  );
}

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
