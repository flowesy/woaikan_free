import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../../app/theme.dart';

/// 海报二维码的**唯一**画法。帖子海报与邀请海报共用，不许各自写一套。
///
/// ## 为什么不用 `qr_flutter`
///
/// 它的 `QrEyeStyle` 只有 `square` 和 `round` 两个值，`round` 是**正圆**，
/// 不是圆角方形。2026-11-24 那版就是圆点数据模块 + 圆形定位眼，黑覆盖面积
/// 少约 1/4，海报被压缩转发后识别率掉得厉害。要圆角方形必须自己画，
/// 所以改用 `qr` 拿模块矩阵，形状全部在 Canvas 上控制。
///
/// ## 四条不能破的约束
///
/// 1. **静区 ≥ 4 个模块**：码 264 / 33 模块 = 8px 每格，留白 36 = 4.5 格。
/// 2. **白卡圆角必须小于留白**：16 < 36。上一版是 22 > 16，把三个定位眼的
///    外角连着一块弧切掉了，扫码器直接判「不是二维码」。用户看到的是
///    「二维码被白框盖住」，实际是几何上被切。
/// 3. **三个定位眼同色、闭合**，不能单独上色，也不能裁成圆形或异形卡。
/// 4. **颜色对比够**：金色是会员色，但纯金 `#E8B44A` 在白底上只有 1.9:1，
///    扫不出来。所以用深金 `goldOnSoftSub`（#8A6116，5.5:1），浅金只做外圈
///    装饰环——观感是金色，识别靠的是明度差。
///
/// ## 视觉
///
/// 双层卡：外层 348 浅金环（`goldSoft`）+ 内层 336 纯白卡（1px `goldLine`
/// 描边），卡内四角画金色取景框角标。原先单层白卡压在海报浅灰底上几乎没有
/// 轮廓，像「贴了一张纸」；加一层浅金环之后才有浮雕感，且不用阴影
/// （海报是平面风格，阴影会糊）。
class PosterQr {
  PosterQr._();

  /// 内层白卡边长。
  static const double cardSize = 336;

  /// 外层浅金环的厚度。整块外框 = 336 + 6 × 2 = 348。
  static const double ring = 6;

  static const double outerSize = cardSize + ring * 2;
  static const double outerRadius = 20;
  static const double radius = 16;

  /// 二维码本体边长。取 264 是有意的：264 / 33 个模块 = **正好 8px 每格**，
  /// 不产生亚像素缝隙，方块边缘更实心。
  static const double size = 264;

  /// 卡内四周留白 = (336 - 264) / 2。
  static const double pad = (cardSize - size) / 2;

  /// 码与定位眼的颜色：深金。语义上它是「浅金底上的文字色」令牌，
  /// 这里借用是因为项目里没有比它更深的金，而二维码要的就是足够深的金。
  static const Color ink = AppColors.goldOnSoftSub;

