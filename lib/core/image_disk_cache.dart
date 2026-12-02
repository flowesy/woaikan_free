import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'cache_tmp_sweeper.dart';

/// 列表图片与别人头像的持久磁盘缓存。
///
/// **重要分工（2026-11-16 修正）：这一层只负责「后台预热」和「离线兜底」，
/// 不参与前台图片的显示。**
///
/// 之前把它做成了 `DiskImage extends ImageProvider`，每张图都由 Dart 的
/// `http.get()` 下载。一屏 20 张卡同时 build，就是 20 路 Dart HTTP 请求
/// 挤在同一个 isolate 里，还每次都新建 Client（20 次 DNS + TLS 握手）。
/// 结果是：详情页的 `ArticleApi.detail()` 排不上队，本来秒进变成转几下；
/// 图片自己也大面积超时，显示成空白。
///
/// 现在显示统一走 `Image.network`（Flutter engine 的原生网络栈，有连接池、
/// 不占 Dart isolate），磁盘改为**后台静默预热**：首屏图在后台慢慢存，
/// 下次进来或断网时再用。
///
/// 目录放 `files/img/` 而不是 cacheDir：
/// **App 退出不清、系统清缓存不清，只有用户手动点「清除缓存」才清。**
class ImageDiskCache {
  ImageDiskCache._(this.folder, {this.maxSingleBytes = _defaultMaxSingle});

  /// 帖子图片、横幅、正文图（`files/img/`）。
  static final ImageDiskCache instance = ImageDiskCache._('img');

  /// 私信/客服图片（`files/chat_img/`）。
  ///
  /// 单独一个目录的唯一理由是**清理**：存储空间页要能只清聊天图片，
  /// 不把首页横幅一起干掉。两者共用同一套预热、LRU 与裁剪逻辑，只是目录不同。
  ///
  /// 单张上限比别处宽（12MB）：聊天图是用户随手拍的原始照片，
  /// 发出去时 0 压缩，8MB 那条线会把一部分图直接挡在缓存外——
  /// 表现就是「同一张图每次进来都重新下载」。
  static final ImageDiskCache chat =
      ImageDiskCache._('chat_img', maxSingleBytes: 12 * 1024 * 1024);

  /// 商品图（`files/product/`）。
  ///
  /// 和帖子图分开：商城是低频入口，商品图几周才看一次，
  /// 塞进 `files/img/` 会被首页封面按 LRU 挤掉；存储空间页也能单独清。
  static final ImageDiskCache products = ImageDiskCache._('product');

  /// 目录名（相对 App 私有目录下的 files/）。
  final String folder;

  /// 总量上限。到了就按最后访问时间删最旧的。
  static const int maxTotalBytes = 200 * 1024 * 1024;

  /// 文件数上限。防止一堆 1KB 的小图标把总量撑不满却把目录撑爆。
  static const int maxFiles = 800;

  /// 单张上限的默认值。CDN 出错可能返回一张 HTML 错误页，
  /// 十几字节也一样要挡；上限则是防一张巨图把整块预算吃掉。
  static const int _defaultMaxSingle = 8 * 1024 * 1024;

  /// 本通道的单张上限。聊天图片单独放宽，见 [chat]。
  final int maxSingleBytes;

  /// 后台预热的最大并发。20 路并发正是上一版变慢的原因，这里锁死 3。
  static const int maxConcurrent = 3;

  /// 预热超时。不跟前台显示抢时间，失败就跳过，下次再试。
  static const Duration _timeout = Duration(seconds: 8);

  /// 单例 Client：复用连接，别每次请求都新建（那是 20 次握手的来源）。
  final http.Client _client = http.Client();

  /// 每写 N 个文件才扫一次目录。
  static const int _pruneEvery = 12;

  Future<Directory>? _dirFuture;

  /// `_dir()` 完成后的同步引用，给 [cachedFileSync] 在 build 里用。
  /// Future 本身没有可靠的同步取结果方法（resultOrNull 不是公开 API），
  /// 所以建好目录时顺手存一份。
  Directory? _dirInstance;

  final Set<String> _inflight = <String>{};
  int _writesSincePrune = 0;
  bool _pruning = false;

  /// 启动时建目录，让首帧的 `cachedFileSync` 就能查到磁盘缓存。
  ///
  /// 不 await 的话，离线冷启动第一帧会误判「没缓存」→ 走 Image.network →
  /// 断网失败 → 显示占位，明明盘上有图却出不来。
  Future<void> prepare() async {
    await _dir();
  }

  Future<Directory> _dir() {
    return _dirFuture ??= () async {
      final root = await getApplicationSupportDirectory();
      final d = Directory('${root.path}/$folder');
      if (!d.existsSync()) d.createSync(recursive: true);
      _dirInstance = d;
      return d;
    }();
  }

  /// 同步查一张图有没有缓存。**只在 build 里调用一次**，existsSync 是微秒级。
  ///
  /// 返回 null 表示没缓存，调用方走 Image.network；离线时 network 失败，
  /// errorBuilder 会再调一次这里兜底。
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

