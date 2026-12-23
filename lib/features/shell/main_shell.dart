import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'dart:async';
import '../../core/network/api_client.dart';
import '../../core/notifications/deep_link_service.dart';
import '../../core/notifications/push_sync.dart';
import '../../core/notifications/notification_tray.dart';
import '../../core/share/share_service.dart';
import '../dashboard/dashboard_page.dart';
import '../../core/widgets/glass.dart';
import '../tasks/my_tasks_page.dart';
import '../notifications/notifications_page.dart';
import '../tasks/create_task_page.dart';
import '../settings/settings_page.dart';
import 'app_drawer.dart';
import 'widgets/app_top_bar.dart';
import 'widgets/offline_banner.dart';
import 'widgets/global_search_sheet.dart';
import '../../core/network/connectivity_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/notification_bar_preference.dart';
import '../../core/plan/plan_access.dart';
import '../subscription/plan_gate.dart';
import '../subscription/plan_expiry_notice.dart';
import '../chat/chat_api.dart';
import '../chat/chat_list_page.dart';
import 'widgets/app_bottom_nav.dart';
import '../../core/update/app_updater.dart';
import '../../core/refresh/app_refresh.dart';

/// پوسته اصلی اپ: نوار پایین ثابت + جابجایی بین تب‌ها + Drawer
class MainShell extends StatefulWidget {
  final Map<String, dynamic> user;
  const MainShell({super.key, required this.user});

  // 🔧 طبق درخواست: صفحاتی که با Get.to باز می‌شوند (Scaffoldِ خودشان
  // را دارند، پس نوارِ پایینِ پوسته را نمی‌بینند) از همین یک راه مشترک
  // (AppBottomNav + navigateToShellTab در widgets/app_bottom_nav.dart)
  // به تبِ موردنظر از همین نمونه‌ی زنده‌ی MainShell برمی‌گردند — بدونِ
  // از نو ساختنِ کل پوسته.
  static final ValueNotifier<int?> requestedTab = ValueNotifier<int?>(null);

  /// تبِ فعلیِ نمایش‌داده‌شده — تبِ چت فقط وقتی دیده می‌شود به‌روز می‌شود
  static final ValueNotifier<int> currentTab = ValueNotifier<int>(0);

  /// شماره‌ی تب‌ها در PageView: ۰ داشبورد، ۱ تنظیمات، ۲ چت، ۳ کارها، ۴ اعلان‌ها
  /// (فقط از زنگوله‌ی بالا). 🔧 طبق درخواست: ترتیبِ کشیدنِ انگشت همان ترتیبِ
  /// نوارِ پایین است (داشبورد ← تنظیمات ← چت ← کارها)؛ قبلاً بعد از تنظیمات
  /// اعلان‌ها می‌آمد. اعلان‌ها آخر است و با کشیدن به آن نمی‌رسیم
  static const int chatTab = 2;

