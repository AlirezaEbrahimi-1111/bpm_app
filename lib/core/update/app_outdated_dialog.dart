import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_colors.dart';
import '../theme/app_radius.dart';
import '../widgets/glass.dart';

/// 🔧 وقتی سرور نسخه‌ی اپ را قدیمی اعلام کند (کدِ APP_OUTDATED — سرور:
/// api/app-outdated.php)، به‌جای اعلانِ کوتاه این پنجره باز می‌شود: بسته
/// نمی‌شود (نه با بیرون، نه با دکمه‌ی برگشت) و دکمه‌ی «دانلود نسخهٔ جدید»
/// صفحه‌ی دانلود را در مرورگر باز می‌کند.
class AppOutdatedDialog {
  AppOutdatedDialog._();

  static const defaultUrl = 'https://bpm.itmalek.com/app';
  static bool _open = false;

  static void show({String? message, String? url}) {
    if (_open) return;
    _open = true;
    final link = (url == null || url.isEmpty) ? defaultUrl : url;
    final text = (message == null || message.isEmpty)
        ? 'نسخهٔ اپ شما قدیمی است و دیگر پشتیبانی نمی‌شود. '
              'لطفاً نسخهٔ جدید را دانلود و نصب کنید.'
        : message;

    Get.dialog(
      PopScope(
        canPop: false,
        child: Builder(
          builder: (ctx) {
            final c = AppColors.of(ctx);
            return GlassDialog(
              child: Dialog(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: c.primary.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.system_update_rounded,
                          color: c.primary,
                          size: 30,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'نسخهٔ جدید را نصب کنید',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: c.textStrong,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.7,
                          color: c.textMuted,
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: ElevatedButton.icon(
                          onPressed: () => launchUrl(
                            Uri.parse(link),
                            mode: LaunchMode.externalApplication,
                          ),
                          icon: const Icon(Icons.download_rounded, size: 20),
                          label: const Text(
                            'دانلود نسخهٔ جدید',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppRadius.button,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
      barrierDismissible: false,
    ).whenComplete(() => _open = false);
  }
}
