import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

/// M83 头像裁剪页的 JPEG 编码链路（`avatar_crop_page.dart` 用同一套 API）。
///
/// 这是运行时行为，analyze 查不出来——`Image.fromBytes` 的参数名
/// 在 image 4.x 各小版本间变过（order → numChannels），必须真跑一次。
void main() {
  test('RGBA 像素 → JPEG quality 90 编码成功且体积远低于 3MB 上限', () {
    // 造一张 1024×1024 的渐变图（纯色会 bias 体积估计，渐变更接近照片）。
    final raw = Uint8List(1024 * 1024 * 4);
    for (var i = 0; i < 1024 * 1024; i++) {
      raw[i * 4] = (i * 7) & 0xff;
      raw[i * 4 + 1] = (i * 3) & 0xff;
      raw[i * 4 + 2] = (i * 11) & 0xff;
      raw[i * 4 + 3] = 0xff;
    }

    final img = im.Image.fromBytes(
      width: 1024,
      height: 1024,
      bytes: raw.buffer,
      numChannels: 4,
    );
    final jpg = im.encodeJpg(img, quality: 90);

    expect(jpg, isNotEmpty);
    // 与 AvatarCache._maxBytes 的关系是这条链路存在的意义。
    expect(jpg.lengthInBytes, lessThan(3 * 1024 * 1024));
    // 解回来自证尺寸没丢。
    final decoded = im.decodeJpg(jpg);
    expect(decoded?.width, 1024);
    expect(decoded?.height, 1024);
  });
}
