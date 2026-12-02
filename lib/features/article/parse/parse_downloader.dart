import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../publish/native_video.dart';
import '../publish/publish_media.dart';
import 'parse_models.dart';

/// 把解析出的第三方 URL 下载成**本机临时文件**，变成发布链路认识的媒体。
///
/// 目录固定 `cacheDir/wak_parse/`：
///  - 用完即弃，不进 `files/`（那里是持久缓存，用户手动清才没）；
///  - 不主动清理（需求方 2026-11-16 定的口径），设置页有独立的
///    「清除解析缓存」按钮，只删这个目录，不碰手机里其他文件。
class ParseDownloader {
  ParseDownloader._();

  static const Duration _timeout = Duration(seconds: 30);

  /// 解析缓存目录（懒建，供设置页清理和下载共用）。
  static Future<Directory> dir() async {
    final base = await getTemporaryDirectory();
    final d = Directory('${base.path}/wak_parse');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  /// 清掉解析缓存（设置页按钮调用，只删这个目录里的文件）。
  static Future<int> clear() async {
    try {
      final d = await dir();
      var n = 0;
      for (final f in d.listSync()) {
        if (f is File) {
          await f.delete();
          n++;
        }
      }
      return n;
    } catch (_) {
      return 0;
    }
  }

  /// 当前缓存了多少个文件 / 多少字节。
  static Future<(int, int)> stats() async {
    try {
      final d = await dir();
      var n = 0;
      var bytes = 0;
      for (final f in d.listSync()) {
        if (f is File) {
          n++;
          bytes += await f.length();
        }
      }
      return (n, bytes);
    } catch (_) {
      return (0, 0);
    }
  }

  /// 下载一张图片 → LocalImage（和相册选出来的图是完全一样的类型）。
  static Future<LocalImage?> downloadImage(String url, int index) async {
    final bytes = await _getBytes(url);
    if (bytes == null) return null;

    final size = await _decodeSize(bytes);
    if (size == null) return null;

    final d = await dir();
    final ext = _extFromUrl(url, fallback: 'jpg');
    final f = File(
      '${d.path}/img_${DateTime.now().microsecondsSinceEpoch}_$index.$ext',
    );
    await f.writeAsBytes(bytes, flush: true);

    return LocalImage(
      path: f.path,
      width: size.$1,
      height: size.$2,
      size: bytes.length,
      ext: ext,
    );
  }

  /// 下载一个视频 → 一个 UploadTask 需要的素材。
  ///
  /// 解析视频是本机真实文件，不是 SAF 的 `content://`，所以走 `path`
  /// 分支（`UploadTask.isStreamed` 看 uri 是否为空，天然就对）。
  static Future<ParsedVideoFile?> downloadVideo(String url) async {
    final client = http.Client();
    try {
      final d = await dir();
      final ext = _extFromUrl(url, fallback: 'mp4');
      if (!_videoExts.contains(ext)) {
        throw ParseException('视频格式 .$ext 不支持，只收 mp4 / mov / m4v / mkv');
      }

      final req = await client
          .get(Uri.parse(url))
          .timeout(_timeout);
      if (req.statusCode != 200) return null;
      final bytes = req.bodyBytes;
      if (bytes.isEmpty) return null;
      if (bytes.length > 200 << 20) {
        throw ParseException('视频超过 200MB 上限，没下载');
      }

      final f = File(
        '${d.path}/video_${DateTime.now().microsecondsSinceEpoch}.$ext',
      );
      await f.writeAsBytes(bytes, flush: true);

      // 和相册选的视频一样，读宽高/时长 + 截 0.5 秒封面。
      // 少了这一步，广场的视频卡片没有封面、宽高为 0 会显示成一团黑。
      final probe = await NativeVideo.probe(f.path, outDir: d.path);
      return ParsedVideoFile(
        path: f.path,
        ext: ext,
        size: bytes.length,
        width: probe.width,
        height: probe.height,
        durationMs: probe.durationMs,
        coverPath: probe.coverPath,
        coverWidth: probe.coverWidth,
        coverHeight: probe.coverHeight,
      );
    } on ParseException {
      rethrow;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static const Set<String> _videoExts = {'mp4', 'mov', 'm4v', 'mkv'};

  static Future<Uint8List?> _getBytes(String url) async {
    final client = http.Client();
    try {
      final r = await client.get(Uri.parse(url)).timeout(_timeout);
      if (r.statusCode != 200) return null;
      final b = r.bodyBytes;
      return b.isEmpty ? null : b;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static Future<(int, int)?> _decodeSize(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      return w > 0 && h > 0 ? (w, h) : null;
    } catch (_) {
      return null;
    }
  }

  /// 从 URL 尾部猜扩展名；猜不到用兜底值。
  static String _extFromUrl(String url, {required String fallback}) {
    final q = url.indexOf('?');
    final path = q > 0 ? url.substring(0, q) : url;
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot == path.length - 1) return fallback;
    final ext = path.substring(dot + 1).toLowerCase();
    if (ext.length > 5) return fallback;
    return ext;
  }
}

/// 一个下载好的解析视频。
class ParsedVideoFile {
  const ParsedVideoFile({
    required this.path,
    required this.ext,
    required this.size,
    this.width = 0,
    this.height = 0,
    this.durationMs = 0,
    this.coverPath = '',
    this.coverWidth = 0,
    this.coverHeight = 0,
  });

  final String path;
  final String ext;
  final int size;
  final int width;
  final int height;
  final int durationMs;
  final String coverPath;
  final int coverWidth;
  final int coverHeight;
}
