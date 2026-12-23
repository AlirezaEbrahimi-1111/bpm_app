import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 🔧 طبق درخواست: پوش‌های یک کار با بازشدنِ آن کار از نوارِ اعلانِ گوشی پاک
/// شوند. پوش را SDKِ متریکس نشان می‌دهد و شناسه‌ی کار در آن قابل‌خواندن نیست،
/// پس با همان عنوان و متنی که سرور در اعلانِ داخلِ اپ هم ذخیره کرده پیدا می‌شود.
class NotificationTray {
  NotificationTray._();

  static const _channel = MethodChannel('malekbpm/notifications');

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> hasActive() async {
    if (!_supported) return false;
    try {
      return await _channel.invokeMethod<bool>('hasActive') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> cancelMatching(List<Map<String, String>> items) async {
    if (!_supported || items.isEmpty) return;
    try {
      await _channel.invokeMethod('cancelMatching', items);
    } catch (_) {}
  }

  /// همه‌ی اعلان‌هایِ این گفتگوها — با شناسه‌ی گفتگو، نه متن؛ چون اعلانِ
  /// چند پیامِ جمع‌شده (ChatMerge.kt) متنش «N پیام جدید» است و با متن پیدا نمی‌شد
  static Future<void> cancelChats(Iterable<int> conversationIds) async {
    final ids = conversationIds.map((e) => e.toString()).toList();
    if (!_supported || ids.isEmpty) return;
    try {
      await _channel.invokeMethod('cancelChats', ids);
    } catch (_) {}
  }

  /// اعلان‌هایِ فعلیِ نوار: {tag, id, conv?, nid?, title, text}
  static Future<List<Map<String, dynamic>>> snapshot() async {
    if (!_supported) return const [];
    try {
      final list = await _channel.invokeMethod<List>('snapshot') ?? const [];
      return [
        for (final e in list)
          if (e is Map) Map<String, dynamic>.from(e),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> cancelKeys(List<Map<String, dynamic>> items) async {
    if (!_supported || items.isEmpty) return;
    try {
      await _channel.invokeMethod('cancelKeys', [
        for (final n in items) {'tag': n['tag'], 'id': n['id']},
      ]);
    } catch (_) {}
  }

  /// توکنِ ورود برایِ همگام‌سازیِ پس‌زمینه‌ی نوار (TraySync.kt)؛ null = خروج
  static Future<void> setSyncAuth(String? token, String base) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod('setSyncAuth', {'token': token, 'base': base});
    } catch (_) {}
  }

  /// شناسه‌ی اعلان‌هایِ سرور که کاربر رویِ پوششان زده (از آخرین بار)
  static Future<List<int>> takeClicks() async {
    if (!_supported) return const [];
    try {
      final list = await _channel.invokeMethod<List>('takeClicks') ?? const [];
      return [
        for (final e in list)
          if (int.tryParse(e.toString()) != null) int.parse(e.toString()),
      ];
    } catch (_) {
      return const [];
    }
  }
}

/// شماره‌ی کارِ یک اعلان. لینک مقدم است چون در اعلانِ روتین related_id
/// شماره‌ی روتین است، نه کار.
int? taskIdOfNotification(Map notif) {
  final link = notif['link']?.toString() ?? '';
  final match = RegExp(r'task-detail\.php\?id=(\d+)').firstMatch(link);
  if (match != null) return int.tryParse(match.group(1)!);
  final type = notif['related_type']?.toString();
  final relatedId = int.tryParse(notif['related_id']?.toString() ?? '') ?? 0;
  if ((type == 'task' || type == 'checklist') && relatedId > 0) {
    return relatedId;
  }
  return null;
}
