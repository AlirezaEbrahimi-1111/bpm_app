import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import 'my_tasks_page.dart';
import '../shell/widgets/app_bottom_nav.dart';
import '../../core/navigation/app_nav.dart';
import '../../core/widgets/glass.dart';

/// «مدیریت کارها» — همان صفحه‌ی «کارها» با همان امکانات، ولی روی
/// فهرستِ کاملِ کارهایی که کاربر اجازه‌ی دیدنشان را دارد (API نسخه‌ی وب:
/// /api/tasks/all-tasks.php). از منوی دراور باز می‌شود.
class ManageTasksPage extends StatelessWidget {
  final Map<String, dynamic> user;
  const ManageTasksPage({super.key, required this.user});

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
                'مدیریت کارها',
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
              child: MyTasksPage(user: user, manageMode: true),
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
}
