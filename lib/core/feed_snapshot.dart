import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'cache_tmp_sweeper.dart';

/// 首页 / 广场的「最后一屏」快照。
///
/// 只解决两件事：
///   1. 冷启动不用等接口，先把上次的内容铺出来（配合 [ImageDiskCache]，
///      图和字都是本地读，看起来是秒开的）；
///   2. 没网的时候 App 不是空的，还能看到上次刷到的内容。
///
/// **只存第一页，不存多页。** 需求方定的口径是「一屏到三屏就够」，
/// 存多了既没必要也容易过期得太离谱。第一页 20 条大概 40KB。
///
/// 存的是**服务端返回的原始 JSON 串**，不解码重新拼。好处是后端加字段、
/// 改字段名，快照都不会失配；坏处是不能在里面做任何查询，需要时自己
/// `jsonDecode` 再 `ArticleFeed.fromJson`。
class FeedSnapshot {
  FeedSnapshot._();

  static const String home = 'home';
  static const String video = 'video';

  static Future<Directory>? _dirFuture;

  static Future<Directory> _dir() {
    return _dirFuture ??= () async {
      final root = await getApplicationSupportDirectory();
      final d = Directory('${root.path}/feed');
      if (!d.existsSync()) d.createSync(recursive: true);
      return d;
    }();
  }

  static File _fileIn(Directory dir, String key) =>
      File('${dir.path}/${key}_v1.json');

  /// 读快照。没有、读坏了、格式不对，一律返回 null —— 调用方当没缓存处理。
  static Future<FeedSnapshotData?> read(String key) async {
    try {
      final dir = await _dir();
      final f = _fileIn(dir, key);
      if (!f.existsSync()) return null;

      final text = await f.readAsString();
      if (text.isEmpty) return null;

      final map = jsonDecode(text);
      if (map is! Map) return null;

      final body = map['body']?.toString() ?? '';
      if (body.isEmpty) return null;

      final at = (map['at'] as num?)?.toInt() ?? 0;
      return FeedSnapshotData(
        savedAt: DateTime.fromMillisecondsSinceEpoch(at * 1000),
        body: body,
      );
    } catch (_) {
      return null;
    }
  }

  /// 写快照。先写 .tmp 再 rename：写到一半被杀掉也不会留下半个坏文件，
  /// 下次读到的还是上一次完整的快照。
  static Future<void> write(String key, String body) async {
    if (body.isEmpty) return;
    try {
      final dir = await _dir();
      // 顺手清扫过期 .tmp（本目录只有几个 json，扫一遍是微秒级）。
      CacheTmpSweeper.sweep(dir);
      final dest = _fileIn(dir, key);
      final tmp = File('${dest.path}.tmp');

      final payload = jsonEncode({
        'at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'body': body,
      });
      await tmp.writeAsString(payload, flush: true);
      if (await dest.exists()) await dest.delete();
      await tmp.rename(dest.path);
    } catch (_) {
      // 写失败只是下次没有快照，不影响当前这次显示。
    }
  }

  /// 清空全部快照。
  ///
  /// **退出登录必须调。** `visibility='only_me'` 的帖子会出现在作者自己的
  /// 列表里，换号之后如果还留着上一个号的快照，等于把别人的私密内容
  /// 摆到了新用户面前。
  static Future<void> clear() async {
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

  /// 快照占用的字节数（很小，只为了在设置页里算总数）。
  static Future<int> totalBytes() async {
    try {
      final dir = await _dir();
      var sum = 0;
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        try {
          sum += await f.length();
        } catch (_) {}
      }
      return sum;
    } catch (_) {
      return 0;
    }
  }
}

class FeedSnapshotData {
  const FeedSnapshotData({required this.savedAt, required this.body});

  final DateTime savedAt;

  /// 服务端返回的原始 JSON 串。
  final String body;
}
