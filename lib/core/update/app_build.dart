import 'package:package_info_plus/package_info_plus.dart';

/// شماره‌ی ساختِ واقعیِ اپ (همان build در latest.json).
///
/// 🔧 رفعِ باگ: با `--split-per-abi`، فلاتر به versionCodeِ اندروید عددِ ABI را
/// اضافه می‌کند (arm64: +۲۰۰۰، armv7: +۱۰۰۰)، پس PackageInfo.buildNumber مثلاً
/// ۲۱۳۴ می‌داد و اپ همیشه خودش را از نسخه‌ی سرور (۱۳۵) جدیدتر می‌دانست و
/// «آخرین نسخه را دارید» می‌گفت. حالا build-apk.yml شماره را جدا هم به کد می‌دهد
/// (--dart-define=APP_BUILD) و همین ملاک است؛ ساختِ محلی (بدونِ آن) همان
/// buildNumber را برمی‌گرداند.
class AppBuild {
  AppBuild._();

  static const int _defined = int.fromEnvironment('APP_BUILD');

  static Future<int> current() async {
    if (_defined > 0) return _defined;
    final i = await PackageInfo.fromPlatform();
    return int.tryParse(i.buildNumber) ?? 0;
  }
}
