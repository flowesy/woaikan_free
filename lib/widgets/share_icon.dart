import 'package:flutter/material.dart';

/// 分享图标：照字节 IconPark 的 ShareTwo / outline 手画，不引图标库、不用 PNG。
///
/// 形状：右上一个折角箭头（先向右、再折向左下），加一条从右下绕到左上的弧线，
/// 围出一块开放的方框。原图是粗描边、圆头圆角，这里用同一口径。
///
/// 视频页是深色蒙层，颜色传白色即可，不用另备一张图。
class ShareIcon extends StatelessWidget {
  const ShareIcon({
    super.key,
    required this.color,
    this.size = 24,
  });

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _ShareIconPainter(color: color),
    );
  }
}

class _ShareIconPainter extends CustomPainter {
  _ShareIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // 以 24×24 为设计稿等比缩放，与字节原图的 2px 描边一致。
    final s = size.width / 24;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.save();
    canvas.scale(s);

    // 右上折角箭头：横段 → 竖段（构成箭头的两条边），再从角点指向中心。
    final arrow = Path()
      ..moveTo(14, 4.4)
      ..lineTo(20, 4.4)
      ..lineTo(20, 10.4);
    canvas.drawPath(arrow, p);
    canvas.drawLine(const Offset(20, 4.4), const Offset(12.4, 12), p);

    // 绕到左下的弧线：右下 → 上 → 左 → 左下，围住一块开放方框。
    final arc = Path()
      ..moveTo(18, 14)
      ..lineTo(18, 18.4)
      ..arcToPoint(const Offset(13.6, 22.8),
          radius: const Radius.circular(4.4), clockwise: true)
      ..lineTo(5.6, 22.8)
      ..arcToPoint(const Offset(1.2, 18.4),
          radius: const Radius.circular(4.4), clockwise: true)
      ..lineTo(1.2, 11.6)
      ..arcToPoint(const Offset(5.6, 7.2),
          radius: const Radius.circular(4.4), clockwise: true)
      ..lineTo(10.4, 7.2);
    canvas.drawPath(arc, p);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShareIconPainter old) => old.color != color;
}
