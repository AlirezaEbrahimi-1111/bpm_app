import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import '../../features/tasks/task_detail_page.dart';
import '../../features/chat/chat_conversation_page.dart';
import '../network/api_client.dart';
import '../../features/dashboard/dashboard_page.dart';
import '../../features/shell/widgets/app_bottom_nav.dart';
import '../../features/admin/attendance_devices_page.dart';
import '../plan/org_permissions.dart';
import '../share/share_service.dart';

/// 🔧 طبق درخواست: لمسِ نوتیفیکیشنِ یک کار، مستقیم همان کار را باز کند.
///
/// سرور پوشِ متریکس را با `url = malekbpm://task/<id>` می‌فرستد؛ اندروید
/// اپ را با همین لینک باز می‌کند و MainActivity.kt آن را از کانالِ
/// `malekbpm/deeplink` به این‌جا می‌دهد. فقط بعد از ورود (از MainShell)
/// فعال می‌شود — اگر اپ با لینک ولی بدونِ ورود باز شده باشد، لینک تا بعد
/// از ورود سمتِ اندروید نگه داشته می‌شود.
class DeepLinkService {
  DeepLinkService._();

  static const _channel = MethodChannel('malekbpm/deeplink');
  static bool _started = false;

  static Future<void> start() async {
    if (kIsWeb || _started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink' && call.arguments is String) {
        _open(call.arguments as String);
      }
      // اشتراک از برنامه‌ی دیگر وقتی اپ باز بوده (MainActivity.onNewIntent)
      if (call.method == 'onShare') ShareService.onShare(call.arguments);
    });
    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      if (initial != null) {
        // صبر تا اولین فریمِ پوسته ساخته شود، بعد صفحه‌ی کار
        WidgetsBinding.instance.addPostFrameCallback((_) => _open(initial));
      }
    } catch (_) {
      // روی پلتفرم‌هایی که کانال ندارند (مثلاً iOS فعلاً) بی‌اثر
    }
  }

  static void _open(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null) return;
    // پوشِ صبحگاهی: malekbpm://today → داشبورد، فیلترِ «امروز» (includes/MorningBrief.php)
    if (uri.host == 'today') {
      navigateToShellTab(0);
      DashboardPage.showTodayRequest.value++;
      return;
    }
    // اعلان دستگاه / «ثبت از بیرون شبکه»: malekbpm://attendance-devices (includes/Notification.php)
    // → صفحهٔ «دستگاه‌های حضور و غیاب» برای سرپرست‌ها؛ بقیه (تأیید/رد دستگاه خودشان) فقط اپ باز می‌شود
    if (uri.host == 'attendance-devices') {
      final role = (ApiClient.currentUser?['role'] ?? '').toString();
      if (hasOrgPermission(role, OrgPermission.viewOrgSettings)) {
        Get.to(() => const AttendanceDevicesPage(), preventDuplicates: false);
      }
      return;
    }
    final id = int.tryParse(
      uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '',
    );
    if (id == null) return;
    // پیامِ چت: malekbpm://chat/<conversation_id> (api/chat/send.php)
    if (uri.host == 'chat') {
      if (ChatConversationPage.openConversationId == id)
        return; // همین الان باز است
      Get.to(
        () => ChatConversationPage(conversationId: id),
        preventDuplicates: false,
      );
      return;
    }
    if (uri.host != 'task') return;
    // اعلانِ همین کار دیگر «خوانده‌نشده» نماند
    ApiClient.markTaskNotificationsRead(id);
    // 🔧 رفعِ باگ (گزارشِ کاربر): GetX به‌طورِ پیش‌فرض صفحه‌ای از همان نوع را
    // دوباره باز نمی‌کند؛ پس وقتی کارِ اول باز بود، لمسِ اعلانِ کارِ دوم بی‌اثر می‌ماند
    Get.to(() => TaskDetailPage(taskId: id), preventDuplicates: false);
  }
}
