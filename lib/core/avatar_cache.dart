import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'cache_tmp_sweeper.dart';
import 'image_url.dart';

/// 自己头像的三层缓存（按 MT 的《头像缓存策略》落地）。
///
/// 三层各管一件事，缺一层就会闪：
///   磁盘文件 → 平时零请求、离线可用、冷启动不下载
///   内存字节 → 同步可得，首帧就有图
///   同一 Uint8List 实例 → MemoryImage 相等性命中 imageCache，换图不空一帧
///
/// 需求方定的失效口径：**只有换头像 / 修改资料 / 每次新登录**才重新取链接。
/// 其余任何时候 warm() 都走短路，不联网。
/// 「重新取链接」不等于「重新下载」：URL 没变就复用磁盘文件。
///
/// 放 core/：不画界面，是基础设施能力；UI 在 widgets/user_avatar.dart。
class AvatarCache extends ChangeNotifier {
  AvatarCache._();

  static final AvatarCache instance = AvatarCache._();

  /// CDN 出错可能返回一张 HTML 错误页；单个文件上限兜异常。
  static const int _maxBytes = 3 * 1024 * 1024;

  /// 最多保留几个账号的头像。
  ///
  /// 只按「账号数」限制，不再单独设目录字节上限：
  /// 单张已经卡在 3MB，3 个账号最坏就是 9MB，天然有界。
  /// 两条规则同时存在会互相打架（3×3MB 必然先撞上 8MB 那条），
  /// 结果就是「保留 3 个账号」变成空话。一条规则反而说得清。
  static const int _maxAccounts = 3;

  Directory? _dir;
  int? _uid;
  String? _url;
  Uint8List? _bytes;
  bool _busy = false;

  /// 正在下载时又来了新的 URL，记在这里，等当前这次结束后补跑。
  ///
  /// 之前是 `if (_busy) return;` 直接丢弃 —— 于是「刚换完头像 / QQ 登录后
  /// 紧接着刷新资料」这类连续两次 warm 的场景，第二次被吞掉，
  /// 界面会一直停在旧头像，直到用户切一次页面重新触发 warm。
  /// 这正是「我的页先显示 QQ 头像、切个页面回来又变成自己头像」的根因。
  String? _pending;

  /// 渲染用的字节。只在真的换图时才替换实例。
  Uint8List? get bytes => _bytes;

  /// 启动第一步：定目录。overrideDir 只给单元测试用，生产不传。
  Future<void> prepare({Directory? overrideDir}) async {
    _dir =
        overrideDir ??
        Directory('${(await getApplicationSupportDirectory()).path}/avatar');
    if (!_dir!.existsSync()) _dir!.createSync(recursive: true);
  }

  /// 绑定当前用户。文件名带 uid，多账号不会串号。
  void bind(int? uid) => _uid = uid;

  /// 启动时同步读盘，在首帧之前完成。读不到就什么也不做，交给 warm。
  Future<void> loadFromDisk(String url) async {
    if (_dir == null || _uid == null || url.isEmpty) return;
    final f = File('${_dir!.path}/${_fileName(url)}');
    if (!f.existsSync()) return;
    try {
      final data = f.readAsBytesSync();
      if (data.isNotEmpty && data.lengthInBytes <= _maxBytes) {
        _url = url;
        _bytes = data;
        _notify();
      }
    } catch (_) {
      // 坏文件不阻断启动，warm 会重新下
    }
  }

  /// 海报合成用：按 URL 读磁盘上的字节，**不联网**。
  ///
  /// 自己的头像存在这里（`files/avatar/`，文件名带 uid），
  /// 而海报以前只查 `files/img/`（别人的头像走的通道）。
  /// 结果就是「第一次点生成海报，头像是昵称首字」——除非你先在某个
  /// 用 AvatarImage 的页面上看过自己。补这个方法把两条通道接上。
  Future<Uint8List?> bytesFor(String url) async {
    if (_dir == null || _uid == null || url.isEmpty) return null;
    final f = File('${_dir!.path}/${_fileName(url)}');
    if (!f.existsSync()) return null;
    try {
      final data = await f.readAsBytes();
      if (data.isEmpty || data.lengthInBytes > _maxBytes) return null;
      return data;
    } catch (_) {
      return null;
    }
  }

  /// 核对 URL 并按需更新。
  ///
  /// URL 没变且内存里有字节 → 立即返回，**零请求**。这是「其它时候都走缓存」的保证。
  /// URL 变了（换头像 / 改资料 / 新登录后 profile 回来）才可能联网。
  Future<void> warm(String url) async {
    if (_dir == null || _uid == null) return;
    if (_busy) {
      // 不丢请求，排队等这一轮结束。
      _pending = url;
      return;
    }
    if (url.isEmpty) {
      clearMemory();
      return;
    }
    if (url == _url && _bytes != null) return;

    _busy = true;
    try {
      final dest = File('${_dir!.path}/${_fileName(url)}');
      if (dest.existsSync()) {
        try {
          final data = dest.readAsBytesSync();
          if (data.isNotEmpty && data.lengthInBytes <= _maxBytes) {
            _url = url;
            _bytes = data;
            _notify();
            return;
          }
        } catch (_) {}
      }
      await _download(url, dest);
    } catch (_) {
      // 下载失败保留内存里的旧字节：宁可晚点更新，也不退化成默认首字
    } finally {
      _busy = false;
      final next = _pending;
      _pending = null;
      // 排队那个和已经生效的一样就不用再跑一遍。
      if (next != null && next != _url) unawaited(warm(next));
    }
  }

