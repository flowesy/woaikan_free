import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'cache_tmp_sweeper.dart';

/// 个人主页背景图的磁盘缓存。
///
/// **为什么不复用 [AvatarCache]**：那套是按「一个账号一张图」设计的，
/// 文件名是 `{uid}-{哈希}.bin`，一个账号只能留一张。
/// 背景图和头像是两张不同的图，塞进去会互相顶掉。
///
/// 规则与圈子图标缓存（[CircleAssetCache]）同构，但按 URL 命名：
/// 背景图 URL 里带 UUID，换图必换 URL，哈希天然是版本号。
///
/// - 目录 `files/cover/`（不是 cacheDir：App 退出、系统清缓存都不动）；
/// - 单张上限 3MB，先写 .tmp 再 rename，写一半被杀不会留坏文件；
/// - 最多留 8 张，超了按最后修改时间删旧的——用户可能逛别人的主页，
///   不修剪的话会随访问累积。
///
/// **宽高比 sidecar**：每张图旁边存一个 `{哈希}.ratio`（内容 `宽 高`）。
/// 个人主页要按原图比例决定背景高度，如果等到图片解码才知道比例，
/// 首帧就会先用 16:9 占位、图出来再跳一次高度。存下比例之后
/// 第二帧起就能同步算出正确高度，**零跳动**。
/// 老缓存没有 ratio 文件的，[sync] 会补解一次，补完就有。
class ProfileCoverCache {
  ProfileCoverCache._();

  static final ProfileCoverCache instance = ProfileCoverCache._();

  static const int maxBytes = 3 * 1024 * 1024;

  /// 目录里最多保留几张。8 张最坏 24MB，仍然有界。
  static const int maxFiles = 8;

  static const Duration _timeout = Duration(seconds: 10);

  final http.Client _client = http.Client();

  Directory? _dir;
  final Set<String> _inflight = <String>{};

  /// 启动时建目录，让首帧的 [fileSync] 就能查到。
  Future<void> prepare() async {
    await _dirOf();
  }

  Future<Directory> _dirOf() async {
    final d = _dir;
    if (d != null) return d;
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/cover');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    _dir = dir;
    return dir;
  }

  /// 同步查有没有缓存。只在 build 里调，`existsSync` 是微秒级。
  File? fileSync(String url) {
    final dir = _dir;
    if (dir == null || url.isEmpty) return null;
    try {
      final f = File('${dir.path}/${_hash(url)}.img');
      if (!f.existsSync()) return null;
      final len = f.lengthSync();
      if (len <= 0 || len > maxBytes) return null;
      return f;
    } catch (_) {
      return null;
    }
  }

  /// 同步查宽高比（宽 ÷ 高）。没有缓存、或还没补出比例时返回 null，
  /// 调用方用默认比例兜底即可。
  double? aspectSync(String url) {
    final dir = _dir;
    if (dir == null || url.isEmpty) return null;
    try {
      final f = File('${dir.path}/${_hash(url)}.ratio');
      if (!f.existsSync()) return null;
      final parts = f.readAsStringSync().trim().split(' ');
      if (parts.length != 2) return null;
      final w = double.tryParse(parts[0]);
      final h = double.tryParse(parts[1]);
      if (w == null || h == null || w <= 0 || h <= 0) return null;
      return w / h;
    } catch (_) {
      return null;
    }
  }

