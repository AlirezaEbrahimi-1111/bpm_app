import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart' as dio;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/chat/chat_api.dart';
import '../../features/chat/chat_conversation_page.dart';
import '../../features/chat/forward_picker_page.dart';
import '../utils/persian_number.dart';
import '../widgets/app_snack.dart';

/// اشتراک‌گذاری با گوشی (کانالِ `malekbpm/share` در MainActivity.kt)
///  - بیرون: عکسِ بازشده در چت → منویِ اشتراک‌گذاریِ گوشی
///  - درون: اپ در فهرستِ اشتراک‌گذاریِ برنامه‌هایِ دیگر؛ متن/فایلِ دریافتی
///    به گفتگوهایی که کاربر انتخاب می‌کند فرستاده می‌شود
class ShareService {
  ShareService._();

  static const _share = MethodChannel('malekbpm/share');
  static const _links = MethodChannel('malekbpm/deeplink');

  /// دکمه‌ی اشتراک فقط رویِ اندروید (وب/بقیه کانال ندارند)
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// عکسِ چت را دانلود و در cache/share_out می‌گذارد
  /// (مسیرِ مجازِ res/xml/bpm_share_paths.xml) → {path, mime}
  static Future<Map<String, String>> _download(
    String url,
    Map<String, String> headers,
  ) async {
    final res = await dio.Dio().get<List<int>>(
      url,
      options: dio.Options(
        headers: headers,
        responseType: dio.ResponseType.bytes,
      ),
    );
    final bytes = Uint8List.fromList(res.data ?? const []);
    if (bytes.isEmpty) throw Exception('empty');
    final type = (res.headers.value('content-type') ?? '')
        .toLowerCase()
        .split(';')
        .first
        .trim();
    final ext = type.contains('png')
        ? 'png'
        : type.contains('webp')
        ? 'webp'
        : type.contains('gif')
        ? 'gif'
        : 'jpg';
    final dir = Directory('${(await getTemporaryDirectory()).path}/share_out');
    await dir.create(recursive: true);
    final file = File(
      '${dir.path}/bpm_${DateTime.now().millisecondsSinceEpoch}.$ext',
    );
    await file.writeAsBytes(bytes);
    return {
      'path': file.path,
      'mime': type.startsWith('image/')
          ? type
          : 'image/${ext == 'jpg' ? 'jpeg' : ext}',
    };
  }

  /// عکسِ چت را دانلود می‌کند و منویِ اشتراک‌گذاریِ گوشی را باز می‌کند
  static Future<void> shareNetworkImage(
    String url,
    Map<String, String> headers,
  ) async {
    try {
      await _share.invokeMethod('shareFile', await _download(url, headers));
    } catch (_) {
      AppSnack.error('اشتراک‌گذاری', 'اشتراک‌گذاریِ عکس ممکن نشد');
    }
  }

  /// 🔧 طبق درخواست: عکسِ چت در گالریِ گوشی، آلبومِ «BPM»
  static Future<void> saveNetworkImage(
    String url,
    Map<String, String> headers,
  ) async {
    try {
      final file = await _download(url, headers);
      await _share.invokeMethod('saveToGallery', file);
      File(file['path']!).delete().ignore();
      AppSnack.success(
        'عکس در گالری ذخیره شد',
        '',
        duration: const Duration(seconds: 2),
      );
    } on PlatformException catch (e) {
      AppSnack.error(
        'ذخیره در گالری',
        e.code == 'permission'
            ? 'برای ذخیره‌ی عکس، اجازه‌ی دسترسی به حافظه لازم است'
            : 'ذخیره‌ی عکس ممکن نشد',
      );
    } catch (_) {
      AppSnack.error('ذخیره در گالری', 'ذخیره‌ی عکس ممکن نشد');
    }
  }

  // ───────────── اشتراکِ ورودی ─────────────

  static bool _started = false;

  /// بعد از ورود (از MainShell، کنارِ DeepLinkService.start) صدا زده می‌شود
  static Future<void> startIncoming() async {
    if (!supported || _started) return;
    _started = true;
    try {
      final initial = await _links.invokeMethod<Map>('getInitialShare');
      if (initial != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _handle(initial));
      }
    } catch (_) {}
  }

  /// از DeepLinkService (همان کانال) وقتی اپ از قبل باز بوده
  static void onShare(Object? args) {
    if (args is Map) _handle(args);
  }

  static Future<void> _handle(Map data) async {
    final text = (data['text'] ?? '').toString().trim();
    final all = ((data['files'] as List?) ?? [])
        .whereType<Map>()
        .map((f) => (path: f['path'].toString(), name: f['name'].toString()))
        .toList();

    // فقط نوع‌هایی که چت می‌پذیرد (ChatUpload.mime ← api/chat/send.php)
    final files = <ChatUpload>[];
    var skipped = 0;
    for (final f in all) {
      try {
        final up = ChatUpload(f.name, await File(f.path).readAsBytes());
        if (up.mime == 'application/octet-stream') {
          skipped++;
        } else {
          files.add(up);
        }
      } catch (_) {
        skipped++;
      }
    }
    if (text.isEmpty && files.isEmpty) {
      AppSnack.error('اشتراک‌گذاری', 'این نوع فایل در گفتگو قابل ارسال نیست');
      return;
    }

    final result = await Get.to<ForwardResult>(
      () => ForwardPickerPage(
        title: 'ارسال به…',
        preview: _previewLabel(text, files.length),
      ),
      preventDuplicates: false,
    );
    if (result == null || result.targets.isEmpty) return;
    final targets = result.targets;

    var ok = 0;
    for (final t in targets) {
      final cid = (t['conversation_id'] as num).toInt();
      try {
        await ChatApi.send(cid, text, files: files);
        ok++;
        if (result.text.isNotEmpty) await ChatApi.send(cid, result.text);
      } catch (_) {}
    }
    if (ok == 0) {
      AppSnack.error('اشتراک‌گذاری', 'ارسال ممکن نشد');
      return;
    }
    AppSnack.success(
      'ارسال شد',
      toPersianDigits(
            ok == targets.length
                ? 'به $ok گفتگو فرستاده شد'
                : '$ok از ${targets.length} گفتگو موفق بود',
          ) +
          (skipped > 0
              ? toPersianDigits(' — $skipped فایل پشتیبانی نمی‌شد')
              : ''),
    );
    // فقط یک گفتگو → همان گفتگو باز شود
    if (targets.length == 1) {
      final id = (targets.first['conversation_id'] as num).toInt();
      if (ChatConversationPage.openConversationId != id) {
        Get.to(
          () => ChatConversationPage(conversationId: id),
          preventDuplicates: false,
        );
      }
    }
  }

  static String _previewLabel(String text, int files) {
    final parts = <String>[
      if (files > 0) toPersianDigits('$files فایل'),
      if (text.isNotEmpty)
        text.length > 40 ? '«${text.substring(0, 40)}…»' : '«$text»',
    ];
    return parts.join(' + ');
  }
}
