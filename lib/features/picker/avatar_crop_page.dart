import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as im;

import '../../app/theme.dart';
import '../../core/album_media.dart';

/// 头像裁剪页（1:1 方形）。
///
/// 只有头像走这一页，将来发帖选图直接传原图，不裁剪。
///
/// **导出 1024×1024 JPEG（quality 90）**（2026-11-28 从「原分辨率 PNG」改来）：
/// 头像全 App 最大显示 68dp，×3 倍屏也只有 204 物理像素，1024 已是 5 倍冗余；
/// 而一张 4000×4000 的照片按原分辨率出 PNG 会到 4–8MB——超过
/// `AvatarCache` 的单张 3MB 上限，后果是「我的头像」永远显示不出来，
/// 而且每次启动都完整重下一遍。1024 的 JPEG 在 100–300KB，两边都保住。
///
/// 为什么用 `image` 包而不是 `dart:ui`：`toByteData` 只有 raw 和 PNG 两种格式，
/// 引擎不编 JPEG。选纯 Dart 的 image 包（无平台代码），编 1024² 约 0.3–1s，
/// 「保存」按钮本来就有 loading 态，可接受。
///
/// 另一个刻意的选择：不做原生压缩通道。没有需要原生侧处理的重编码，
/// 纯 Dart 的 Canvas + image 包就能完成裁剪，少一整个 Kotlin 文件。
class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({super.key, required this.source});

  final PickedImage source;

  static Route<PickedImage> route({required PickedImage source}) =>
      MaterialPageRoute<PickedImage>(
        builder: (_) => AvatarCropPage(source: source),
      );

  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  ui.Image? _image;
  double _scale = 1;
  double _startScale = 1;
  Offset _offset = Offset.zero;
  bool _saving = false;

  // 显示与导出必须用同一个裁剪框尺寸，否则导出的区域和用户看到的不一致。
  // 由 LayoutBuilder 写入，_save 读取，不在别处另算一遍。
  double _frame = 0;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _decode() async {
    try {
      // decodeImageFromList 在新版 dart:ui 里是 callback 形式，
      // 这里要拿 ui.Image 对象做 Canvas 裁剪，用 codec 形式更直接。
      final codec = await ui.instantiateImageCodec(widget.source.bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (mounted) setState(() => _image = frame.image);
    } catch (_) {
      // 解码失败（损坏的图片、不支持的格式）时退回原图：
      // 宁可不裁剪，也不能让用户换不了头像。
      if (mounted) Navigator.of(context).pop(widget.source);
    }
  }

  double _baseScale(double frame) {
    final image = _image!;
    return math.max(frame / image.width, frame / image.height);
  }

  /// 把拖动限制在「图片始终铺满裁剪框」的范围内。
  /// 不限制的话用户能把图拖走，框里露出黑边，导出的 PNG 就会带黑块。
  Offset _clamp(Offset value, double frame) {
    final image = _image!;
    final total = _baseScale(frame) * _scale;
    final maxX = math.max(0.0, (image.width * total - frame) / 2);
    final maxY = math.max(0.0, (image.height * total - frame) / 2);
    return Offset(value.dx.clamp(-maxX, maxX), value.dy.clamp(-maxY, maxY));
  }

  Future<void> _save() async {
    final image = _image;
    if (image == null || _saving || _frame <= 0) return;
    setState(() => _saving = true);
    try {
      final frame = _frame;
      final total = _baseScale(frame) * _scale;
      final drawW = image.width * total;
      final drawH = image.height * total;
      final dst = Rect.fromLTWH(
        (frame - drawW) / 2 + _offset.dx,
        (frame - drawH) / 2 + _offset.dy,
        drawW,
        drawH,
      );

      // 裁剪框 [0,0,frame,frame] 对应到原图的矩形。
      // 输出固定 1024×1024：src 是「用户框住的原图区域」，dst 把它缩放到
      // 输出尺寸。缩放必须带 filterQuality，否则默认的 none 会出马赛克。
      final srcW = frame / total;
      final srcH = frame / total;
      final src = Rect.fromLTWH(
        (-dst.left / total).clamp(0.0, image.width - srcW),
        (-dst.top / total).clamp(0.0, image.height - srcH),
        srcW,
        srcH,
      );
      const out = 1024;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        image,
        src,
        Rect.fromLTWH(0, 0, out.toDouble(), out.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final cropped = await picture.toImage(out, out);
      final raw = await cropped.toByteData(format: ui.ImageByteFormat.rawRgba);
      cropped.dispose();
      if (raw == null) throw StateError('裁剪像素读取失败');

      // RGBA → JPEG（quality 90）。image 包的 fromBytes 要 ByteBuffer。
      final encoded = im.encodeJpg(
        im.Image.fromBytes(
          width: out,
          height: out,
          bytes: raw.buffer,
          numChannels: 4,
        ),
        quality: 90,
      );

      if (!mounted) return;
      Navigator.of(context).pop(PickedImage(encoded, 'jpg'));
    } catch (_) {
      // 裁剪失败不阻断换头像：退回原始图片，让用户至少能传上去。
      if (mounted) Navigator.of(context).pop(widget.source);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            '取消',
            style: TextStyle(color: Colors.white, fontSize: 14),
          ),
        ),
        title: const Text(
          '裁剪头像',
          style: TextStyle(color: Colors.white, fontSize: 15),
        ),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(
              '使用',
              style: TextStyle(
                color: _saving ? Colors.white38 : AppColors.primary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      body: _image == null
          ? const Center(
              child: CircularProgressIndicator(color: Colors.white54),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final frame = math.min(
                  constraints.maxWidth - 32,
                  constraints.maxHeight - 120,
                );
                _frame = frame;
                return Column(
                  children: [
                    const Spacer(),
                    Center(
                      child: SizedBox(
                        width: frame,
                        height: frame,
                        child: ClipRect(
                          child: GestureDetector(
                            onScaleStart: (_) => _startScale = _scale,
                            onScaleUpdate: (details) {
                              final next = (_startScale * details.scale).clamp(
                                1.0,
                                4.0,
                              );
                              setState(() {
                                // 双指缩放时 focalPointDelta 也会跳动，
                                // 只在缩放值没变化时当作平移处理。
                                if ((next - _scale).abs() < 0.001) {
                                  _offset += details.focalPointDelta;
                                }
                                _scale = next;
                                _offset = _clamp(_offset, frame);
                              });
                            },
                            child: CustomPaint(
                              painter: _CropPainter(
                                image: _image!,
                                scale: _scale,
                                offset: _offset,
                              ),
                              size: Size(frame, frame),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 28),
                      child: Text(
                        '拖动调整位置，双指缩放',
                        style: TextStyle(fontSize: 12.5, color: Colors.white54),
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter({
    required this.image,
    required this.scale,
    required this.offset,
  });

  final ui.Image image;
  final double scale;
  final Offset offset;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = size.width;
    final base = math.max(frame / image.width, frame / image.height);
    final total = base * scale;
    final drawW = image.width * total;
    final drawH = image.height * total;
    final dst = Rect.fromLTWH(
      (frame - drawW) / 2 + offset.dx,
      (frame - drawH) / 2 + offset.dy,
      drawW,
      drawH,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      dst,
      Paint(),
    );
    final border = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(Offset.zero & size, border);
    // 九宫格参考线，帮用户把脸放在中间；只在裁剪页出现。
    final guide = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 0.6;
    for (var i = 1; i < 3; i++) {
      final d = frame * i / 3;
      canvas.drawLine(Offset(d, 0), Offset(d, frame), guide);
      canvas.drawLine(Offset(0, d), Offset(frame, d), guide);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.image != image || old.scale != scale || old.offset != offset;
}
