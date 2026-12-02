import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../api_config.dart';
import '../../app/theme.dart';
import '../../widgets/poster/poster_avatar.dart';
import '../../widgets/poster/poster_brand_block.dart';
import '../../widgets/poster/poster_qr.dart';

/// 邀请海报：一张可以直接发到群里的图，扫上面那个码就落到 `/i/{code}`。
///
/// 为什么要做：原来邀请页只有一个弹窗式的二维码，用户要么截屏（会带上状态栏
/// 和半透明遮罩），要么放弃。「复制链接」在微信里会被折叠成一行灰字，
/// 不如一张图好发。与帖子海报同尺寸 750×1500，相册里两张看着是一套。
///
/// 版式是**居中**的，跟帖子海报的左对齐不同：帖子海报有封面和标题当主体，
/// 邀请海报只有「人」，居中才不散。内容少，所以大留白——不是排不满，
/// 邀请这种事本来就要显得干净。
///
/// 不显示「已邀请 N 人」：多数人都是 0，写出来反而劝退。
class InvitePoster {
  InvitePoster._();

  static const int width = 750;
  static const int height = 1500;

  static const double _avatarSize = 160;
  static const double _avatarTop = 130;

  /// 画一张邀请海报，返回 PNG 字节。合成全在客户端，不发任何请求。
  ///
  /// [code] 为 0 时不该调到这里（调用方先判 `hasCode`）——0 拼进链接就是坏码。
  static Future<Uint8List> build({
    required int code,
    required String nickname,
    required String avatarUrl,
  }) async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    const w = width;
    const h = height;

    canvas.drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = AppColors.page,
    );

    // 头像：只读磁盘缓存，没命中（或已清缓存）就画昵称首字，海报照常出。
    final avatar = await PosterAvatar.load(avatarUrl);
    final avatarRect = Rect.fromLTWH(
      (w - _avatarSize) / 2,
      _avatarTop,
      _avatarSize,
      _avatarSize,
    );
    PosterAvatar.paint(
      canvas,
      rect: avatarRect,
      name: nickname,
      image: avatar,
    );
    PosterAvatar.ring(canvas, avatarRect, width: 5);

    // 昵称
    _centered(
      canvas,
      nickname.isEmpty ? '一位朋友' : nickname,
      const TextStyle(
        fontSize: 38,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
      top: 330,
    );

    // 一句话说明
    _centered(
      canvas,
      '邀请你加入「我爱看」',
      const TextStyle(
        fontSize: 24,
        height: 1.2,
        color: AppColors.textSecondary,
      ),
      top: 384,
    );

    // 金色短线：和帖子海报同一处装饰语言（标题上那条 32×3 的线）。
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH((w - 48) / 2, 452, 48, 4),
        const Radius.circular(2),
      ),
      Paint()..color = AppColors.gold,
    );

    _centered(
      canvas,
      '我的邀请码',
      const TextStyle(
        fontSize: 20,
        height: 1.2,
        letterSpacing: 2,
        color: AppColors.textTertiary,
      ),
      top: 482,
    );

    // 邀请码本体。用 goldDeep 而不是实金：浅灰底上实金太淡，压在 76px 上会糊。
    _centered(
      canvas,
      '$code',
      const TextStyle(
        fontSize: 76,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 4,
        color: AppColors.goldDeep,
      ),
      top: 514,
    );

    // 二维码（码内容就是 `https://share.example.com/i/{code}`，27 字符 = 25×25 模块，
    // 比帖子海报的 33×33 稀，同样 260 更好扫）。
    await PosterQr.paint(
      canvas,
      data: ApiConfig.inviteUrl(code),
      left: (w - PosterQr.cardSize) / 2,
      top: 680,
    );

    _centered(
      canvas,
      '扫码下载 App，注册后自动成为你的邀请',
      const TextStyle(
        fontSize: 22,
        height: 1.2,
        color: AppColors.textTertiary,
      ),
      top: 1060,
    );

    canvas.drawLine(
      const Offset(120, 1210),
      const Offset(w - 120, 1210),
      Paint()..color = AppColors.divider,
    );

    await PosterBrandBlock.paint(canvas, centerX: w / 2, top: 1258);

    final pic = rec.endRecording();
    final image = await pic.toImage(w, h);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  /// 水平居中画一行字。
  static void _centered(
    Canvas canvas,
    String text,
    TextStyle style, {
    required double top,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: width - 120.0);
    tp.paint(canvas, Offset((width - tp.width) / 2, top));
  }
}