  /// 🔧 طبق درخواست: تب‌هایی که سبکِ گلس‌مورفیسم (پس‌زمینه‌ی ثابت + کارت‌هایِ
  /// شیشه‌ای) دارند — صفحه‌به‌صفحه اضافه می‌شوند
  static const Set<int> glassTabs = {0, 1, chatTab, 3, notificationsTab};
  static const int notificationsTab = 4;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell>
    with SingleTickerProviderStateMixin, AutoRefresh<MainShell> {
  // 🔧 عددِ زنگوله هم با برگشتنِ اپ، برگشتن از صفحه‌ی دیگر یا هر عملیات تازه شود
  // (مثلاً اعلانی که در وب خوانده شده)
  @override
  void onAutoRefresh() {
    _loadUnreadCount();
    // پوش‌هایی که جای دیگر (مثلاً وب) خوانده شده‌اند از نوارِ گوشی بروند
    PushSync.run();
  }

  int _selectedIndex = 0;

  // کلید Scaffold برای باز کردن Drawer از داخل صفحات
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  // کلید برای دسترسی به state هر تب (برای refresh بعد از ساخت کار)
  final _myTasksKey = GlobalKey<MyTasksPageState>();
  final _dashboardKey = GlobalKey<DashboardPageState>();

  // 🔧 کنترلر PageView — برای این‌که با کشیدن (swipe) هم بشود بین تب‌ها
  // جابه‌جا شد، نه فقط با ضربه روی نوار پایین یا Drawer
  final _pageController = PageController();

  late final List<Widget> _pages;

  // 🔧 اصلاح: تعداد اعلان‌های نخوانده — برای نشان دادن روی آیکون زنگوله
  int _unreadCount = 0;
  Timer? _unreadPollTimer;

  // 🔧 اصلاح: دکمه‌ی فلشِ شناور نباید روی دراورِ بازشده بیفتد — چون در
  // یک Stack بیرون از کل Scaffold (و دراورش) رندر می‌شود، وقتی دراور
  // باز است این را مخفی/غیرقابل‌لمس می‌کنیم.
  bool _isDrawerOpen = false;

  // 🔧 طبق درخواست: دکمه‌ی فلشِ جستجوی سراسری کم‌رنگ/ناشناخته بود —
  // یک انیمیشنِ ملایمِ بالا-پایین (bob) پیوسته اضافه شد تا توجه را جلب کند
  late final AnimationController _searchBtnController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);
  late final Animation<double> _searchBtnBob = Tween<double>(begin: 0, end: -6)
      .animate(
        CurvedAnimation(parent: _searchBtnController, curve: Curves.easeInOut),
      );

  // باز کردن Drawer — به صفحات پاس داده می‌شود
  void _openDrawer() => _scaffoldKey.currentState?.openDrawer();

