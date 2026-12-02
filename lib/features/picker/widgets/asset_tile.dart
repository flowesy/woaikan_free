import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

/// 缩略图内存缓存。
///
/// 格子滚出去再滚回来会重新 build，不缓存的话每次都要重新向插件要一次
/// 解码结果，快速滑动时明显发白。这里只挡「重复解码」这一层，
/// 真正的磁盘缓存由 photo_manager 自己负责。
class ThumbCache {
  ThumbCache._();

  static const int _limit = 240;
  static final Map<String, Uint8List> _cache = <String, Uint8List>{};

  static Uint8List? read(String id) => _cache[id];

  static void put(String id, Uint8List bytes) {
    if (_cache.length >= _limit) _cache.clear();
    _cache[id] = bytes;
  }
}

/// 网格里的一个缩略图格子。
///
/// 240 逻辑像素：4 列格子在 3x 屏上约 270px，取 240 够用且省内存。
class AssetTile extends StatefulWidget {
  const AssetTile({
    super.key,
    required this.asset,
    required this.onTap,
    required this.onLongPress,
    this.durationMs = 0,
  });

  final AssetEntity asset;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// 视频时长。> 0 时右下角画一个 `m:ss` 角标；
  /// 图片传 0（默认），什么都不画。
  final int durationMs;

  @override
  State<AssetTile> createState() => _AssetTileState();
}

class _AssetTileState extends State<AssetTile> {
  late final Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    // 只在 initState 建一次 Future。放在 build 里的话每次重建都会
    // 重新发一次解码请求，滚动时会有大量重复 IO。
    _future = _load();
  }

  Future<Uint8List?> _load() async {
    final hit = ThumbCache.read(widget.asset.id);
    if (hit != null) return hit;
    final bytes = await widget.asset.thumbnailDataWithSize(
      const ThumbnailSize(240, 240),
    );
    if (bytes != null) ThumbCache.put(widget.asset.id, bytes);
    return bytes;
  }

  @override
  Widget build(BuildContext context) {
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: FutureBuilder<Uint8List?>(
        future: _future,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return Container(color: const Color(0xFFF0F0F2));
          }
          return Image.memory(
            data,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.cover,
          );
        },
      ),
    );

    return GestureDetector(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: widget.durationMs <= 0
          ? image
          : Stack(
              fit: StackFit.expand,
              children: [
                image,
                // 时长角标：视频没有这行数字，用户分不清「一张图」
                // 和「一段 3 分钟的视频」，在四列网格里尤其明显。
                Positioned(
                  right: 3,
                  bottom: 3,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        _durationLabel(widget.durationMs),
                        style: const TextStyle(
                          fontSize: 9.5,
                          height: 1.2,
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// `m:ss`；超过一小时的少见到不值得为它多加一层格式。
  String _durationLabel(int ms) {
    final total = (ms / 1000).round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
