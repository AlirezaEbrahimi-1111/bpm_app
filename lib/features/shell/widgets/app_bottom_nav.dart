import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/utils/persian_number.dart';
import '../../../core/plan/plan_access.dart';
import '../../../core/network/api_client.dart';
import '../../subscription/plan_gate.dart';
import '../../tasks/create_task_page.dart';
import 'global_search_sheet.dart';
import '../main_shell.dart';
import '../../chat/chat_api.dart';

/// فاصله‌ی خالیِ بالایِ نوارِ پایین
const double navFadeAbove = 30;

/// ارتفاعِ کلِ ناحیه‌ی نوار از پایینِ صفحه — برایِ فاصله‌ی پایینِ صفحه‌هایی که
/// با extendBody زیرِ نوار ادامه دارند. از viewPadding است تا چه context بالایِ
/// Scaffold باشد چه داخلش، عدد یکسان باشد
double navBarFootprint(BuildContext context) =>
    70 + 4 + navFadeAbove + systemBottomInset(context);

/// ارتفاعِ واقعیِ نوارِ سیستم (دکمه‌ها/ژست‌های اندروید). 🔧 اصلاح: داخلِ
/// Scaffoldِ صفحه‌ها viewPadding صفر می‌شود (مصرف‌شده)، پس از خودِ View
/// خوانده می‌شود — وگرنه چیزهایِ شناور زیرِ نوارِ پایین می‌رفتند
double systemBottomInset(BuildContext context) {
  final view = View.of(context);
  final raw = view.viewPadding.bottom / view.devicePixelRatio;
  final mq = MediaQuery.viewPaddingOf(context).bottom;
  return raw > mq ? raw : mq;
}

/// نوارِ ناوبریِ پایین — همان طراحیِ پوسته‌ی اصلی (MainShell)، ولی
/// به‌صورتِ یک ویجتِ مستقل تا هر صفحه‌ی دیگری (که با Get.to باز می‌شود و
/// Scaffoldِ خودش را دارد، پس نوارِ پوسته را به‌طورِ خودکار نمی‌بیند) هم
/// بتواند همین نوار را نشان دهد.
///
/// 🔧 طبق درخواست: «نوار ناوبری باید در تمامِ صفحاتِ اپ نمایش داده شود».
/// چون این صفحات خودشان تبی از MainShell نیستند، [selectedIndex] را
/// null می‌گذارند (هیچ‌کدام از ۴ گزینه فعال/پررنگ نیست) و با ضربه روی
/// هرکدام، به همان تبِ MainShell برمی‌گردند (با [navigateToShellTab]).
/// 🔧 طبق درخواست: پشتِ نوار دیگر مات نیست (ماتی هزینه‌یِ نمایش داشت)؛ به‌جایش
/// یک لایه‌یِ رنگیِ شیشه‌ایِ ۴۰٪ — در لایت سفید، در دارک رنگِ تیره‌یِ صفحه —
/// از ۴ پیکسل بالایِ قرصِ نوار تا پایینِ صفحه، با لبه‌یِ بالایِ نرم
// 🔧 طبق درخواست: محوشدن از لبه‌یِ بالایِ خودِ نوار شروع می‌شود
const double _tintTop = navFadeAbove;
const double _edgeFade = 15;
const double _tintAlpha = 0.4;

class AppBottomNav extends StatelessWidget {
  /// ایندکسِ تبِ فعلی، اگر این صفحه خودش یکی از ۴ تبِ پوسته باشد؛ برای
  /// صفحاتِ دیگر، null بگذارید تا هیچ گزینه‌ای پررنگ نشود.
  final int? selectedIndex;

  // بجِ «چت» از ChatApi.unreadTotal می‌آید (در همه‌ی صفحات یکسان)؛
  // بجِ اعلان‌ها روی زنگوله‌ی نوار بالاست (AppTopBar)

