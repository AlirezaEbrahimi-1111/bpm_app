import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../network/api_client.dart';
import '../utils/persian_number.dart';
import '../widgets/app_snack.dart';
import 'app_build.dart';
import '../widgets/glass.dart';

/// به‌روزرسانیِ درون‌برنامه، بدونِ فروشگاه (۱۴۰۵/۰۸/۱۹).
///
/// GitHub Actions (build-apk.yml) هر نسخه را می‌سازد و APKها + latest.json را در
/// https://bpm.itmalek.com/app-releases/ می‌گذارد:
///   { version, build, min_build, notes, released_at,
///     files: { "arm64-v8a": {url, size}, "armeabi-v7a": {url, size} } }
/// اپ هنگام باز شدن (و دکمهٔ «بررسی به‌روزرسانی» در پروفایل) build خودش را با
/// build سرور مقایسه می‌کند. 🔧 طبق درخواست: به‌روزرسانی همیشه اختیاری است —
/// min_build نادیده گرفته می‌شود و «بعداً» و «انصراف» همیشه هست.
/// اختیاری: «بعداً» تا فردا دوباره پرسیده نمی‌شود. فقط اندروید (iOS نصبِ بیرونی ندارد).
/// نصب: دانلود در پوشهٔ موقت → صفحهٔ نصبِ اندروید (کاربر «نصب» را می‌زند؛ بار اول
/// اجازهٔ «نصب از این برنامه» را هم می‌دهد).
class AppUpdater {
  static const _latestUrl = 'https://bpm.itmalek.com/app-releases/latest.json';
  static const _snoozeKey = 'app_update_snooze';
  static const _storage = FlutterSecureStorage();
  static const _purple = Color(0xFF8E57FE);

  static bool _busy = false;

  /// برچسبِ نسخهٔ نصب‌شده برای پروفایل (مثل «۱.۰.۳ (۱۰۵)»)
  static Future<String> installedLabel() async {
    final i = await PackageInfo.fromPlatform();
    return '${i.version} (${await AppBuild.current()})';
  }

  /// نسخهٔ نصب‌شده را به سرور می‌گوید (یک بار در هر باز شدنِ برنامه، بعد از ورود) — برای آمارِ
  /// «چند نفر کدام نسخه را دارند» در صفحهٔ bpm.itmalek.com/app-releases (فقط مدیر کل).
  /// سرور: go-api/internal/appinfo → جدولِ app_installs. خطا بی‌صدا نادیده گرفته می‌شود.
  static bool _reported = false;
  static Future<void> reportInstalled() async {
    if (_reported) return;
    _reported = true;
    try {
      final i = await PackageInfo.fromPlatform();
      String abi = '';
      if (Platform.isAndroid) {
        final abis = (await DeviceInfoPlugin().androidInfo).supportedAbis;
        abi = abis.isNotEmpty ? abis.first : '';
      }
      await ApiClient.dio.post(
        '/go/api/app/report-version',
        data: {
          'platform': Platform.isIOS ? 'ios' : 'android',
          'version': i.version,
          'build': await AppBuild.current(),
          'abi': abi,
        },
      );
    } catch (_) {
      _reported = false; // دفعهٔ بعد دوباره
    }
  }

  /// [manual] = از دکمهٔ پروفایل: «بعداً» نادیده گرفته می‌شود و نتیجه (حتی «آخرین نسخه را دارید») اعلام می‌شود.
  static Future<void> check(BuildContext context, {bool manual = false}) async {
    if (_busy) return;
    if (kIsWeb || !Platform.isAndroid) {
      if (manual)
        _toast(context, 'به‌روزرسانی درون‌برنامه فقط برای اندروید است.');
      return;
    }
    _busy = true;
    try {
      final info = await PackageInfo.fromPlatform();
      final current = await AppBuild.current();

      final res =
          await Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
              responseType: ResponseType.plain,
            ),
          ).get(
            _latestUrl,
            queryParameters: {'t': DateTime.now().millisecondsSinceEpoch},
          );
      final j = jsonDecode(res.data.toString()) as Map<String, dynamic>;
      final latest = (j['build'] as num?)?.toInt() ?? 0;

      if (latest <= current) {
        if (manual && context.mounted)
          _toast(context, 'آخرین نسخه را دارید (${info.version}).');
        return;
      }
      const forced = false; // هیچ‌وقت اجباری نیست
      final today = DateTime.now().toIso8601String().substring(0, 10);
      if (!forced && !manual) {
        final snooze = await _storage.read(key: _snoozeKey);
        if (snooze == '$today:$latest') return; // امروز «بعداً» زده
      }