  /// 后台预热一批图。
  ///
  /// 分批、每批最多 3 个、同一个 URL 不重复下。整个方法是 fire-and-forget：
  /// 调用方 `unawaited(...)`，绝不能让界面等它。
  Future<void> warm(Iterable<String> urls) async {
    final list = urls.where((u) => u.isNotEmpty).toSet().toList();
    if (list.isEmpty) return;
    for (var i = 0; i < list.length; i += maxConcurrent) {
      final batch = <Future<void>>[];
      for (final url in list.skip(i).take(maxConcurrent)) {
        batch.add(_warmOne(url));
      }
      await Future.wait(batch, eagerError: false);
    }
  }

  Future<void> _warmOne(String url) async {
    if (cachedFileSync(url) != null) return;
    if (_inflight.contains(url)) return;
    _inflight.add(url);
    try {
      final dir = await _dir();
      final dest = File('${dir.path}/${_fileName(url)}');
      // 再查一次：await 期间可能已经被另一个入口写好了。
      if (dest.existsSync()) return;

      final resp = await _client.get(Uri.parse(url)).timeout(_timeout);
      if (resp.statusCode != 200) return;

      // 只挡明确的错误页。之前用 `startsWith('image/')` 太严，
      // CDN 偶尔回 octet-stream 的图就被整批丢掉。
      final type = (resp.headers['content-type'] ?? '').toLowerCase();
      if (type.contains('text/html') || type.contains('application/json')) {
        return;
      }

      final data = resp.bodyBytes;
      if (data.isEmpty || data.lengthInBytes > maxSingleBytes) return;

      // 先写 .tmp 再 rename：写一半被杀掉不会留下半个坏文件。
      final tmp = File('${dest.path}.tmp');
      await tmp.writeAsBytes(data, flush: true);
      if (await dest.exists()) await dest.delete();
      await tmp.rename(dest.path);
      _afterWrite();
    } catch (_) {
      // 预热失败不影响显示：前台那张 Image.network 已经把它画出来了。
    } finally {
      _inflight.remove(url);
    }
  }

  /// 主动作废一张图（点别人头像时用）。删了下次会重新下。
  Future<void> invalidate(String url) async {
    if (url.isEmpty) return;
    try {
      final dir = await _dir();
      final f = File('${dir.path}/${_fileName(url)}');
      if (f.existsSync()) await f.delete();
    } catch (_) {}
  }

  /// 精确删掉一批图。首页刷新后清掉「上一版有、这一版没有」的封面。
  ///
  /// 只传封面地址，不要传头像 —— 同一个作者的头像可能同时在首页和广场，
  /// 按首页差异删会误删广场那张。
  Future<void> dropUrls(Iterable<String> urls) async {
    try {
      final dir = await _dir();
      for (final url in urls) {
        if (url.isEmpty) continue;
        final f = File('${dir.path}/${_fileName(url)}');
        if (f.existsSync()) await f.delete();
      }
    } catch (_) {}
  }

  /// 当前占用字节数。设置页显示「已占用 xx MB」用。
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

  /// 当前缓存了多少张图。设置页显示「28 张 / 3.4 MB」用，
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

  /// 用户手动清缓存。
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

  void _afterWrite() {
    _writesSincePrune++;
    if (_writesSincePrune < _pruneEvery) return;
    _writesSincePrune = 0;
    unawaited(prune());
  }

  /// 超量淘汰。按最后修改时间从旧到新删，直到回到阈值以内。
  Future<void> prune() async {
    if (_pruning) return;
    _pruning = true;
    try {
      final dir = await _dir();
      // 顺手清扫过期 .tmp（img / chat_img / product 三个实例共用这段实现）。
      unawaited(CacheTmpSweeper.sweep(dir));
      final files = <File>[];
      var total = 0;
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        if (!f.path.endsWith('.img')) continue;
        files.add(f);
        try {
          total += await f.length();
        } catch (_) {}
      }
      if (files.length <= maxFiles && total <= maxTotalBytes) return;

      final stats = <MapEntry<File, DateTime>>[];
      for (final f in files) {
        try {
          stats.add(MapEntry(f, await f.lastModified()));
        } catch (_) {}
      }
      stats.sort((a, b) => a.value.compareTo(b.value));

      var count = files.length;
      for (final e in stats) {
        if (count <= maxFiles && total <= maxTotalBytes) break;
        try {
          final len = await e.key.length();
          await e.key.delete();
          total -= len;
          count--;
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      _pruning = false;
    }
  }

  /// `{FNV1a 32 位}.img`：短、无斜杠、不暴露完整 URL。
  String _fileName(String url) {
    var hash = 2166136261;
    for (final unit in url.codeUnits) {
      hash = ((hash ^ unit) * 16777619) & 0xffffffff;
    }
    return '${hash.toRadixString(16)}.img';
  }
}
