import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../features/article/parse/gallery_saver.dart';
import '../app_toast.dart';

/// 海报大图预览页：整张海报铺在页面上让用户看清，底部「保存到相册」才真的落盘。
///
/// 生成好的 PNG 字节由上一页传进来，这里只负责显示与保存，不再重复合成。
/// 背景用视频页同款近黑（不是纯黑），把浅色海报衬得更清楚。
///
/// 帖子海报与邀请海报共用：两张都是「合成 → 预览 → 用户点保存」这条链路，
/// 各写一份必然走偏（一个能双指缩放、一个不能，用户会以为坏了）。
///
/// 依赖 `features/article/parse/gallery_saver.dart` 是历史遗留：它本来是
/// 发布解析页的保存工具，但 `GallerySaver.save` 本身就是「把一个文件丢进相册」
/// 这么一件事，与解析无关。移动它会牵动解析页，收益不值，先留原处。
class PosterPreviewPage extends StatefulWidget {
  const PosterPreviewPage({
    super.key,
    required this.bytes,
    required this.fileName,
  });

  final Uint8List bytes;

  /// 落到临时目录时的文件名（不含扩展名），例如 `poster_12`。
  final String fileName;

  static Route<void> route({
    required Uint8List bytes,
    required String fileName,
  }) =>
      MaterialPageRoute<void>(
        builder: (_) => PosterPreviewPage(bytes: bytes, fileName: fileName),
      );

  @override
  State<PosterPreviewPage> createState() => _PosterPreviewPageState();
}

class _PosterPreviewPageState extends State<PosterPreviewPage> {
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final dir = await Directory.systemTemp.createTemp('wak_share_');
      final file = File('${dir.path}/${widget.fileName}.png');
      await file.writeAsBytes(widget.bytes);
      await GallerySaver.save(file.path, isVideo: false);
      if (mounted) {
        AppToast.show(context, '海报已保存到相册', tone: AppToastTone.success);
      }
    } catch (_) {
      if (mounted) {
        AppToast.show(context, '海报保存失败，请重试', tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.videoBg,
      appBar: AppBar(
        backgroundColor: AppColors.videoBg,
        foregroundColor: Colors.white,
        title: const Text('海报预览'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 3,
                child: Center(
                  child: Image.memory(widget.bytes, fit: BoxFit.contain),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              child: SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_outlined, size: 18),
                  label: Text(_saving ? '保存中' : '保存到相册'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(23),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
