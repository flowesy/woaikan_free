import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/album_media.dart';
import '../../picker/album_picker.dart';
import 'native_video.dart';

/// 一张已经落地成文件的本地图片。
///
/// 为什么不直接把 bytes 传给上传队列：一条图文最多 9 张、单张 20MB，
/// 全放内存就是 180MB，中低端机直接 OOM。落成临时文件后用流式 PUT，
/// 内存里始终只有一块缓冲区。
class LocalImage {
  const LocalImage({
    required this.path,
    required this.width,
    required this.height,
    required this.size,
    required this.ext,
  });

  final String path;
  final int width;
  final int height;
  final int size;
  final String ext;

  double get aspectRatio => height > 0 ? width / height : 1;
}

/// 一段本地视频。
///
/// 注意这里**没有文件路径**：视频从系统文件选择器（SAF）拿到的是一个
/// `content://` uri，文件本体还在用户原来的目录里。截封面、读元数据、
/// 上传都直接对这个 uri 做，全程不复制 —— 一个 200MB 的视频如果先复制
/// 进 cache，手机上就白白占掉 400MB，传完还得记得删。
class LocalVideo {
  const LocalVideo({
    required this.uri,
    this.localPath = '',
    required this.name,
    required this.width,
    required this.height,
    required this.durationMs,
    required this.size,
    required this.ext,
    required this.coverPath,
    required this.coverWidth,
    required this.coverHeight,
  });

  /// content:// 地址。上传时交给原生通道，不用先落盘。
  ///
  /// 解析下载的视频没有 SAF uri，这里为空，改用 [localPath] 走 Dart 流式 PUT。
  final String uri;

  /// 解析下载的视频的本机路径。相册选的视频为空。
  /// 和 uri 二选一：uri 优先（原生流），否则用 localPath（Dart 流）。
  final String localPath;
  final String name;
  final int width;
  final int height;
  final int durationMs;
  final int size;
  final String ext;

  /// 封面文件路径。截帧失败时为空串，发布时封面留空即可。
  final String coverPath;
  final int coverWidth;
  final int coverHeight;

  double get aspectRatio => height > 0 ? width / height : 1;
}

/// 选图、选视频、截封面、读元数据。
///
/// 图片全部在客户端落成临时文件（上传要用流式 PUT）；
/// 视频一个字节都不落盘，见 [LocalVideo] 的注释。
class PublishMedia {
  PublishMedia._();

  /// 最多 9 张：需求方定的图文上限，界面上也按 9 宫格摆。
  static const int maxImages = 9;

  /// 选一张正文图片：原图直传，不进裁剪页（裁剪只给头像用）。
  static Future<LocalImage?> pickImage(BuildContext context) async {
    final picked = await AlbumPicker.pickImage(context);
    if (picked == null) return null;
    return materialize(picked);
  }

  /// 多选：一次最多 [maxCount] 张，走和头像同一个自建相册页。
  ///
  /// 一张一张地读、写、丢引用，**不是**先全部读进内存再处理。
  /// 9 张 20MB 的原图同时存在内存里，中低端机直接闪退。
  static Future<List<LocalImage>> pickImages(
    BuildContext context, {
    int maxCount = maxImages,
  }) async {
    final sources = await AlbumPicker.pickImages(context, maxCount: maxCount);
    if (sources.isEmpty) return const [];

    final out = <LocalImage>[];
    for (final source in sources) {
      final picked = await source.read();
      if (picked == null) continue;
      final img = await materialize(picked);
      if (img != null) out.add(img);
    }
    return out;
  }

  /// 把内存字节落成临时文件，并解析出宽高。
  ///
  /// 宽高必须在上传前拿到：瀑布流要用它算卡片高度，
  /// 等图片加载完再量会让整列在滚动中跳动。
  static Future<LocalImage?> materialize(PickedImage picked) async {
    final size = await _decodeSize(picked.bytes);
    if (size == null) return null;

    final dir = await getTemporaryDirectory();
    final f = File(
      '${dir.path}/wak_${DateTime.now().microsecondsSinceEpoch}.${picked.ext}',
    );
    await f.writeAsBytes(picked.bytes, flush: false);

    return LocalImage(
      path: f.path,
      width: size.$1,
      height: size.$2,
      size: picked.size,
      ext: picked.ext,
    );
  }

  /// 只解码图片头部拿宽高，不做整图渲染。
  static Future<(int, int)?> _decodeSize(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (w <= 0 || h <= 0) return null;
      return (w, h);
    } catch (_) {
      return null;
    }
  }

  /// 选一段视频。
  ///
  /// **2026-11-18 改**：不再走系统文件选择器，改为和图片一样走相册页
  /// （`AlbumPicker.pickVideo`）—— 需求方要求发布视频也必须拿到相册权限，
  /// 不允许出现「不弹权限也能选」的路径。
  ///
  /// 拿到的是 MediaStore 的 `content://`，和以前 SAF 给的是同一种地址，
  /// 原生上传通道不用改。
  ///
  /// 上限在服务端也校验，这里只是提前挡一下，
  /// 避免用户传了 300MB 才被拒。
  static Future<LocalVideo?> pickVideo(
    BuildContext context, {
    int maxBytes = 200 << 20,
  }) async {
    final picked = await AlbumPicker.pickVideo(context);
    if (picked == null) return null;

    // 扩展名必须原样校验，不能「猜一个最像的」：
    // 把 .avi 当成 mp4 传上去，服务端会存成一个谁都放不出来的帖子。
    final ext = _extOfName(picked.name);
    if (ext.isEmpty) {
      throw const FormatException('认不出这个文件是什么格式，请换一个视频');
    }
    if (!NativeVideo.supportedExt.contains(ext)) {
      throw FormatException('不支持 .$ext，只收 mp4 / mov / m4v / mkv');
    }

    // 读元数据 + 截封面：一次 MediaMetadataRetriever 全拿到，
    // 不为三个数字起一整套视频解码器。
    // 文件大小也由同一次原生调用给出（相册的视频没有路径可 length）。
    final dir = await getTemporaryDirectory();
    final probe = await NativeVideo.probe(picked.uri, outDir: dir.path);

    // size == 0 表示原生也问不到（个别机型/云盘占位文件），
    // 这时不拦：服务端还有一道上限，拦在这里会让用户完全没法发。
    if (probe.size > 0 && probe.size > maxBytes) {
      throw FormatException(
        '视频 ${(probe.size / (1 << 20)).toStringAsFixed(0)}MB，超过 200MB 上限',
      );
    }

    return LocalVideo(
      uri: picked.uri,
      localPath: '',
      name: picked.name,
      width: probe.width,
      height: probe.height,
      durationMs: probe.durationMs,
      size: probe.size,
      ext: ext,
      coverPath: probe.coverPath,
      coverWidth: probe.coverWidth,
      coverHeight: probe.coverHeight,
    );
  }

  /// 从文件名取扩展名（小写、不带点），取不到返回空串。
  ///
  /// 不用 `AlbumMedia.extOf`：那个是给图片用的白名单版本，
  /// 遇到 `.mp4` 会直接归成 `jpg`。
  static String _extOfName(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  /// 从另一张图里挑封面（用户不想用自动截的那张时）。
  static Future<LocalImage?> pickCover(BuildContext context) async {
    return pickImage(context);
  }
}
