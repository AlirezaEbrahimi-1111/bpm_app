import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/persian_number.dart';
import 'app_bottom_nav.dart';

/// شیتِ «درباره ما» — از دراور و صفحه‌ی تنظیمات هر دو استفاده می‌شود
/// تا محتوا یک‌جا و هماهنگ بماند.
///
/// 🔧 طبق درخواست: به‌جایِ چسبیدن به لبه‌ی پایین، یک کارتِ شناور کمی بالاتر از
/// نوارِ پایین (navigationbar) است؛ تا وقتی باز است، دکمه‌ی جستجوی سراسری مخفی می‌ماند.
Future<void> showAboutSheet(BuildContext context) async {
  final c = AppColors.of(context);
  globalSearchSuppressed.value++;
  try {
    // 🔧 اصلاح: Get.bottomSheet پشتِ کارت تا لبه‌ی پایینِ گوشی یک لایه
    // می‌کشید (در مرورگر بیرون می‌زد) — حالا یک دیالوگِ ساده که خودِ کارت
    // را جدا و با فاصله از پایین (بالایِ نوارِ پایین) می‌گذارد
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'بستن',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 220),
      transitionBuilder: (_, anim, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.25),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOut)),
        child: FadeTransition(opacity: anim, child: child),
      ),
      pageBuilder: (ctx, _, _) => Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, navBarFootprint(ctx) + 12),
          child: Material(
            color: Colors.transparent,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: SafeArea(
                top: false,
                bottom: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: c.borderSoft,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [c.primary, const Color(0xFF22D3EE)],
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Icon(
                        Icons.task_alt_rounded,
                        color: Colors.white,
                        size: 34,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'آوای شرق ملک',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: c.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'سامانه مدیریت یکپارچه فرآیندها',
                      style: TextStyle(fontSize: 13, color: c.textMuted),
                    ),
                    const SizedBox(height: 12),
                    // 🔧 رفعِ باگ: قبلاً «نسخه ۴.۰» هاردکد بود (همون‌طور که در
                    // صفحه‌ی تنظیمات هم بود) — حالا از pubspec خونده می‌شه
                    FutureBuilder<PackageInfo>(
                      future: PackageInfo.fromPlatform(),
                      builder: (context, snapshot) {
                        final v = snapshot.data?.version;
                        return Text(
                          v == null ? '' : toPersianDigits('نسخه $v'),
                          style: TextStyle(fontSize: 12, color: c.textMuted),
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  } finally {
    globalSearchSuppressed.value--;
  }
}
