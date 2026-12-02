import 'dart:io';

import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../core/image_disk_cache.dart';

/// 统一的图片组件：原生网络栈显示 + 磁盘缓存兜底。
///
/// **为什么不用自定义的 DiskImage ImageProvider（2026-11-16 修正）：**
///
/// 那样做等于让每张图都由 Dart 的 `http` 包下载。首页一屏 20 张卡同时 build，
/// 就是 20 路 Dart HTTP 挤在一个 isolate 里，且每次新建 Client，
/// 几十次 DNS + TLS 握手。后果有两个，都在真机上复现了：
///
/// 1. 详情页的 `ArticleApi.detail()` 排不上队 —— 本来秒进，变成转几下；
/// 2. 图片自己也大面积超时 —— 列表显示成一片空白占位。
///
/// 现在显示统一交给 `Image.network`：走 Flutter engine 的原生网络栈，
/// 有连接池、不占 Dart isolate、内存缓存由 Flutter 管。
/// `ImageDiskCache` 退到后台，只做两件事：首屏图静默预热、离线时兜底。
///
/// 传进来的 [url] 应该是**已经拼好缩略参数**的地址，例如
/// `ImageUrl.feed(item.coverUrl)`。
class AppImage extends StatelessWidget {
  const AppImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.radius = 0,
    this.cacheWidth,
    this.placeholderColor = const Color(0xFFF4F4F5),
    this.errorIcon = Icons.broken_image_outlined,
    this.alignment = Alignment.center,
    this.diskCache,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double radius;
  final int? cacheWidth;
  /// 占位底色。用冷灰而**不是**头像那种浅紫（`0xFFEDE9F9`）——
  /// 聊天里图片占位和头像占位撞色时，一瞬间会分不清哪个是头像。
  final Color placeholderColor;

  /// 加载失败时显示的图标。传 null 表示不画（头像用它，
  /// 失败时露出底下的昵称首字，比一个破图图标好看）。
  final IconData? errorIcon;
  final Alignment alignment;

  /// 换一条磁盘缓存通道。
  ///
  /// 默认 null 就是 [ImageDiskCache]（`files/img/`），绝大多数图片走这条。
  /// 小圈子图标与顶部大图传 `CircleAssetCache.instance.cachedFileSync`：
  /// 它们放在独立目录、不参与 LRU，否则用户几周不进广场，
  /// 图标会被首页封面挤掉，回来看到一圈灰块。
  final File? Function(String url)? diskCache;

  @override
  Widget build(BuildContext context) {
    final lookup = diskCache ?? ImageDiskCache.instance.cachedFileSync;
    Widget child;

    if (url.isEmpty) {
      child = _fallback(showIcon: true);
    } else {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final target = cacheWidth ??
          (width != null && width!.isFinite && width! > 0
              ? (width! * dpr).round()
              : null);

      // 磁盘命中就直接用本地文件：零请求、冷启动也有图。
      // 没命中走 Image.network，由原生栈负责下载和内存缓存。
      final cached = lookup(url);
      child = cached != null
          ? _fileImage(cached, target)
          : Image.network(
              url,
              width: width,
              height: height,
              fit: fit,
              alignment: alignment,
              cacheWidth: target,
              gaplessPlayback: true,
              frameBuilder: (context, built, frame, wasSync) {
                if (wasSync || frame != null) return built;
                // 加载中给一个很淡的图标：纯色块在聊天里容易被误认成头像。
                return _fallback(showIcon: true, iconOpacity: 0.35);
              },
              // 没网 / CDN 出错时再查一次磁盘。预热过的图在这里能救回来。
              errorBuilder: (context, error, stack) {
                final fallback = lookup(url);
                if (fallback != null) return _fileImage(fallback, target);
                return _fallback(showIcon: true);
              },
            );
    }

    if (radius > 0) {
      child = ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
    }
    return child;
  }

  Widget _fileImage(File file, int? target) {
    return Image.file(
      file,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      cacheWidth: target,
      gaplessPlayback: true,
      errorBuilder: (context, error, stack) => _fallback(showIcon: true),
    );
  }

  Widget _fallback({required bool showIcon, double iconOpacity = 1}) {
    final icon = errorIcon;
    return Container(
      width: width,
      height: height,
      color: placeholderColor,
      alignment: Alignment.center,
      child: showIcon && icon != null
          ? Opacity(
              opacity: iconOpacity,
              child: Icon(icon, size: 28, color: AppColors.textTertiary),
            )
          : null,
    );
  }
}