      final file = await _pickFile(j['files']);
      if (file == null) {
        if (manual && context.mounted)
          _toast(context, 'فایلِ مناسبِ این گوشی پیدا نشد.');
        return;
      }
      if (!context.mounted) return;
      final ok = await _askUser(
        context,
        j['version']?.toString() ?? '',
        j['notes']?.toString() ?? '',
        forced,
      );
      if (!ok) {
        await _storage.write(key: _snoozeKey, value: '$today:$latest');
        return;
      }
      if (!context.mounted) return;
      await _downloadAndInstall(context, file, latest, forced);
    } catch (e) {
      if (manual && context.mounted)
        _toast(context, 'بررسی به‌روزرسانی ممکن نشد؛ اینترنت را بررسی کنید.');
    } finally {
      _busy = false;
    }
  }

  /// فایلِ مناسبِ پردازندهٔ گوشی (۶۴ بیتی اول)
  static Future<Map<String, dynamic>?> _pickFile(dynamic files) async {
    if (files is! Map) return null;
    final abis = (await DeviceInfoPlugin().androidInfo).supportedAbis;
    for (final abi in ['arm64-v8a', 'armeabi-v7a']) {
      if (abis.contains(abi) && files[abi] is Map) {
        return Map<String, dynamic>.from(files[abi] as Map);
      }
    }
    return null;
  }

  static Future<bool> _askUser(
    BuildContext context,
    String version,
    String notes,
    bool forced,
  ) async {
    final r = await showDialog<bool>(
      context: context,
      barrierDismissible: !forced,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (ctx) => PopScope(
        canPop: !forced,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: UpdateDialog(notes: notes.trim(), forced: forced),
        ),
      ),
    );
    return r == true;
  }

  static Future<void> _downloadAndInstall(
    BuildContext context,
    Map<String, dynamic> file,
    int build,
    bool forced,
  ) async {
    final progress = ValueNotifier<double>(0);
    final cancel = CancelToken();
    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: GlassDialog(
            child: AlertDialog(
              // اندازهٔ عنوان طبق بقیهٔ دیالوگ‌های اپ (۱۶)، نه پیش‌فرض بزرگ AlertDialog
              title: const Text('در حال دانلود نسخهٔ جدید', style: TextStyle(fontSize: 16)),
              content: ValueListenableBuilder<double>(
                valueListenable: progress,
                builder: (_, v, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LinearProgressIndicator(
                      value: v > 0 ? v : null,
                      color: _purple,
                    ),
                    const SizedBox(height: 10),
                    Text(toPersianDigits('${(v * 100).round()}٪'), style: const TextStyle(fontSize: 13)),
                  ],
                ),
              ),
              actions: [
                if (!forced)
                  TextButton(
                    onPressed: () {
                      cancel.cancel();
                      dialogOpen = false;
                      Navigator.pop(ctx);
                    },
                    child: const Text('انصراف'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    void closeDialog() {
      if (dialogOpen && context.mounted) {
        dialogOpen = false;
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    try {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/bpm-update-$build.apk';
      await Dio().download(
        file['url'].toString(),
        path,
        cancelToken: cancel,
        onReceiveProgress: (got, total) {
          if (total > 0) progress.value = got / total;
        },
      );
      final expected = (file['size'] as num?)?.toInt() ?? 0;
      if (expected > 0 && await File(path).length() != expected) {
        throw Exception('size');
      }
      closeDialog();
      final r = await OpenFilex.open(
        path,
        type: 'application/vnd.android.package-archive',
      );
      if (r.type != ResultType.done && context.mounted) {
        _toast(
          context,
          'برای نصب، اجازهٔ «نصب از این برنامه» را در تنظیمات گوشی بدهید و دوباره امتحان کنید.',
        );
      }
    } catch (e) {
      closeDialog();
      if (!cancel.isCancelled && context.mounted) {
        _toast(context, 'دانلود نسخهٔ جدید ناموفق بود؛ دوباره امتحان کنید.');
      }
    }
  }

  // 🔧 طبق درخواست: به‌جای SnackBarِ Scaffold (که دکمه‌ی شناورِ «افزودن کار»
  // را بالا می‌برد) همان اعلانِ استانداردِ اپ نشان داده می‌شود؛ روی صفحه
  // شناور است و چیزی را جابه‌جا نمی‌کند
  static void _toast(BuildContext context, String msg) {
    AppSnack.info('به‌روزرسانی', msg);
  }
}

/// مودالِ «نسخهٔ جدید» — کارتِ تیره‌ی بنفش با موشکی که کمی از لبه‌ی بالا بیرون زده.
/// در حالتِ روشن، کارت روشن است (حالتِ تیره/روشن اجباری).
class UpdateDialog extends StatelessWidget {
  final String notes;
  final bool forced;
  const UpdateDialog({required this.notes, required this.forced});

  static const _purple = Color(0xFF8E57FE);
  static const _purpleDeep = Color(0xFF6D3BF0);
  // ارتفاعِ تصویرِ موشک و مقداری که از بالای کارت بیرون می‌زند
  // 🔧 طبق درخواست: عکسِ موشک (با هاله) نصفِ ۱۸۰ و بعد ۱۵٪ بزرگ‌تر
  static const _imgH = 103.5;
  static const _overflow = 47.0;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final text = dark ? Colors.white : const Color(0xFF1E1633);
    final muted = dark ? const Color(0xFFCFC6E6) : const Color(0xFF5B5370);

    final card = Container(
      margin: const EdgeInsets.only(top: _overflow),
      padding: const EdgeInsets.fromLTRB(20, _imgH - _overflow + 6, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // 🔧 طبق درخواست: کارتِ شیشه‌ای (نیمه‌شفاف؛ پشتش را GlassDialog تار می‌کند)
          colors: dark
              ? const [Color(0xD92A1F4A), Color(0xCC17122A)]
              : const [Color(0xF5F3EDFF), Color(0xF2FFFFFF)],
        ),
        border: Border.all(
          color: _purple.withValues(alpha: dark ? 0.35 : 0.25),
        ),
        boxShadow: [
          BoxShadow(
            color: _purple.withValues(alpha: dark ? 0.25 : 0.18),
            blurRadius: 30,
            spreadRadius: -4,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'نسخه '),
                const TextSpan(
                  text: 'جدید',
                  style: TextStyle(color: Color(0xFFA57BFF)),
                ),
                const TextSpan(text: ' آماده است!'),
              ],
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: text,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'برای استفاده از امکانات تازه و بهبودهای برنامه، همین حالا اپلیکیشن را به‌روزرسانی کنید.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, height: 1.8, color: muted),
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: const [
                Icon(Icons.auto_awesome, size: 15, color: Color(0xFFA57BFF)),
                SizedBox(width: 5),
                Text(
                  'تغییرات:',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFA57BFF),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SingleChildScrollView(
                child: Text(
                  notes,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, height: 1.7, color: text),
                ),
              ),
            ),
          ],
          const SizedBox(height: 22),
          Row(
            children: [
              // در RTL اولین فرزند سمتِ راست است: «بعداً» راست، «به‌روزرسانی» چپ
              if (!forced) ...[
                Expanded(child: _laterButton(context, dark, text)),
                const SizedBox(width: 12),
              ],
              Expanded(child: _updateButton(context)),
            ],
          ),
        ],
      ),
    );

    return GlassDialog(
      child: Dialog(
        // راکت بالای کارت بیرون می‌زند — خودِ Dialog شفاف، کارت شیشه‌ای است
        backgroundColor: Colors.transparent,
        // بدونِ لبه — وگرنه لبه‌ی GlassDialog قابِ خالی دورِ موشک می‌کشد
        shape: const RoundedRectangleBorder(),
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              card,
              Positioned(
                top: 0,
                child: IgnorePointer(
                  // هاله‌ی کم‌رنگ از خودِ عکس (نسخه‌ی تار و بزرگ‌ترِ همان موشک)
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Transform.scale(
                        scale: 1.25,
                        child: Opacity(
                          opacity: dark ? 0.55 : 0.4,
                          child: ImageFiltered(
                            imageFilter: ImageFilter.blur(
                              sigmaX: 16,
                              sigmaY: 16,
                              tileMode: TileMode.decal,
                            ),
                            child: Image.asset(
                              'assets/images/update_rocket.png',
                              height: _imgH,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                      Image.asset(
                        'assets/images/update_rocket.png',
                        height: _imgH,
                        fit: BoxFit.contain,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _updateButton(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(colors: [_purple, _purpleDeep]),
        boxShadow: [
          BoxShadow(
            color: _purple.withValues(alpha: 0.45),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.pop(context, true),
          child: const SizedBox(
            height: 50,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.download_rounded, color: Colors.white, size: 20),
                SizedBox(width: 6),
                Text(
                  'به‌روزرسانی',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _laterButton(BuildContext context, bool dark, Color text) {
    return Material(
      color: dark
          ? Colors.white.withValues(alpha: 0.05)
          : _purple.withValues(alpha: 0.06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: dark
              ? Colors.white.withValues(alpha: 0.12)
              : _purple.withValues(alpha: 0.2),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.pop(context, false),
        child: SizedBox(
          height: 50,
          child: Center(
            child: Text(
              'بعداً',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14.5,
                color: text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
