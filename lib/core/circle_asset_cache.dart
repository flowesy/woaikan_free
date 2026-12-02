import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'cache_tmp_sweeper.dart';

/// 小圈子图标与顶部大图的磁盘缓存。
///
/// **为什么不复用 [ImageDiskCache]（`files/img/`）**：
/// 那一套是 LRU + 200MB / 800 张上限，按「最后访问时间」淘汰。
/// 圈子图标只有十几个，但它的淘汰命运取决于用户有没有进广场 ——
/// 用户几周不点广场，图标就会被首页封面一批批挤掉，回来时那是一圈灰块。
///
/// 这一套的规则完全不同，也因此简单得多：**没有上限、没有 LRU**。
/// 因为它的「正确集合」是已知的 —— 接口返回的那十几个 URL 就是全部。
/// 每次拉到圈子列表调一次 [syncTo]：
///
///   - 缺的下载；
///   - 目录里不在这批 URL 里的，全删。
///
/// 换图标、删圈子、调整排序，下一次拉列表就自动对齐，永远不会留孤儿文件，
/// 也不会因为「量到了」而误删还在用的图。
///
/// 目录同样是 `files/` 而不是 cacheDir：App 退出、系统清缓存都不动它。
/// 清理由设置页「清除缓存」负责（面板里单独一行「圈子图片」）。
class CircleAssetCache {
  CircleAssetCache._();

  static final CircleAssetCache instance = CircleAssetCache._();

  /// 单张上限。图标一般 50–200KB，给到 2MB 已经很宽松；
  /// 主要防的是 CDN 出错返回一张 HTML 错误页被当成图片存下来。
  static const int maxSingleBytes = 2 * 1024 * 1024;

  /// 预热并发。与图片缓存保持一致（3），不给 Dart isolate 添堵。
  static const int maxConcurrent = 3;

  static const Duration _timeout = Duration(seconds: 8);

  /// 单例 Client：十几个文件复用一个连接，别每次握手。
  final http.Client _client = http.Client();

  Future<Directory>? _dirFuture;
  Directory? _dirInstance;

  final Set<String> _inflight = <String>{};

  /// 启动时建目录，让首帧的 [cachedFileSync] 就能查到。
  Future<void> prepare() async {
    await _dir();
  }

  Future<Directory> _dir() {
    return _dirFuture ??= () async {
      final root = await getApplicationSupportDirectory();
      final d = Directory('${root.path}/circle');
      if (!d.existsSync()) d.createSync(recursive: true);
      _dirInstance = d;
      return d;
    }();
  }

  /// 同步查有没有缓存。只在 build 里调一次，`existsSync` 是微秒级。
  File? cachedFileSync(String url) {
    final dir = _dirInstance;
    if (dir == null || url.isEmpty) return null;
    try {
      final f = File('${dir.path}/${_fileName(url)}');
      if (!f.existsSync()) return null;
      final len = f.lengthSync();
      if (len <= 0 || len > maxSingleBytes) return null;
      return f;
    } catch (_) {
      return null;
    }
  }

  /// 把目录对齐到「当前这批 URL」。
  ///
  /// 这是本类唯一需要被业务调用的方法：拿到 `/circle/list` 之后
  /// `unawaited(CircleAssetCache.instance.syncTo(urls))` 即可。
  ///
  /// 顺序是「先删后下」：反过来会先下完十几个、再删掉同数量的孤儿文件，
  /// 白费流量。删的成本是本地 IO，比下载便宜得多。
  Future<void> syncTo(Iterable<String> urls) async {
    final wanted = urls.where((u) => u.isNotEmpty).toSet();
    if (wanted.isEmpty) return;

    // 顺手清扫过期 .tmp（syncTo 是这个缓存唯一的维护入口）。
    unawaited(_dir().then(CacheTmpSweeper.sweep));

    final keep = wanted.map(_fileName).toSet();
    try {
      final dir = await _dir();
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        final name = f.uri.pathSegments.isEmpty ? '' : f.uri.pathSegments.last;
        if (!name.endsWith('.img')) continue;
        if (keep.contains(name)) continue;
        try {
          await f.delete();
        } catch (_) {}
      }
    } catch (_) {
      // 清理失败不影响下载：顶多多占几十 KB。
    }

