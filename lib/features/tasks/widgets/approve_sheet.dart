import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/navigation/app_nav.dart';
import '../../../core/plan/plan_access.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/widgets/app_snack.dart';
import '../../subscription/plan_gate.dart';

/// 🔧 طبق درخواست: ظاهرِ «تأیید کار» عیناً مثلِ مودالِ مشترکِ داشبوردِ وب
/// (assets/js/approve-dialog.js): سربرگ با آیکنِ سبز و بستن، عنوانِ کار،
/// «توضیحات تأیید (اختیاری)» و ردیفِ دکمه‌ها: انصراف، تأیید و ارجاع، تأیید و
/// نگهداری کار، تأیید. شیت قبل از اجرای عملیات بسته می‌شود.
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

  Get.bottomSheet(
    Builder(
      builder: (ctx) {
        final c = AppColors.of(ctx);
        void run(void Function(String) action) {
          final notes = controller.text.trim();
          AppNav.back();
          action(notes);
        }

        Widget button({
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
              icon: icon == null
                  ? const SizedBox.shrink()
                  : Icon(icon, size: 16, color: foreground),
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
                padding: EdgeInsets.symmetric(
                  horizontal: icon == null ? 14 : 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.button + 3),
                  side: border == null
                      ? BorderSide.none
                      : BorderSide(color: border),
                ),
              ),
            ),
          );
        }

        return GlassSheet(
          child: Container(
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.sheet),
              ),
            ),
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
                        Icon(
                          Icons.check_circle_outline_rounded,
                          color: c.success,
                          size: 20,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'تأیید کار',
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
                        if ((task['title'] ?? '').toString().isNotEmpty) ...[
                          Text(
                            task['title'].toString(),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: c.textMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        Text(
                          'توضیحات تأیید (اختیاری)',
                          style: TextStyle(fontSize: 13, color: c.textStrong),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          cursorWidth: 3,
                          controller: controller,
                          minLines: 3,
                          maxLines: 5,
                          keyboardType: TextInputType.multiline,
                          style: TextStyle(color: c.textStrong, fontSize: 15),
                          decoration: InputDecoration(
                            hintText: 'توضیحات خود را وارد کنید...',
                            hintStyle: TextStyle(
                              color: c.textMuted,
                              fontSize: 13,
                            ),
                            contentPadding: const EdgeInsets.all(12),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: c.borderSoft),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: c.primary),
                            ),
                          ),
                        ),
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
                      children: [
                        button(
                          label: 'انصراف',
                          background: const Color(0xFF6C757D),
                          foreground: Colors.white,
                          onTap: () => AppNav.back(),
                        ),
                        if (canDelegate)
                          button(
                            label: 'تأیید و ارجاع',
                            icon: Icons.arrow_circle_right_outlined,
                            background: const Color(0xFFFFC107),
                            foreground: const Color(0xFF212529),
                            onTap: () {
                              if (!checkPlanAccess(
                                PlanFeature.delegate,
                                label: 'ارجاع کار',
                              )) {
                                return;
                              }
                              run(onDelegate);
                            },
                          ),
                        if (canKeep)
                          button(
                            label: 'تأیید و نگهداری کار',
                            icon: Icons.bookmark_added_outlined,
                            background: Colors.transparent,
                            foreground: c.primary,
                            border: c.primary,
                            onTap: () => run(onKeep),
                          ),
                        button(
                          label: 'تأیید',
                          icon: Icons.check_circle_outline_rounded,
                          background: c.success,
                          foreground: Colors.white,
                          onTap: () => run(onApprove),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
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

  Get.bottomSheet(
    Builder(
      builder: (ctx) {
        final c = AppColors.of(ctx);

        void submit() {
          final notes = controller.text.trim();
          if (reasonRequired && notes.isEmpty) {
            AppSnack.error('خطا', 'دلیل رد الزامی است');
            return;
          }
          AppNav.back();
          onReject(notes);
        }

        Widget button({
          required String label,
          IconData? icon,
          required Color background,
          required Color foreground,
          required VoidCallback onTap,
        }) {
          return SizedBox(
            height: 38,
            child: TextButton.icon(
              onPressed: onTap,
              icon: icon == null
                  ? const SizedBox.shrink()
                  : Icon(icon, size: 16, color: foreground),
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
                padding: EdgeInsets.symmetric(
                  horizontal: icon == null ? 14 : 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.button + 3),
                ),
              ),
            ),
          );
        }

        final taskTitle = (task == null ? '' : (task['title'] ?? ''))
            .toString();

        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: GlassSheet(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppRadius.sheet),
                ),
              ),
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
                          Icon(
                            Icons.cancel_outlined,
                            color: c.danger,
                            size: 20,
                          ),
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
                              style: TextStyle(
                                fontSize: 12.5,
                                color: c.textMuted,
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          Text(
                            reasonRequired
                                ? 'دلیل رد (الزامی)'
                                : 'دلیل رد (اختیاری)',
                            style: TextStyle(fontSize: 13, color: c.textStrong),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            cursorWidth: 3,
                            controller: controller,
                            minLines: 3,
                            maxLines: 5,
                            keyboardType: TextInputType.multiline,
                            style: TextStyle(color: c.textStrong, fontSize: 15),
                            decoration: InputDecoration(
                              hintText: 'دلیل رد کار را بنویسید...',
                              hintStyle: TextStyle(
                                color: c.textMuted,
                                fontSize: 13,
                              ),
                              contentPadding: const EdgeInsets.all(12),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: c.borderSoft),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: BorderSide(color: c.danger),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: c.borderSoft),
                    // دکمه‌ها — مثلِ شیتِ تأیید، چسبیده به سمتِ چپ
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          button(
                            label: 'انصراف',
                            background: const Color(0xFF6C757D),
                            foreground: Colors.white,
                            onTap: () => AppNav.back(),
                          ),
                          button(
                            label: 'رد کردن',
                            icon: Icons.cancel_outlined,
                            background: c.danger,
                            foreground: Colors.white,
                            onTap: submit,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
  );
}
