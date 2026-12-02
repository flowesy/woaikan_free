import 'dart:io';

import 'package:flutter/material.dart';

/// 一张可放大的图。
///
/// 私信里有本地临时文件就优先用它（刚发出去的图不用等 CDN），
/// 没有就走 [url]。
class ViewerItem {
  const ViewerItem({required this.url, this.localPath = ''});

  final String url;
  final String localPath;
}

/// 全屏看图页：双指缩放、双击放大、左右翻页、下滑关闭。
///
/// 放 `widgets/` 而不是某个板块里：私信与正文详情两个板块共用。
///
/// 不用 `photo_view` 之类的库：`InteractiveViewer` 是 Flutter 自带的，
/// 少一个依赖就少一处升级风险。
class ImageViewerPage extends StatefulWidget {
  const ImageViewerPage({
    super.key,
    required this.items,
    this.index = 0,
  });

  final List<ViewerItem> items;
  final int index;

  static Route<void> route({
    required List<ViewerItem> items,
    int index = 0,
  }) {
    return PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => ImageViewerPage(items: items, index: index),
      transitionsBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
    );
  }

  @override
  State<ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<ImageViewerPage> {
  late final PageController _pc =
      PageController(initialPage: widget.index.clamp(0, widget.items.length - 1));
  late int _cur = widget.index.clamp(0, widget.items.length - 1);

  /// 当前这张是否已被放大。放大时禁掉翻页与下滑关闭，
  /// 否则想拖着看图，结果一拖就翻到下一张。
  bool _zoomed = false;

  /// 下滑关闭的位移。
  double _dragY = 0;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  void _onVerticalDragUpdate(DragUpdateDetails d) {
    if (_zoomed) return;
    setState(() => _dragY += d.delta.dy);
  }

  void _onVerticalDragEnd(DragEndDetails d) {
    if (_zoomed) return;
    if (_dragY > 120) {
      Navigator.of(context).maybePop();
    } else {
      setState(() => _dragY = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.items.length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: _onVerticalDragUpdate,
        onVerticalDragEnd: _onVerticalDragEnd,
        child: Transform.translate(
          offset: Offset(0, _dragY),
          child: Stack(
            children: [
              PageView.builder(
                controller: _pc,
                physics: _zoomed
                    ? const NeverScrollableScrollPhysics()
                    : const PageScrollPhysics(),
                itemCount: total,
                onPageChanged: (i) => setState(() {
                  _cur = i;
                  _zoomed = false;
                }),
                itemBuilder: (_, i) => _page(widget.items[i]),
              ),
              // 顶部：关闭 + 页码。永远可见，避免「不知道该怎么退出」。
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.close,
                              color: Colors.white, size: 22),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        const Spacer(),
                        if (total > 1)
                          Padding(
                            padding: const EdgeInsets.only(right: 14),
                            child: Text(
                              '${_cur + 1}/$total',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(ViewerItem item) {
    return _ZoomableImage(
      item: item,
      onZoomChanged: (z) {
        if (z != _zoomed) setState(() => _zoomed = z);
      },
    );
  }
}

/// 单张图：双击在 1x / 2.5x 之间切换，双指自由缩放。
class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({required this.item, required this.onZoomChanged});

  final ViewerItem item;

  /// 缩放状态回传给父级：放大时要禁掉翻页和下滑关闭。
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> {
  final TransformationController _tc = TransformationController();
  TapDownDetails? _lastTap;

  @override
  void initState() {
    super.initState();
    _tc.addListener(_report);
  }

  @override
  void dispose() {
    _tc.removeListener(_report);
    _tc.dispose();
    super.dispose();
  }

  void _report() => widget.onZoomChanged(_tc.value.getMaxScaleOnAxis() > 1.01);

  void _onDoubleTap() {
    if (_tc.value.getMaxScaleOnAxis() > 1.01) {
      _tc.value = Matrix4.identity();
      return;
    }
    // 以点击位置为中心放大：不然放大后图会跑到屏幕外。
    _zoomAt(_lastTap?.localPosition, 2.5);
  }

  /// 手写矩阵：`Matrix4.scale/translate` 已弃用，
  /// 而 `translateByDouble/scaleByDouble` 的签名随 vector_math 版本变过，
  /// 直接填 entry 最稳。
  void _zoomAt(Offset? pos, double s) {
    final m = Matrix4.identity();
    m.setEntry(0, 0, s);
    m.setEntry(1, 1, s);
    m.setEntry(2, 2, s);
    if (pos != null) {
      m.setEntry(0, 3, -pos.dx * (s - 1));
      m.setEntry(1, 3, -pos.dy * (s - 1));
    }
    _tc.value = m;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (d) => _lastTap = d,
      onDoubleTap: _onDoubleTap,
      child: InteractiveViewer(
        transformationController: _tc,
        minScale: 1,
        maxScale: 4,
        child: Center(child: _image()),
      ),
    );
  }

  Widget _image() {
    final local = widget.item.localPath;
    if (local.isNotEmpty && File(local).existsSync()) {
      return Image.file(
        File(local),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _remote(),
      );
    }
    return _remote();
  }

  Widget _remote() {
    if (widget.item.url.isEmpty) return _broken();
    return Image.network(
      widget.item.url,
      fit: BoxFit.contain,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54),
        );
      },
      errorBuilder: (_, _, _) => _broken(),
    );
  }

  Widget _broken() {
    return const Padding(
      padding: EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: Colors.white38, size: 36),
          SizedBox(height: 8),
          Text('图片加载失败',
              style: TextStyle(color: Colors.white38, fontSize: 13)),
        ],
      ),
    );
  }
}
