import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

/// اعلان‌های استاندارد (موفقیت: سبز، خطا: قرمز، هشدار: نارنجی، اطلاع: سرمه‌ای؛ همه پررنگ)، کادرِ کوچک‌تر و
/// فاصله از لبه‌ی پایینِ گوشی. عبارتِ «(تأیید خودکار)» که سرور به بعضی
/// پیام‌ها اضافه می‌کند برداشته می‌شود.
class AppSnack {
  AppSnack._();

  static const _green = Color(0xFF15803D);
  static const _red = Color(0xFFDC2626);
  static const _orange = Color(0xFFD97706);
  static const _slate = Color(0xFF334155);

  static void success(
    String title,
    String message, {
    TextButton? mainButton,
    Duration? duration,
  }) => _show(
    title,
    message,
    _green,
    mainButton,
    // 🔧 پیام‌هایِ سبزِ موفقیت کوتاه‌تر: ۱ ثانیه + ۱ ثانیه‌ای که _show
    // اضافه می‌کند = ۲ ثانیه (بقیه ۳ ثانیه)
    duration ?? const Duration(seconds: 1),
  );

  static void error(
    String title,
    String message, {
    TextButton? mainButton,
    Duration? duration,
  }) => _show(title, message, _red, mainButton, duration);

  static void warning(
    String title,
    String message, {
    TextButton? mainButton,
    Duration? duration,
  }) => _show(title, message, _orange, mainButton, duration);

  static void info(
    String title,
    String message, {
    TextButton? mainButton,
    Duration? duration,
  }) => _show(title, message, _slate, mainButton, duration);

  static void _show(
    String title,
    String message,
    Color color,
    TextButton? mainButton,
    Duration? duration,
  ) {
    final cleaned = message.replaceAll('(تأیید خودکار)', '').trim();
    // 🔧 طبق درخواست: اگر پیام آدرسِ اینترنتی دارد (مثلِ لینکِ دانلودِ نسخهٔ
    // جدید)، آدرس زیرخط‌دار نشان داده می‌شود و با لمسِ اعلان باز می‌شود
    final link = _linkIn(cleaned);
    const msgStyle = TextStyle(fontSize: 11.5, color: Colors.white);
    Get.snackbar(
      '',
      '',
      titleText: Text(
        title,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
      messageText: cleaned.isEmpty
          ? const SizedBox.shrink()
          : link == null
          ? Text(cleaned, style: msgStyle)
          : Text.rich(
              TextSpan(
                style: msgStyle,
                children: [
                  TextSpan(text: cleaned.substring(0, link.start)),
                  TextSpan(
                    text: link.text,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.white,
                    ),
                  ),
                  TextSpan(text: cleaned.substring(link.end)),
                ],
              ),
            ),
      onTap: link == null
          ? null
          : (_) => launchUrl(
              Uri.parse(
                link.text.startsWith('http')
                    ? link.text
                    : 'https://${link.text}',
              ),
              mode: LaunchMode.externalApplication,
            ),
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: color,
      colorText: Colors.white,
      margin: const EdgeInsets.fromLTRB(48, 0, 48, 32),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      borderRadius: 12,
      mainButton: mainButton,
      // 🔧 طبق درخواست: یک ثانیه بیشتر از قبل نمایش داده می‌شود
      // (پیش‌فرض ۳ ثانیه؛ مدت‌های دلخواهِ صفحه‌ها هم ۱ ثانیه بیشتر)
      duration: duration == null
          ? const Duration(seconds: 3)
          : duration + const Duration(seconds: 1),
      // 🔧 طبق درخواست: آمدن و رفتن سریع (پیش‌فرضِ GetX یک ثانیه بود)
      animationDuration: const Duration(milliseconds: 250),
      forwardAnimationCurve: Curves.easeOutCubic,
      reverseAnimationCurve: Curves.easeInCubic,
    );
  }

  /// اولین آدرسِ اینترنتیِ داخلِ متن (با یا بدونِ http) — مثلِ bpm.itmalek.com/app
  static ({int start, int end, String text})? _linkIn(String text) {
    final m = RegExp(
      r'(https?://[^\s]+|\b[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)*\.(com|ir|net|org)(/[^\s]*)?)',
    ).firstMatch(text);
    if (m == null) return null;
    var t = m.group(0)!;
    // نقطه/ویرگولِ انتهای جمله جزوِ آدرس نیست
    while (t.isNotEmpty && '.,،؛)'.contains(t[t.length - 1])) {
      t = t.substring(0, t.length - 1);
    }
    return (start: m.start, end: m.start + t.length, text: t);
  }
}
