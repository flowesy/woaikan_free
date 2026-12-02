import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/app/brand_config.dart';
import 'package:woaikan/features/invite/invite_poster.dart';
import 'package:woaikan/features/article/share_sheet.dart';
import 'package:woaikan/widgets/poster/poster_qr.dart';

/// 海报只有静态几何，没有交互，所以这里测的是**尺寸换算与合成能不能跑通**，
/// 不是像素比对（golden 里没有海报，码本身随链接变化，逐像素没有意义）。
///
/// 这些断言都能挡住 2026-11-24 那次事故：当时白卡圆角 22 比四周留白 16 还大，
/// 把二维码三个定位眼的外角削掉了，用户看到的现象是「二维码被白框盖住」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('宣传语从 brand_config 出，两张海报共用一份', () {
    expect(BrandConfig.slogan, '年轻人的社区');
  });

  test('二维码留白 ≥ 4 个模块，且白卡圆角小于留白', () {
    // 帖子链接 44 字符 → QR version 4 → 33×33 模块（最密的那种）。
    const modules = 33;
    final module = PosterQr.size / modules;
    expect(
      PosterQr.pad,
      greaterThanOrEqualTo(module * 4),
      reason: 'QR 规范的静区是 4 个模块，少了扫码器会找不到边界',
    );
    expect(
      PosterQr.radius,
      lessThan(PosterQr.pad),
      reason: '圆角大于留白 → 码的四角落在圆角弧外，被切掉',
    );
  });

  test('帖子海报加高到 1500，码卡整体落在画布内', () {
    expect(ShareSheet.posterHeight, 1500);
    expect(ShareSheet.posterWidth, 750);

    // 底部区：分隔线 1052，码卡上边 1108，下边 1108+336=1444，画布 1500。
    const cardTop = 1108.0;
    const cardBottom = cardTop + PosterQr.cardSize;
    expect(cardBottom, lessThan(ShareSheet.posterHeight.toDouble()));
    expect(cardBottom - 1052, lessThan(1500 - 1052));
  });

  testWidgets('邀请海报能合成出 750×1500 的 PNG', (tester) async {
    // 合成里全是真异步（解码 PNG、Picture.toImage），fake async 下会一直等，
    // 必须 runAsync 放出去跑。
    late Uint8List bytes;
    await tester.runAsync(() async {
      bytes = await InvitePoster.build(
        code: 10105,
        nickname: '七北',
        avatarUrl: '', // 走「昵称首字」降级路径
      );
    });
    expect(bytes.length, greaterThan(2000));

    late ui.Image image;
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(bytes);
      image = (await codec.getNextFrame()).image;
    });
    expect(image.width, InvitePoster.width);
    expect(image.height, InvitePoster.height);
  });
}
