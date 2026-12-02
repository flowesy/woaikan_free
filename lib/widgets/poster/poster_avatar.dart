import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/avatar_cache.dart';
import '../../core/image_disk_cache.dart';
import '../../core/image_url.dart';

/// 海报上的头像：**只读磁盘缓存，绝不下载**。
///
/// 详情页 / 邀请页刚刚显示过这张头像，`files/img/` 里大概率已经有。
/// 为了一张 32px 的图再打一次网络请求不值——慢、可能超时，
/// 还会让「生成海报」按钮转半天。没命中就返回 null，调用方画首字圆。
///
/// 帖子海报（作者头像 32）与邀请海报（自己头像 160）共用这一份。
class PosterAvatar {
  PosterAvatar._();

  static Future<ui.Image?> load(String url) async {
    if (url.isEmpty) return null;
    try {
      // 两条通道都查：别人的头像在 files/img/（AppImage 落的），
      // 自己的头像在 files/avatar/（AvatarCache 落的，文件名带 uid）。
      // 只查前者时，第一次点「生成海报」自己的头像必然是昵称首字。
      final f = ImageDiskCache.instance.cachedFileSync(ImageUrl.avatar(url));
      final bytes = f != null
          ? await f.readAsBytes()
          : await AvatarCache.instance.bytesFor(url);
      if (bytes == null || bytes.isEmpty) return null;
      final codec = await ui.instantiateImageCodec(bytes);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }

  /// 圆形裁切画头像；[image] 为空时画浅紫底 + 昵称首字。
  static void paint(
    Canvas canvas, {
    required Rect rect,
    required String name,
    ui.Image? image,
  }) {
    final radius = rect.width / 2;
    if (image != null) {
      final side = image.width < image.height
          ? image.width.toDouble()
          : image.height.toDouble();
      canvas.save();
      canvas.clipPath(Path()..addOval(rect));
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(
          (image.width - side) / 2,
          (image.height - side) / 2,
          side,
          side,
        ),
        rect,
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.restore();
      return;
    }

    canvas.drawCircle(rect.center, radius, Paint()..color = const Color(0xFFEDE9F9));
    final first = name.isEmpty ? '友' : String.fromCharCode(name.runes.first);
    final tp = TextPainter(
      text: TextSpan(
        text: first,
        style: TextStyle(
          // 首字跟着圆的直径走：32 的头像写 16，160 的写 64。
          fontSize: radius * 0.95,
          height: 1.0,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF7A6FA8),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(rect.center.dx - tp.width / 2, rect.center.dy - tp.height / 2),
    );
  }

  /// 头像外侧一圈白描边。海报底色是浅灰，头像压在码卡旁边时不描边会糊。
  static void ring(Canvas canvas, Rect rect, {double width = 4}) {
    canvas.drawCircle(
      rect.center,
      rect.width / 2 - width / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = Colors.white,
    );
  }
}