  Future<void> _download(String url, File dest) async {
    // 顺手清扫过期 .tmp（目录只有 1–3 个文件，代价可忽略）。
    unawaited(CacheTmpSweeper.sweep(_dir!));
    final resp = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) return;
    final type = resp.headers['content-type'] ?? '';
    if (!type.startsWith('image/')) return;
    var data = resp.bodyBytes;

    // 2026-11-28：原图超过单张上限时，不再静默放弃（旧实现直接 return，
    // 后果是大头原图的用户永远显示首字、且每次 warm 都完整重下一遍），
    // 改下 320 宽的缩略档（`ImageUrl.avatarMe`，webp，几十 KB）。
    //
    // 注意缩略**仍写进 dest**——文件名按原图 URL 的哈希算。这样：
    //   · 下次 warm(原始 URL) 磁盘命中，直接短路，不再重复下载；
    //   · 海报的 `bytesFor(原始 URL)` 也能读到（320 够海报头像尺寸）。
    // 内容与文件名解耦是刻意的：这个目录只服务「我的头像的显示」，
    // 没有任何地方需要从它拿原图字节。
    if (data.lengthInBytes > _maxBytes) {
      final small = await http
          .get(Uri.parse(ImageUrl.avatarMe(url)))
          .timeout(const Duration(seconds: 10));
      if (small.statusCode != 200) return;
      final smallType = small.headers['content-type'] ?? '';
      if (!smallType.startsWith('image/')) return;
      final smallData = small.bodyBytes;
      if (smallData.isEmpty || smallData.lengthInBytes > _maxBytes) return;
      data = smallData;
    }
    if (data.isEmpty) return;

    // 先写 .tmp 再 rename：写一半被打断不会留下半个坏文件。
    final tmp = File('${dest.path}.tmp');
    await tmp.writeAsBytes(data, flush: true);
    if (await dest.exists()) await dest.delete();
    await tmp.rename(dest.path);

    _deleteOldExcept(dest.path);
    _pruneAccounts();
    _url = url;
    _bytes = data; // 只在真的换图时替换实例
    _notify();
  }

  void _deleteOldExcept(String keepPath) {
    try {
      for (final f in _dir!.listSync()) {
        if (f is! File) continue;
        if (f.path == keepPath) continue;
        if (!f.path.endsWith('.bin')) continue;
        if (!f.path.contains('/$_uid-') && !f.path.contains('\\$_uid-')) {
          continue;
        }
        f.deleteSync();
      }
    } catch (_) {}
  }

  /// 账号数修剪：按文件修改时间，只留最近 [_maxAccounts] 个 uid 的头像。
  ///
  /// [_deleteOldExcept] 只处理「同一个 uid 的旧头像」，换账号会各留一份、
  /// 一直累积（测试机切几个号就是几个文件）。这个方法补上那个缺口。
  ///
  /// 为什么用「最近修改」而不是「最近登录」：没有登录时间表，
  /// 而头像文件的 mtime 恰好就是那次登录/换头像的时间，语义等价且零成本。
  void _pruneAccounts() {
    try {
      final byUid = <String, List<File>>{};
      final latest = <String, DateTime>{};
      for (final f in _dir!.listSync()) {
        if (f is! File) continue;
        if (!f.path.endsWith('.bin')) continue;
        final name = f.uri.pathSegments.isEmpty ? '' : f.uri.pathSegments.last;
        final dash = name.indexOf('-');
        if (dash <= 0) continue;
        final uid = name.substring(0, dash);

        DateTime mtime;
        try {
          mtime = f.lastModifiedSync();
        } catch (_) {
          continue;
        }
        byUid.putIfAbsent(uid, () => <File>[]).add(f);
        final prev = latest[uid];
        if (prev == null || mtime.isAfter(prev)) latest[uid] = mtime;
      }

      if (byUid.length <= _maxAccounts) return;

      final order = latest.keys.toList()
        ..sort((a, b) => latest[b]!.compareTo(latest[a]!));
      final keep = order.take(_maxAccounts).toSet();

      for (final e in byUid.entries) {
        if (keep.contains(e.key)) continue;
        for (final f in e.value) {
          try {
            f.deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {
      // 修剪失败不影响这次换头像，下次写盘还会再试。
    }
  }

  /// 退出登录只清内存，磁盘按 uid 保留 —— 重新登录还省一次下载。
  void clearMemory() {
    _bytes = null;
    _url = null;
    // 排队的那个是上一个账号的，必须一起丢掉。
    _pending = null;
    _notify();
  }

  void _notify() {
    // warm 命中磁盘时是同步返回的，可能落在 build 期间；
    // 延后一个微任务，避免「build 期间 setState」断言。
    scheduleMicrotask(notifyListeners);
  }

  /// {uid}-{FNV1a 32 位哈希}.bin：短、无斜杠、不暴露完整 URL。
  /// URL 里带 UUID，换头像必变，所以哈希天生就是版本号。
  String _fileName(String url) {
    var hash = 2166136261;
    for (final unit in url.codeUnits) {
      hash = ((hash ^ unit) * 16777619) & 0xffffffff;
    }
    return '${_uid ?? 0}-${hash.toRadixString(16)}.bin';
  }
}
