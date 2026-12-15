import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 🔧 طبق درخواست (فعلاً فقط داشبورد): سبکِ گلس‌مورفیسم.
/// رنگِ پایه‌ی پس‌زمینه — نوارِ بالایِ صفحه (main_shell) هم همین را می‌گیرد.
const dashBgTop = Color(0xFFEFE9FD);

bool glassIsDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// پس‌زمینه‌ی داشبورد: 🔧 طبق درخواست تک‌رنگِ بنفشِ کم‌رنگ (بدونِ لکه‌هایِ رنگی).
/// تمِ تاریک همان bgPage.
class DashGlassBackground extends StatelessWidget {
  const DashGlassBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ColoredBox(color: glassIsDark(context) ? c.bgPage : dashBgTop);
  }
}

/// تزئینِ شیشه‌ای بدونِ blur (برای اجزایِ کوچک/متحرک: چیپ‌ها، روزِ تقویم)
BoxDecoration dashGlassDecoration(
  BuildContext context, {
  double radius = 18,
  double opacity = 1,
  bool small = false,
  Color? borderColor,
  Color? tint,
}) {
  final dark = glassIsDark(context);
  final base = dark ? Colors.white : Colors.white;
  final fill = dark ? 0.07 : 0.55;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.alphaBlend(
          (tint ?? base).withValues(alpha: tint == null ? 0 : 0.10),
          base.withValues(alpha: (fill + (dark ? 0.03 : 0.15)) * opacity),
        ).withValues(alpha: (fill + (dark ? 0.03 : 0.15)) * opacity),
        base.withValues(alpha: fill * 0.7 * opacity),
      ],
    ),
    border: Border.all(
      color:
          borderColor ??
          Colors.white.withValues(alpha: (dark ? 0.14 : 0.75) * opacity),
      width: borderColor != null ? 1.3 : 1,
    ),
    boxShadow: opacity < 0.5 ? null : dashSoftShadow(context, small: small),
  );
}

/// کارتِ شیشه‌ای: پشتش مات (blur) + لایه‌ی سفیدِ نیمه‌شفاف + لبه‌ی روشن + سایه‌ی نرم
class GlassBox extends StatelessWidget {
  const GlassBox({
    super.key,
    required this.child,
    this.radius = 18,
    this.padding,
    this.margin,
    this.tint,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final dark = glassIsDark(context);
    final r = BorderRadius.circular(radius);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: dashSoftShadow(context),
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter.grouped(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    (tint ?? Colors.white).withValues(
                      alpha: tint == null ? 0 : (dark ? 0.12 : 0.14),
                    ),
                    Colors.white.withValues(alpha: dark ? 0.10 : 0.72),
                  ),
                  Colors.white.withValues(alpha: dark ? 0.05 : 0.45),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: dark ? 0.14 : 0.8),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// سایه‌ی نرمِ کارت‌ها/باکس‌هایِ داشبورد (کمی متمایل به بنفش در تمِ روشن)
List<BoxShadow> dashSoftShadow(BuildContext context, {bool small = false}) {
  final dark = glassIsDark(context);
  return [
    BoxShadow(
      color: dark
          ? Colors.black.withValues(alpha: 0.30)
          : const Color(0xFF6D4BC4).withValues(alpha: small ? 0.08 : 0.12),
      blurRadius: small ? 12 : 24,
      offset: Offset(0, small ? 4 : 8),
    ),
  ];
}

/// نوار/دکمه‌ی شیشه‌ای با blur — برایِ نوارِ پایین و دکمه‌هایِ نوارِ بالا
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    required this.borderRadius,
    this.blur = 20,
    this.small = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blur;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final dark = glassIsDark(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: dashSoftShadow(context, small: small),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: dark ? 0.12 : 0.70),
                  Colors.white.withValues(alpha: dark ? 0.06 : 0.45),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: dark ? 0.16 : 0.85),
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// پرِ فیلدها/دکمه‌هایِ خطیِ رویِ پس‌زمینه‌ی گلس (جستجو، فیلتر)
Color glassFieldFill(BuildContext context) =>
    Colors.white.withValues(alpha: glassIsDark(context) ? 0.07 : 0.6);

/// لبه‌ی روشنِ فیلدهایِ شیشه‌ای
Color glassFieldBorder(BuildContext context) =>
    Colors.white.withValues(alpha: glassIsDark(context) ? 0.14 : 0.85);

/// 🔧 طبق درخواست: باتم‌شیتِ شیشه‌ای — پشتش (صفحه‌ی تیره‌شده) مات دیده می‌شود.
/// باتم‌شیت باید backgroundColor: Colors.transparent داشته باشد و محتوایش
/// پس‌زمینه‌ی تو‌پُر نداشته باشد.
class GlassSheet extends StatelessWidget {
  const GlassSheet({
    super.key,
    required this.child,
    this.radius = 24,
    this.allCorners = false,
  });

  final Widget child;
  final double radius;

  /// کارتِ شناور (همه‌ی گوشه‌ها گرد، لبه‌ی روشن دورتادور) — مثلِ «درباره ما»
  final bool allCorners;

  @override
  Widget build(BuildContext context) {
    final dark = glassIsDark(context);
    final c = AppColors.of(context);
    final r = allCorners
        ? BorderRadius.circular(radius)
        : BorderRadius.vertical(top: Radius.circular(radius));
    final edge = Colors.white.withValues(alpha: dark ? 0.18 : 0.9);
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: r,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark
                  ? [
                      c.surfaceContainerLow.withValues(alpha: 0.74),
                      c.surfaceContainerLow.withValues(alpha: 0.62),
                    ]
                  : [
                      const Color(0xFFFBF9FF).withValues(alpha: 0.78),
                      const Color(0xFFF1EBFF).withValues(alpha: 0.66),
                    ],
            ),
            border: allCorners
                ? Border.all(color: edge)
                : Border(top: BorderSide(color: edge)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// خطِ جداکننده‌ی نرم داخلِ کارت‌هایِ شیشه‌ای
Color glassDivider(BuildContext context) => glassIsDark(context)
    ? Colors.white.withValues(alpha: 0.08)
    : const Color(0xFF8E57FE).withValues(alpha: 0.10);

/// نوارِ تمام‌عرضِ شیشه‌ای (بدونِ گوشه‌ی گرد) — برای نوارِ بالای گفتگو،
/// کادرِ نوشتن و نوارِ پیامِ سنجاق‌شده؛ کمی مات‌تر از کارت‌ها تا متن خوانا بماند
class GlassBar extends StatelessWidget {
  const GlassBar({
    super.key,
    required this.child,
    this.topEdge = false,
    this.bottomEdge = false,
  });

  final Widget child;
  final bool topEdge;
  final bool bottomEdge;

  @override
  Widget build(BuildContext context) {
    final dark = glassIsDark(context);
    final c = Theme.of(context).colorScheme;
    final edge = BorderSide(
      color: dark
          ? Colors.white.withValues(alpha: 0.10)
          : const Color(0xFF8E57FE).withValues(alpha: 0.12),
    );
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: dark
                ? c.surfaceContainerLow.withValues(alpha: 0.72)
                : const Color(0xFFFBF9FF).withValues(alpha: 0.74),
            border: Border(
              top: topEdge ? edge : BorderSide.none,
              bottom: bottomEdge ? edge : BorderSide.none,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