  /// 在 [left], [top]（**内层白卡左上角**）处画「浅金环 + 白卡 + 取景框 + 码」。
  ///
  /// [data] 就是分享链接本身，一个字都不改：括号里的 `?inv=` 也算在内。
  static Future<void> paint(
    Canvas canvas, {
    required String data,
    required double left,
    required double top,
  }) async {
    // 外层浅金环（向外扩 ring，所以调用方不用管它）
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left - ring, top - ring, outerSize, outerSize),
        const Radius.circular(outerRadius),
      ),
      Paint()..color = AppColors.goldSoft,
    );

    // 内层白卡 + 1px 浅金描边
    final card = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, cardSize, cardSize),
      const Radius.circular(radius),
    );
    canvas.drawRRect(card, Paint()..color = Colors.white);
    canvas.drawRRect(
      card,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = AppColors.goldLine,
    );

    _frame(canvas, card.outerRect);

    _modules(canvas, data, left + pad, top + pad);
  }

  /// 四角取景框角标。整张码最「设计」的一笔，且完全不碰码本体。
  static void _frame(Canvas canvas, Rect card) {
    const inset = 7.0;
    const len = 16.0;
    final r = card.deflate(inset);
    final p = Paint()
      ..color = AppColors.gold.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    Path corner(double x, double y, double dx, double dy) => Path()
      ..moveTo(x, y + dy * len)
      ..lineTo(x, y)
      ..lineTo(x + dx * len, y);

    canvas.drawPath(corner(r.left, r.top, 1, 1), p);
    canvas.drawPath(corner(r.right, r.top, -1, 1), p);
    canvas.drawPath(corner(r.left, r.bottom, 1, -1), p);
    canvas.drawPath(corner(r.right, r.bottom, -1, -1), p);
  }

  /// 画数据点与三个定位眼。
  static void _modules(Canvas canvas, String data, double left, double top) {
    final QrImage matrix;
    try {
      // `qr` 包分两层：`QrCode` 是编码结果，`QrImage` 才是可查询的模块矩阵。
      matrix = QrImage(
        QrCode.fromData(
          data: data,
          errorCorrectLevel: QrErrorCorrectLevel.M,
        ),
      );
    } catch (_) {
      // 数据不合法（超长等）就只留白卡：海报照常能出，别让整张图生成失败。
      return;
    }

    final n = matrix.moduleCount;

    // 模块边长取整：33 模块时正好 8px，37 模块时取 7px（总宽 259，居中）。
    // 关键在于**每个模块的坐标都是整数像素**——小数坐标会被 Skia 取整，
    // 相邻模块之间就裂出 1px 白缝，整张码看着像褪色的点阵，也影响识别。
    final m = (size / n).floorToDouble();
    final off = ((size - n * m) / 2).floorToDouble();
    final ox = left + off;
    final oy = top + off;

    // 抗锯齿关掉，方块边缘才实；+0.4 兜住像素取整的误差。
    // 所有深模块攒进同一条 Path 再一次性填充——逐个 drawRect 时相邻两块的
    // 共边会被各自光栅化，只要坐标有一点小数就裂出 1px 白缝，
    // 整张码看着像褪色的点阵。合成一条 path 就没有内部接缝。
    final dots = Path();
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (_isEyeArea(r, c, n)) continue;
        if (!matrix.isDark(r, c)) continue;
        dots.addRect(Rect.fromLTWH(ox + c * m, oy + r * m, m + 0.4, m + 0.4));
      }
    }
    canvas.drawPath(
      dots,
      Paint()
        ..color = ink
        ..isAntiAlias = false,
    );

    _eye(canvas, ox, oy, m);
    _eye(canvas, ox + (n - 7) * m, oy, m);
    _eye(canvas, ox, oy + (n - 7) * m, m);
  }

  /// 定位眼占的是三个角的 8×8（含 1 模块白色分隔带）。右下角没有眼，
  /// 别顺手一起跳过了。
  static bool _isEyeArea(int r, int c, int n) {
    final top = r < 8;
    final bottom = r >= n - 8;
    final leftCol = c < 8;
    final rightCol = c >= n - 8;
    return (top && leftCol) || (top && rightCol) || (bottom && leftCol);
  }

  /// 一个定位眼：7×7 外环（圆角）+ 3×3 实心（圆角）。
  ///
  /// 描边居中会溢出半个模块，所以矩形先向内缩 m/2、宽度取 6m，
  /// 描边宽度 m → 外沿正好落在 7×7 的边界上，白环还剩 1 个模块。
  static void _eye(Canvas canvas, double x, double y, double m) {
    final side = 7 * m;
    final radius = side * 0.18;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x + m / 2, y + m / 2, side - m, side - m),
        Radius.circular(radius),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = m
        ..color = ink,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x + 2 * m, y + 2 * m, 3 * m, 3 * m),
        Radius.circular(radius * 0.42),
      ),
      Paint()..color = ink,
    );
  }
}