  /// 缺就下载，然后把宽高比补齐。
  ///
  /// 图片已有缓存时仍然会走 [_ensureRatio]：老版本的缓存没有 ratio 文件，
  /// 这里顺手补一次，用户不必清缓存。
  Future<void> sync(String url) async {
    if (url.isEmpty) return;
    if (_inflight.contains(url)) return;
    _inflight.add(url);
    try {
      final dir = await _dirOf();
      final dest = File('${dir.path}/${_hash(url)}.img');

      if (!dest.existsSync()) {
        // 顺手清扫过期 .tmp：只有真正进入下载分支才扫（目录最多 8+8 个文件）。
        unawaited(CacheTmpSweeper.sweep(dir));
        final resp = await _client.get(Uri.parse(url)).timeout(_timeout);
        if (resp.statusCode != 200) return;

        // 只挡明确的错误页。用 startsWith('image/') 太严，
        // CDN 偶尔回 octet-stream 的图会被整批丢掉。
        final type = (resp.headers['content-type'] ?? '').toLowerCase();
        if (type.contains('text/html') || type.contains('application/json')) {
          return;
        }

        final data = resp.bodyBytes;
        if (data.isEmpty || data.lengthInBytes > maxBytes) return;

        final tmp = File('${dest.path}.tmp');
        await tmp.writeAsBytes(data, flush: true);
        if (await dest.exists()) await dest.delete();
        await tmp.rename(dest.path);

        _prune();
      }

      await _ensureRatio(dest, url);
    } catch (_) {
      // 下载失败不影响显示：前台那张 Image.network 已经画出来了。
    } finally {
      _inflight.remove(url);
    }
  }

  /// 读图的固有尺寸并落一个 ratio 文件。已经有就直接跳过。
  Future<void> _ensureRatio(File img, String url) async {
    if (aspectSync(url) != null) return;
    try {
      if (!img.existsSync()) return;
      final len = await img.length();
      if (len <= 0 || len > maxBytes) return;

      final bytes = await img.readAsBytes();
      // 只要比例，不需要全尺寸解码：targetWidth 会让引擎直接出缩略图，
      // 省掉一次 3MB 原图的内存峰值（比例在缩放后不变）。
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 256);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (w <= 0 || h <= 0) return;

      final dir = _dir;
      if (dir == null) return;
      final dest = File('${dir.path}/${_hash(url)}.ratio');
      final tmp = File('${dest.path}.tmp');
      await tmp.writeAsString('$w $h', flush: true);
      if (await dest.exists()) await dest.delete();
      await tmp.rename(dest.path);
    } catch (_) {
      // 解不出来只是回到默认比例，不影响显示。
    }
  }

  /// 超过 [maxFiles] 张时按最后修改时间删最旧的。
  ///
  /// 连带删掉同名的 `.ratio`：只删图不删 sidecar 的话，
  /// 下次重新下载同一张图会误以为比例已知，反之也不会出错，但会残留。
  void _prune() {
    try {
      final dir = _dir;
      if (dir == null) return;
      final files = <File>[];
      for (final f in dir.listSync()) {
        if (f is File && f.path.endsWith('.img')) files.add(f);
      }
      if (files.length <= maxFiles) return;
      files.sort((a, b) {
        try {
          return a.lastModifiedSync().compareTo(b.lastModifiedSync());
        } catch (_) {
          return 0;
        }
      });
      for (var i = 0; i < files.length - maxFiles; i++) {
        final img = files[i];
        try {
          img.deleteSync();
        } catch (_) {}
        try {
          final ratio = File('${img.path.substring(0, img.path.length - 4)}.ratio');
          if (ratio.existsSync()) ratio.deleteSync();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// 当前占用字节数，设置页清缓存面板用。
  Future<int> totalBytes() async {
    try {
      final dir = await _dirOf();
      var sum = 0;
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        if (!f.path.endsWith('.img') && !f.path.endsWith('.ratio')) continue;
        try {
          sum += await f.length();
        } catch (_) {}
      }
      return sum;
    } catch (_) {
      return 0;
    }
  }

  /// 用户手动清空。
  Future<void> clear() async {
    try {
      final dir = await _dirOf();
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        try {
          await f.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// FNV1a 32 位。与 ImageDiskCache / CircleAssetCache 同一套算法，
  /// 目录不同互不干扰。
  String _hash(String url) {
    var hash = 2166136261;
    for (final unit in url.codeUnits) {
      hash = ((hash ^ unit) * 16777619) & 0xffffffff;
    }
    return hash.toRadixString(16);
  }
}
