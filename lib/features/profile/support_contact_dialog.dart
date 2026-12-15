import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/navigation/app_nav.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_snack.dart';
import '../../core/widgets/glass.dart';

/// مودالِ «تماس با پشتیبانی»: تماسِ تلفنی + پیام در بله / ایتا / تلگرام.
/// اندازه‌اش مثلِ دیالوگِ اطلاع‌رسانیِ قبلیِ همین گزینه است.
class SupportContactDialog extends StatelessWidget {
  const SupportContactDialog({super.key});

  /// شماره‌ی کاریِ پشتیبانی
  static const phone = '09906314214';

  /// لینکِ حساب‌های پشتیبانی (روابط عمومی ملک) در پیام‌رسان‌ها
  static const baleUrl = 'https://ble.ir/Malek_PublicRelations';
  static const eitaaUrl = 'https://eitaa.com/Malek_PublicRelations';
  static const telegramUrl = 'https://t.me/Malek_PublicRelations';

  static void show() => Get.dialog(const SupportContactDialog());

  static Future<void> _open(String url, String app) async {
    if (url.isEmpty) {
      AppSnack.info('پشتیبانی', 'حساب پشتیبانی در $app به‌زودی اضافه می‌شود.');
      return;
    }
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok) AppSnack.error('خطا', 'باز کردن $app ممکن نشد.');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GlassDialog(
      child: Dialog(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const SizedBox(width: 40),
                  Expanded(
                    child: Text(
                      'تماس با پشتیبانی',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: c.textStrong,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => AppNav.back(),
                    icon: Icon(Icons.close_rounded, color: c.textMuted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: () => _open('tel:$phone', 'شماره‌گیر'),
                  icon: const Icon(Icons.call_rounded, size: 20),
                  label: const Text(
                    'تماس تلفنی',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(child: Divider(color: c.borderSoft)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'پیام به پشتیبانی',
                      style: TextStyle(fontSize: 12.5, color: c.textMuted),
                    ),
                  ),
                  Expanded(child: Divider(color: c.borderSoft)),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _AppIcon(
                    asset: 'assets/images/support_bale.png',
                    label: 'بله',
                    // لوگوی بله خودش حباب است؛ گرد کردنش دُمِ حباب را می‌بُرد
                    clip: false,
                    onTap: () => _open(baleUrl, 'بله'),
                  ),
                  const SizedBox(width: 22),
                  _AppIcon(
                    asset: 'assets/images/support_eitaa.png',
                    label: 'ایتا',
                    onTap: () => _open(eitaaUrl, 'ایتا'),
                  ),
                  const SizedBox(width: 22),
                  _AppIcon(
                    asset: 'assets/images/support_telegram.png',
                    label: 'تلگرام',
                    onTap: () => _open(telegramUrl, 'تلگرام'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({
    required this.asset,
    required this.label,
    required this.onTap,
    this.clip = true,
  });

  final String asset;
  final String label;
  final VoidCallback onTap;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final logo = Image.asset(
      asset,
      width: 48,
      height: 48,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            clip ? ClipOval(child: logo) : logo,
            const SizedBox(height: 6),
            Text(label, style: TextStyle(fontSize: 12, color: c.textMuted)),
          ],
        ),
      ),
    );
  }
}