  @override
  void initState() {
    super.initState();
    // 🔧 اصلاح: «واگذارشده» از نوارِ پایین/PageView حذف شد (فقط از
    // دراور در دسترس است) و «تنظیمات» به‌جایش اضافه شد — طبقِ درخواست،
    // تنظیمات هم باید هدر/نوارِ پایینِ مشترک را داشته باشد، پس حالا
    // خودش یک تبِ واقعیِ این PageView است (index=1)، نه یک صفحه‌ی
    // جداگانه‌ی push‌شده
    PlanAccess.setFromUser(widget.user);
    ApiClient.onPlanRestricted = (message) =>
        showPlanUpgradeSheet(message: message);
    // پایانِ پلن/دورهٔ رایگان: قفل → دیالوگ خرید؛ ۷ روز مانده → یادآوری روزانه (سرپرست)
    ApiClient.onPlanExpired = PlanExpiryNotice.showExpired;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(
        const Duration(seconds: 2),
        PlanExpiryNotice.remindIfNeeded,
      );
    });
    // 🔧 نقش/پلنِ فعلی از سرور (مثلِ وب) — منوها و میانبرها با نقشِ تازه
    ApiClient.refreshCurrentUser().then((ok) {
      if (ok && mounted) setState(() {});
    });
    // 🔧 لمسِ نوتیفیکیشنِ یک کار → باز شدنِ همان کار
    DeepLinkService.start();
    PushSync.run();
    // توکن برایِ همگام‌سازیِ نوار در پس‌زمینه (کاربرانی که از قبل وارد شده‌اند)
    ApiClient.getToken().then(
      (t) => NotificationTray.setSyncAuth(t, ApiClient.baseUrl),
    );
    // متن/فایلی که با «اشتراک‌گذاری» از برنامه‌ی دیگری به اپ داده شده
    ShareService.startIncoming();
    // 🔧 به‌روزرسانیِ درون‌برنامه: نسخهٔ جدید — همیشه اختیاری، «بعداً» تا فردا نمی‌پرسد
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppUpdater.check(context);
    });
    // آمارِ نسخه‌ها (صفحهٔ app-releases برای مدیر کل)
    AppUpdater.reportInstalled();
    _pages = [
      DashboardPage(
        key: _dashboardKey,
        user: widget.user,
        onSeeAllTasks: () => _onTabTapped(3),
      ),
      const SettingsPage(),
      ChatListPage(
        currentTab: MainShell.currentTab,
        tabIndex: MainShell.chatTab,
      ),
      MyTasksPage(key: _myTasksKey, user: widget.user),
      NotificationsPage(
        onUnreadCountChanged: (count) {
          if (mounted) setState(() => _unreadCount = count);
        },
      ),
    ];
    MainShell.currentTab.value = 0;
    // بجِ چت در نوار پایین (هر ۳۰ ثانیه همراهِ شمارشِ اعلان‌ها)
    ChatApi.refreshUnread();

    // 🔧 همان لحظه‌ی باز شدن اپ، یک‌بار تعداد نخوانده‌ها را می‌گیریم...
    _loadUnreadCount();
    // ...و بعد هر ۳۰ ثانیه دوباره چک می‌کنیم، تا حتی وقتی کاربر توی
    // تبِ اعلان‌ها نیست هم، عدد روی زنگوله به‌روز بماند.
    _unreadPollTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _loadUnreadCount();
      ChatApi.refreshUnread();
      PushSync.run();
    });
    MainShell.requestedTab.addListener(_onTabRequestedFromElsewhere);
  }

  // 🔧 وقتی یک صفحه‌ی دیگر (با navigateToShellTab) درخواستِ تغییرِ تب
  // می‌کند، همین‌جا اعمال می‌شود — بعد از پاپ‌شدنِ همه‌ی صفحاتِ بالاتر
  void _onTabRequestedFromElsewhere() {
    final idx = MainShell.requestedTab.value;
    if (idx != null) {
      _onTabTapped(idx);
      MainShell.requestedTab.value = null;
    }
  }

  @override
  void dispose() {
    _unreadPollTimer?.cancel();
    _pageController.dispose();
    _searchBtnController.dispose();
    MainShell.requestedTab.removeListener(_onTabRequestedFromElsewhere);
    super.dispose();
  }

  Future<void> _loadUnreadCount() async {
    try {
      final res = await ApiClient.dio.get('/api/notifications/list.php');
      final data = ApiClient.parseResponse(res.data);
      if (data['success'] == true && mounted) {
        setState(() => _unreadCount = data['unread_count'] ?? 0);
      }
    } catch (_) {
      // خطای شمارش اعلان نباید کل اپ را مختل کند
    }
  }

  void _onTabTapped(int index) {
    setState(() => _selectedIndex = index);
    MainShell.currentTab.value = index;
    // 🔧 اصلاح باگِ کندی/ناپایداریِ لودِ تب‌ها: animateToPage بین دو تبِ
    // غیرمجاور (مثلاً داشبورد → اعلان‌ها)، از وسطِ تب‌های «کارها» و
    // «واگذارشده» هم رد می‌شود و باعث می‌شود آن‌ها هم بدونِ نیاز ساخته و
    // بارگذاری شوند — یعنی با یک ضربه روی نوار پایین، هر ۴ تب هم‌زمان
    // به سرور درخواست می‌فرستند (و صفحاتِ «کارها»/«واگذارشده» هم به‌دنبالش
    // برای هر آیتمِ لیست یک درخواستِ جداگانه‌ی پیش‌بارگیری). jumpToPage
    // مستقیم به تبِ مقصد می‌رود، بدون رد شدن از وسط.
    _pageController.jumpToPage(index);
    AppRefresh.request(RefreshReason.tab);
  }

  Future<void> _openCreateTask() async {
    // 🔧 (۱۴۰۵/۰۹/۲۱) پس از ساختِ کار، AutoRefresh تبِ دیده‌شده را تازه می‌کند
    // (و تبِ دیگر را وقتی دیده شد) — دیگر هر دو با هم بارگذاری نمی‌شوند
    await Get.to(
      () => CreateTaskPage(
        userRole: widget.user['role'] ?? '',
        currentUserId: widget.user['id'],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        // 🔧 طبق درخواست: رویِ داشبورد پس‌زمینه‌ی گلس‌مورفیسم پشتِ کلِ صفحه
        // (نوارِ بالا + داشبورد + نوارِ پایین) تا یک‌دست باشد
        if (MainShell.glassTabs.contains(_selectedIndex))
          const Positioned.fill(child: DashGlassBackground()),
        _buildScaffold(c),
        // 🔧 دکمه‌ی «فلش رو به بالا» — شناور و جدا از نوار پایین/دکمه‌ی
        // «+»، در همه‌ی صفحات (چون این‌جا در پوسته‌ی اصلی است، نه داخل
        // یک تب خاص) — با ضربه، کادر جستجوی سراسری باز می‌شود.
        // فاصله‌ی این عدد از پایین به‌گونه‌ای انتخاب شده که کاملاً بالاتر
        // از نوکِ دکمه‌ی «+» (که کمی پایین‌تر آورده شده) بماند و رویش
        // نیفتد.
        Positioned(
          // 🔧 نوارِ پایین به لبه‌ی صفحه چسبیده — فوتپرینتِ کلِ آن از
          // پایینِ صفحه برابرِ «ارتفاعِ خودِ کارت (۶۲) + inset سیستم» است
          bottom: 62 + MediaQuery.of(context).padding.bottom + 36,
          // 🔧 اصلاح: در تبِ «کارها» (index=3 در PageView جدید) خودِ
          // صفحه یک جستجوی اختصاصی در بالا دارد — دکمه‌ی فلشِ جستجوی
          // سراسری همان‌جا اضافه و گمراه‌کننده است، پس فقط در این تب
          // مخفی می‌شود
          child: ValueListenableBuilder<int>(
            valueListenable: globalSearchSuppressed,
            builder: (context, suppressed, child) => IgnorePointer(
              // در تبِ «چت» هم جستجوی اختصاصیِ خودش را دارد
              ignoring:
                  suppressed > 0 ||
                  _isDrawerOpen ||
                  _selectedIndex == 3 ||
                  _selectedIndex == MainShell.chatTab,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 150),
                opacity:
                    (suppressed > 0 ||
                        _isDrawerOpen ||
                        _selectedIndex == 3 ||
                        _selectedIndex == MainShell.chatTab)
                    ? 0
                    : 1,
                child: child,
              ),
            ),
            child: GestureDetector(
              onTap: () => showGlobalSearchSheet(context),
              // 🔧 طبق درخواست: انیمیشنِ بالا-پایینِ پیوسته تا این دکمه
              // (که قبلاً کم‌رنگ و گمنام بود) واضح و قابلِ‌توجه باشد
              child: AnimatedBuilder(
                animation: _searchBtnBob,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, _searchBtnBob.value),
                  child: child,
                ),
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
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildScaffold(AppColors c) {
    return Scaffold(
      key: _scaffoldKey,
      // 🔧 طبق درخواست: رویِ داشبورد، نوارِ بالا هم هم‌رنگِ پس‌زمینه‌ی بنفشِ کم‌رنگ
      backgroundColor: MainShell.glassTabs.contains(_selectedIndex)
          ? Colors.transparent
          : c.bgPage,
      // 🔧 اصلاح: بدونِ این، محتوای صفحه زیرِ نوارِ پایین امتداد پیدا
      // نمی‌کرد — پشتِ BackdropFilterِ نوار همیشه فقط رنگِ صافِ
      // bgPage (نزدیک به سفید) بود، نه محتوایِ واقعیِ صفحه؛ یعنی
      // «شیشه‌ای» بودنِ نوار عملاً هیچ اثری نداشت
      extendBody: true,
      drawer: AppDrawer(
        user: widget.user,
        currentIndex: _selectedIndex,
        onTabSelected: _onTabTapped,
      ),
      onDrawerChanged: (isOpen) => setState(() => _isDrawerOpen = isOpen),
      // 🔧 اصلاح: دکمه‌ی همبرگری و آیکون پروفایل حالا بیرون از PageView
      // و فقط یک‌بار رندر می‌شوند — مثل هدر یک سایت، ثابت می‌مانند و با
      // جابه‌جایی/کشیدن بین تب‌ها تکان نمی‌خورند؛ فقط محتوای زیرشان عوض
      // می‌شود.
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            AppTopBar(
              user: widget.user,
              // 🔧 طبق درخواست: رویِ داشبورد دکمه‌هایِ نوارِ بالا شیشه‌ای
              glass: MainShell.glassTabs.contains(_selectedIndex),
              onMenuTap: _openDrawer,
              notificationsUnread: _unreadCount,
              onNotificationsTap: () =>
                  _onTabTapped(MainShell.notificationsTab),
              notificationsSelected:
                  _selectedIndex == MainShell.notificationsTab,
            ),
            // 🔧 اصلاح: نوار «بدون اینترنت» هم مثل نوار بالا، فقط یک‌بار
            // و همیشه دقیقاً همین‌جا رندر می‌شود — نه داخل هر صفحه با
            // جای متفاوت. این‌طور در همه‌ی تب‌ها دقیقاً یک‌شکل است.
            // 🔧 نمایشِ این نوار حالا به سوییچِ «نمایش نوار اعلان» در
            // صفحه‌ی تنظیمات هم بستگی دارد
            ValueListenableBuilder<bool>(
              valueListenable: NotificationBarPreference.isEnabledNotifier,
              builder: (context, barEnabled, _) {
                if (!barEnabled) return const SizedBox.shrink();
                return ValueListenableBuilder<bool>(
                  valueListenable: ConnectivityService.instance.isOnline,
                  builder: (context, online, _) {
                    if (online) return const SizedBox.shrink();
                    return const Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: OfflineBanner(),
                    );
                  },
                );
              },
            ),
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: (index) {
                  // اگر با سوایپ به تبِ قفل‌شده رسیدیم، برگردیم و شیتِ ارتقا
                  // اعلان‌ها فقط با زنگوله باز می‌شود؛ کشیدن از «کارها» به آن
                  // نمی‌رسد
                  if (index == MainShell.notificationsTab &&
                      _selectedIndex != MainShell.notificationsTab) {
                    _pageController.jumpToPage(_selectedIndex);
                    return;
                  }
                  if (index == MainShell.notificationsTab &&
                      !PlanAccess.allows(PlanFeature.notifications)) {
                    _pageController.jumpToPage(_selectedIndex);
                    showPlanUpgradeSheet(label: 'اعلان‌ها');
                    return;
                  }
                  if (index == MainShell.chatTab &&
                      !PlanAccess.allows(PlanFeature.chat)) {
                    _pageController.jumpToPage(_selectedIndex);
                    showPlanUpgradeSheet(
                      label: 'چت',
                      feature: PlanFeature.chat,
                    );
                    return;
                  }
                  setState(() => _selectedIndex = index);
                  MainShell.currentTab.value = index;
                },
                children: _pages,
              ),
            ),
          ],
        ),
      ),
      // 🔧 طبق درخواست: کمی بزرگ‌تر از حالت استاندارد (۵۶ → ۶۴)
      floatingActionButton: SizedBox(
        width: 64,
        height: 64,
        child: FittedBox(
          child: FloatingActionButton(
            onPressed: _openCreateTask,
            backgroundColor: c.primary,
            elevation: 4,
            shape: const CircleBorder(),
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
          ),
        ),
      ),
      // 🔧 اصلاح: کمی پایین‌تر از حالت استاندارد centerDocked — تا با
      // دکمه‌ی فلشِ بالای نوار برخورد نکند
      floatingActionButtonLocation: // همان محاسبه‌ی مشترکِ app_bottom_nav (شاملِ جبرانِ لبه‌ی نرمِ لایه‌ی تار)
          const LoweredDockedFabLocation(),
      // 🔧 طبق درخواست: ساختِ خودِ نوار به ویجتِ مشترکِ AppBottomNav
      // منتقل شد (widgets/app_bottom_nav.dart) تا صفحاتِ دیگری که
      // Scaffoldِ خودشان را دارند (پس نوارِ این پوسته را نمی‌بینند) هم
      // بتوانند همان نوار را نشان دهند، نه یک نسخه‌ی کپی‌شده‌ی جدا
      bottomNavigationBar: AppBottomNav(selectedIndex: _selectedIndex),
    );
  }
}

/// همان مکان استانداردِ centerDocked، فقط کمی پایین‌تر — تا دکمه‌ی «+»
/// کمتر از لبه‌ی بالای نوار پایین بیرون بزند و با دکمه‌ی فلشِ بالای
/// نوار تداخل نداشته باشد.