    // 分批下载，每批最多 3 个。
    final list = wanted.toList();
    for (var i = 0; i < list.length; i += maxConcurrent) {
      final batch = <Future<void>>[];
      for (final url in list.skip(i).take(maxConcurrent)) {
        batch.add(_download(url));
      }
      await Future.wait(batch, eagerError: false);
    }
  }

  /// 只下载缺的那几张，不做清理。适合「已知列表没变，只想补图」的场景。
  Future<void> warm(Iterable<String> urls) async {
    final list = urls.where((u) => u.isNotEmpty).toSet().toList();
    for (var i = 0; i < list.length; i += maxConcurrent) {
      final batch = <Future<void>>[];
      for (final url in list.skip(i).take(maxConcurrent)) {
        batch.add(_download(url));
      }
      await Future.wait(batch, eagerError: false);
    }
  }

  Future<void> _download(String url) async {
    if (cachedFileSync(url) != null) return;
    if (_inflight.contains(url)) return;
    _inflight.add(url);
    try {
      final dir = await _dir();
      final dest = File('${dir.path}/${_fileName(url)}');
      // 再查一次：await 期间可能已经被另一路写好了。
      if (dest.existsSync()) return;

      final resp = await _client.get(Uri.parse(url)).timeout(_timeout);
      if (resp.statusCode != 200) return;

      // 只挡明确的错误页。用 startsWith('image/') 太严，
      // CDN 偶尔回 octet-stream 的图会被整批丢掉（图片缓存踩过这个坑）。
      final type = (resp.headers['content-type'] ?? '').toLowerCase();
      if (type.contains('text/html') || type.contains('application/json')) {
        return;
      }

      final data = resp.bodyBytes;
      if (data.isEmpty || data.lengthInBytes > maxSingleBytes) return;

      // 先写 .tmp 再 rename：写一半被杀不会留下半个坏文件。
      final tmp = File('${dest.path}.tmp');
      await tmp.writeAsBytes(data, flush: true);
      if (await dest.exists()) await dest.delete();
      await tmp.rename(dest.path);
    } catch (_) {
      // 下载失败不影响显示：前台那张 Image.network 已经把它画出来了。
    } finally {
      _inflight.remove(url);
    }
  }

  /// 当前占用字节数。设置页面板显示用。
  Future<int> totalBytes() async {
    try {
      final dir = await _dir();
      var sum = 0;
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        if (!f.path.endsWith('.img')) continue;
        try {
          sum += await f.length();
        } catch (_) {}
      }
      return sum;
    } catch (_) {
      return 0;
    }
  }

  /// 当前缓存了几张。设置页面板显示「17 张」用，
  /// 也方便排查「预热到底有没有写进去」。
  Future<int> count() async {
    try {
      final dir = await _dir();
      var n = 0;
      for (final f in dir.listSync()) {
        if (f is File && f.path.endsWith('.img')) n++;
      }
      return n;
    } catch (_) {
      return 0;
    }
  }

  /// 用户手动清空。清完下次拉列表会重新下载，不会让页面闪 ——
  /// 这正是它和「头像缓存」最大的区别（头像清了进「我的」页会闪）。
  Future<void> clear() async {
    try {
      final dir = await _dir();
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        try {
          await f.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// `{FNV1a 32 位}.img`：短、无斜杠、不暴露完整 URL。
  /// 与 ImageDiskCache 同一套算法，但目录不同，互不干扰。
  String _fileName(String url) {
    var hash = 2166136261;
    for (final unit in url.codeUnits) {
      hash = ((hash ^ unit) * 16777619) & 0xffffffff;
    }
    return '${hash.toRadixString(16)}.img';
  }
}