  const AppBottomNav({super.key, this.selectedIndex});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    // 🔧 طبق درخواست: نوار در همه‌ی صفحه‌ها همان نوارِ شیشه‌ایِ داشبورد است
    // (قبلاً صفحه‌های منوی کناری نوارِ خاکستریِ مات داشتند)
    // 🔧 رفعِ باگ: بدونِ alignment، Stack فرزندش را به ابتدایِ سطر (در RTL
    // سمتِ راست) می‌چسباند و نوار از وسط جابه‌جا می‌شد
    return SizedBox(
      width: double.infinity,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          // 🔧 طبق درخواست (مثلِ تلگرام): از لبه‌یِ بالایِ نوار تا پایینِ
          // صفحه، در تمامِ عرض، محتوایی که زیرِ نوار می‌رود مات می‌شود (بی‌رنگ و
          // بی‌سایه) — قبلاً فقط زیرِ خودِ قرصِ نوار مات بود و متنِ کنار/زیرِ آن
          // خوانا می‌ماند
          Positioned(
            left: 0,
            right: 0,
            top: _tintTop,
            bottom: 0,
            child: IgnorePointer(
              child: Builder(
                builder: (context) {
                  final tint = glassIsDark(context)
                      ? glassPageColor(context)
                      : Colors.white;
                  return Column(
                    children: [
                      // لبه‌یِ نرم: در _edgeFade پیکسل از صفر به ۴۰٪
                      SizedBox(
                        height: _edgeFade,
                        width: double.infinity,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                tint.withValues(alpha: 0),
                                tint.withValues(alpha: _tintAlpha),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: ColoredBox(
                          color: tint.withValues(alpha: _tintAlpha),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: navFadeAbove, bottom: 4),
            child: SafeArea(
              top: false,
              child: FractionallySizedBox(
                widthFactor: 0.9,
                // 🔧 طبق درخواست: پسزمینه‌یِ نوار تو‌پُر (لایت سفید، دارک رنگِ
                // کارت‌ها)، نه شیشه‌ای
                child: Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: c.borderSoft),
                  ),
                  child: SizedBox(
                    height: 70,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _navItem(
                            c: c,
                            icon: Icons.grid_view_rounded,
                            label: 'داشبورد',
                            selected: selectedIndex == 0,
                            onTap: () => navigateToShellTab(0),
                          ),
                          _navItem(
                            c: c,
                            icon: Icons.settings_outlined,
                            label: 'تنظیمات',
                            selected: selectedIndex == 1,
                            onTap: () => navigateToShellTab(1),
                          ),
                          const SizedBox(width: 64),
                          // 🔧 «چت» جای «اعلان‌ها» (اعلان‌ها → زنگوله‌ی نوار بالا)
                          ValueListenableBuilder<int>(
                            valueListenable: ChatApi.unreadTotal,
                            builder: (_, chatUnread, _) => _navItem(
                              c: c,
                              icon: Icons.forum_rounded,
                              label: 'چت',
                              selected: selectedIndex == MainShell.chatTab,
                              locked: !PlanAccess.allows(PlanFeature.chat),
                              feature: PlanFeature.chat,
                              badgeCount: chatUnread,
                              onTap: () =>
                                  navigateToShellTab(MainShell.chatTab),
                            ),
                          ),
                          _navItem(
                            c: c,
                            icon: Icons.task_alt_rounded,
                            label: 'کارها',
                            selected: selectedIndex == 3,
                            onTap: () => navigateToShellTab(3),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navItem({
    required AppColors c,
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    int badgeCount = 0,
    bool locked = false,
    PlanFeature? feature,
  }) {
    return GestureDetector(
      onTap: locked
          ? () => showPlanUpgradeSheet(label: label, feature: feature)
          : onTap,
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: locked ? 0.5 : 1,
        child: SizedBox(
          width: 44,
          child: OverflowBox(
            maxHeight: 48,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      icon,
                      size: 26,
                      color: selected ? c.primary : c.textMuted,
                    ),
                    // 🔧 طبق درخواست: آیکونِ قفل برایِ گزینه‌هایِ قفل‌شده
                    // به‌خاطرِ پلن — روی بجِ تعدادِ نخوانده اولویت دارد
                    if (locked)
                      Positioned(
                        right: -4,
                        top: -2,
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: c.navBarBg,
                            shape: BoxShape.circle,
                            border: Border.all(color: c.navBarBg, width: 1.5),
                          ),
                          child: Icon(
                            Icons.lock_rounded,
                            size: 11,
                            color: c.textMuted,
                          ),
                        ),
                      )
                    else if (badgeCount > 0)
                      Positioned(
                        right: -6,
                        top: -4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 15,
                            minHeight: 15,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: c.navBarBg, width: 1.5),
                          ),
                          child: Text(
                            badgeCount > 99
                                ? '${toPersianDigits('99')}+'
                                : toPersianDigits(badgeCount.toString()),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: selected ? c.primary : c.textMuted,
                    fontFamily: 'Vazir',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// از هر صفحه‌ای (حتی صفحاتی که با Get.to بازشده‌اند) به تبِ شماره‌یِ
/// [index] از پوسته‌ی اصلی برمی‌گردد — بدونِ از نو ساختنِ MainShell
/// (همان نمونه‌یِ زنده‌اش که پایینِ پشته‌ی ناوبری مانده، فقط popهای رویِ
/// آن برداشته می‌شوند تا دوباره دیده شود).
void navigateToShellTab(int index) {
  MainShell.requestedTab.value = index;
  Get.until((route) => route.isFirst);
}

/// همان مکانِ استانداردِ centerDocked، فقط کمی پایین‌تر — نسخه‌ی عمومیِ
/// همان کلاسِ خصوصیِ MainShell، تا صفحاتِ دیگر هم بتوانند دقیقاً همین
/// چیدمان را برایِ دکمه‌ی شناورشان استفاده کنند.
class LoweredDockedFabLocation extends FloatingActionButtonLocation {
  const LoweredDockedFabLocation();

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final standard = FloatingActionButtonLocation.centerDocked.getOffset(
      scaffoldGeometry,
    );
    // navFadeAbove: جبرانِ ناحیه‌ی محوشدنِ بالایِ نوار، تا دکمه سرِ جایش بماند
    return Offset(standard.dx, standard.dy + 12 + navFadeAbove);
  }
}

/// دکمه‌ی شناورِ «+» (افزودنِ کار) — نسخه‌ی عمومی برایِ صفحاتی که خودشان
/// مستقیماً اطلاعاتِ کاربر را ندارند؛ از ApiClient.currentUser (که همیشه
/// بعد از لاگین پر است) می‌خواند.
class AppCreateTaskFab extends StatelessWidget {
  const AppCreateTaskFab({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      width: 64,
      height: 64,
      child: FittedBox(
        child: FloatingActionButton(
          onPressed: () {
            final user = ApiClient.currentUser;
            Get.to(
              () => CreateTaskPage(
                userRole: user?['role'] ?? '',
                currentUserId: user?['id'],
              ),
            );
          },
          backgroundColor: c.primary,
          elevation: 4,
          shape: const CircleBorder(),
          child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
        ),
      ),
    );
  }
}

/// 🔧 طبق درخواست: تا وقتی یک پنجره‌ی شناور (مثلِ «درباره ما») باز است،
/// دکمه‌ی جستجوی سراسری مخفی بماند — شمارنده، تا پنجره‌هایِ تودرتو هم درست کار کنند
final ValueNotifier<int> globalSearchSuppressed = ValueNotifier<int>(0);

/// دکمه‌ی شناورِ «فلش رو به بالا»یِ جستجویِ سراسری — همان طراحیِ پوسته‌ی
/// اصلی (با انیمیشنِ bob)، به‌صورتِ ویجتِ مستقل.
class AppGlobalSearchButton extends StatefulWidget {
  const AppGlobalSearchButton({super.key});

  @override
  State<AppGlobalSearchButton> createState() => _AppGlobalSearchButtonState();
}

class _AppGlobalSearchButtonState extends State<AppGlobalSearchButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);
  late final Animation<double> _bob = Tween<double>(
    begin: 0,
    end: -6,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: globalSearchSuppressed,
      builder: (context, hidden, child) => IgnorePointer(
        ignoring: hidden > 0,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: hidden > 0 ? 0 : 1,
          child: child,
        ),
      ),
      child: _button(c),
    );
  }

  Widget _button(AppColors c) {
    return GestureDetector(
      onTap: () => showGlobalSearchSheet(context),
      child: AnimatedBuilder(
        animation: _bob,
        builder: (context, child) =>
            Transform.translate(offset: Offset(0, _bob.value), child: child),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: c.surface,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: c.primary.withValues(alpha: 0.15),
                blurRadius: 16,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Icon(
            Icons.keyboard_arrow_up_rounded,
            color: c.primary,
            size: 26,
          ),
        ),
      ),
    );
  }
}

/// پوششِ یک صفحه با دکمه‌ی شناورِ جستجویِ سراسری — چون این دکمه باید
/// روی همه‌چیز (حتی نوارِ ناوبری/دکمه‌ی +) شناور بماند، دورِ کلِ
/// Scaffoldِ صفحه یک Stack می‌کشد، دقیقاً مثلِ خودِ MainShell.
///
/// 🔧 طبق درخواست: «دکمه‌ی افزودنِ تسک و سرچِ سراسری... باید در تمامیِ
/// صفحاتِ دارایِ navigationbar نمایش داده بشه» — هر صفحه‌ای که
/// AppBottomNav دارد، با همین ویجت هم پوشانده می‌شود.
class AppShellOverlays extends StatelessWidget {
  final Widget child;

  /// 🔧 طبق درخواست: بعضی صفحات (مثلِ «خرید اشتراک») دکمه‌ی جستجوی سراسری نمی‌خواهند
  final bool showGlobalSearch;

  const AppShellOverlays({
    super.key,
    required this.child,
    this.showGlobalSearch = true,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        child,
        if (showGlobalSearch)
          Positioned(
            bottom: 62 + MediaQuery.of(context).padding.bottom + 36,
            child: const AppGlobalSearchButton(),
          ),
      ],
    );
  }
}
