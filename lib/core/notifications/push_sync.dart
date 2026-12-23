import '../../features/chat/chat_api.dart';
import '../../features/shell/main_shell.dart';
import '../../features/shell/widgets/app_bottom_nav.dart';
import '../network/api_client.dart';
import 'notification_tray.dart';

/// 🔧 طبق درخواست (۱۴۰۵/۱۰/۰۲): پوشی که در جای دیگری (نسخه‌ی وب، صفحه‌ی
/// اعلان‌ها، …) خوانده شده، از نوارِ گوشی هم برداشته شود.
///
/// متریکس راهی برای «پس‌گرفتنِ» پوش از سرور ندارد؛ پس هر بار اپ باز می‌شود، از
/// پس‌زمینه برمی‌گردد یا (وقتی باز است) هر ۳۰ ثانیه، اعلان‌هایِ نوار با سرور
/// مقایسه می‌شوند:
///  - پوشِ چت (شناسه‌ی گفتگو در extras، ChatMerge.kt): گفتگویی که دیگر
///    پیامِ نخوانده ندارد → همه‌ی اعلان‌هایش برداشته می‌شود
///  - بقیه (کار، مرخصی، مأموریت، …): با شناسه‌ی اعلانِ سرور (NotifTag.kt)، یا
///    برای پوش‌هایِ قدیمی‌تر با عنوان و متن؛ اگر در سرور خوانده شده → برداشته
///
/// لمسِ پوش هم (BpmApplication.onNotificationClick) همان اعلان را در سرور
/// «خوانده» می‌کند؛ اگر به کار یا گفتگو وصل نبود (مرخصی، مأموریت و …)، تبِ
/// اعلان‌ها باز می‌شود.
class PushSync {
  PushSync._();

  static bool _running = false;

  static Future<void> run() async {
    if (_running) return;
    _running = true;
    try {
      final clicked = await NotificationTray.takeClicks();
      final tray = await NotificationTray.snapshot();
      if (clicked.isEmpty && tray.isEmpty) return;

      // ── چت ──
      final convIds = {
        for (final n in tray)
          if (int.tryParse(n['conv']?.toString() ?? '') != null)
            int.parse(n['conv'].toString()),
      };
      if (convIds.isNotEmpty && ChatApi.enabled) {
        try {
          final convs = await ChatApi.conversations();
          await NotificationTray.cancelChats([
            for (final c in convs)
              if (convIds.contains((c['conversation_id'] as num?)?.toInt()) &&
                  ((c['unread_count'] as num?) ?? 0) == 0)
                (c['conversation_id'] as num).toInt(),
          ]);
        } catch (_) {}
      }

      // ── بقیه‌ی اعلان‌ها ──
      final others = [for (final n in tray) if (n['conv'] == null) n];
      if (others.isEmpty && clicked.isEmpty) return;

      for (final id in clicked) {
        try {
          await ApiClient.dio.post(
            '/api/notifications/mark-read.php',
            data: {'id': id},
          );
        } catch (_) {}
      }

      final res = await ApiClient.dio.get(
        '/api/notifications/list.php',
        queryParameters: {'limit': 50},
      );
      final data = ApiClient.parseResponse(res.data);
      final server = [
        for (final n in (data['notifications'] as List? ?? []))
          if (n is Map) Map<String, dynamic>.from(n),
      ];
      bool isRead(Map n) =>
          n['is_read'] == 1 ||
          n['is_read'] == true ||
          n['is_read']?.toString() == '1' ||
          clicked.contains(int.tryParse(n['id']?.toString() ?? ''));
      String norm(Object? s) =>
          (s ?? '').toString().trim().replaceAll(RegExp(r'\s+'), ' ');
      final byId = {for (final n in server) n['id'].toString(): n};
      final readPairs = <String>{};
      final unreadPairs = <String>{};
      for (final n in server) {
        final key = '${norm(n['title'])}\u0000${norm(n['message'])}';
        (isRead(n) ? readPairs : unreadPairs).add(key);
      }

      final toCancel = <Map<String, dynamic>>[];
      for (final n in others) {
        final nid = n['nid']?.toString();
        if (nid != null && nid.isNotEmpty) {
          final s = byId[nid];
          if (s != null && isRead(s)) toCancel.add(n);
        } else {
          final key = '${norm(n['title'])}\u0000${norm(n['text'])}';
          if (readPairs.contains(key) && !unreadPairs.contains(key)) {
            toCancel.add(n);
          }
        }
      }
      await NotificationTray.cancelKeys(toCancel);

      // لمسِ پوشی که صفحه‌ی خودش را در اپ ندارد → فهرستِ اعلان‌ها
      final openList = clicked.any((id) {
        final s = byId[id.toString()];
        return s != null &&
            taskIdOfNotification(s) == null &&
            s['related_type']?.toString() != 'attendance_device';
      });
      if (openList) navigateToShellTab(MainShell.notificationsTab);
    } catch (_) {
    } finally {
      _running = false;
    }
  }
}
