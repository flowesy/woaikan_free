import 'package:flutter/material.dart';

/// 爱看点图标：一只眼睛 + 一点星光。
///
/// 「看」是那只眼，「点」是它右上方那一点光。手画，不引图标库、不用 PNG，
/// 与 `ShareIcon` 同一套做法——项目里的小图标一律自己画，避免为了一个
/// 图形拖进一整个图标包的体积。
///
/// 深色资产卡上传白色，浅色底上传主题紫，同一个 widget 换 [color] 即可。
class AikanPointIcon extends StatelessWidget {
  const AikanPointIcon({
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
      painter: _AikanPointIconPainter(color: color),
    );
  }
}

class _AikanPointIconPainter extends CustomPainter {
  _AikanPointIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // 以 24×24 为设计稿等比缩放
    final s = size.width / 24;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    canvas.save();
    canvas.scale(s);

    // 杏形眼眶：上下两条对称弧线合成一个整圆角轮廓
    final eye = Path()
      ..moveTo(2.5, 12)
      ..cubicTo(5.5, 7.5, 18.5, 7.5, 21.5, 12)
      ..cubicTo(18.5, 16.5, 5.5, 16.5, 2.5, 12)
      ..close();
    canvas.drawPath(eye, stroke);

    // 瞳孔
    canvas.drawCircle(const Offset(12, 12), 2.9, fill);

    // 右上四角星：「点」的那一下
    final star = Path()
      ..moveTo(18.2, 2.6)
      ..lineTo(19.0, 4.3)
      ..lineTo(20.7, 5.1)
      ..lineTo(19.0, 5.9)
      ..lineTo(18.2, 7.6)
      ..lineTo(17.4, 5.9)
      ..lineTo(15.7, 5.1)
      ..lineTo(17.4, 4.3)
      ..close();
    canvas.drawPath(star, fill);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AikanPointIconPainter old) => old.color != color;
}
