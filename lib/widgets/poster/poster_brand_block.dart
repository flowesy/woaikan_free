import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';

/// 海报底部的品牌块：App 图标 + 「我爱看」+ 宣传语「年轻人的社区」。
///
/// 2026-11-25 加第二行。只放图标和名字时，左下角一大片空——海报是发到
/// 群里的引流素材，这块空着会显得像没做完。加一行六字的定位语，
/// 正好把「这是什么 App」补上，又不抢作者行与标题。
///
/// 宣传语从 [BrandConfig.slogan] 取，不写死：它同时出现在帖子海报和
/// 邀请海报上，写两份将来换品牌必漏一张。
///
/// 字号刻意比 App 内小一档（26/20，海报画布 750 宽，换算到手机屏
/// 约 13/10pt）：这块是落款，不该和标题抢注意力。
class PosterBrandBlock {
  PosterBrandBlock._();

  static const String logoAsset = 'assets/branding/app_icon.png';

  static const double logoSize = 96;
  static const double gap = 18;
  static const double titleSize = 26;
  static const double sloganSize = 20;

  /// 主标与副标之间的行距。
  static const double lineGap = 4;

  static TextPainter _title() => TextPainter(
        text: const TextSpan(
          text: '我爱看',
          style: TextStyle(
            fontSize: titleSize,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  static TextPainter _slogan() => TextPainter(
        text: const TextSpan(
          text: BrandConfig.slogan,
          style: TextStyle(
            fontSize: sloganSize,
            height: 1.0,
            letterSpacing: 1,
            color: AppColors.textSecondary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  /// 整块外框尺寸（含图标）。居中排版时先量再算左边界。
  static Size measure({double logo = logoSize}) {
    final t = _title();
    final s = _slogan();
    final textW = t.width > s.width ? t.width : s.width;
    return Size(logo + gap + textW, logo);
  }

  /// 画品牌块。
  ///
  /// 二选一定位：[left] 左对齐（帖子海报，和标题左边缘齐），
  /// [centerX] 居中（邀请海报）。两个都不传就按 left = 32 画。
  static Future<void> paint(
    Canvas canvas, {
    double? left,
    double? centerX,
    required double top,
    double logo = logoSize,
  }) async {
    var x = left ?? 32;
    if (centerX != null) x = centerX - measure(logo: logo).width / 2;

    final image = await _loadLogo();
    if (image != null) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(
          0,
          0,
          image.width.toDouble(),
          image.height.toDouble(),
        ),
        Rect.fromLTWH(x, top, logo, logo),
        Paint()..filterQuality = FilterQuality.high,
      );
    }

    final t = _title();
    final s = _slogan();
    final blockH = t.height + lineGap + s.height;
    final y0 = top + (logo - blockH) / 2;
    final textX = x + logo + gap;
    t.paint(canvas, Offset(textX, y0));
    s.paint(canvas, Offset(textX, y0 + t.height + lineGap));
  }

  static Future<ui.Image?> _loadLogo() async {
    try {
      final data = await rootBundle.load(logoAsset);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }
}
