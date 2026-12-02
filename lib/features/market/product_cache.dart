import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 公共商城列表快照。
///
/// 只缓存**公共列表**，不缓存详情、我的商品、订单、余额——
/// 后面那些要么会变价变库存，要么涉及钱，读到旧数据比不显示更糟。
/// 用法是「先联网，失败才读快照」，所以断网时能看个大概，联网时不陈旧。
class ProductCache {
  ProductCache._();

  static const Duration ttl = Duration(minutes: 10);

  static Future<Directory> _dir() async {
    final root = await getApplicationSupportDirectory();
    final d = Directory('${root.path}/product_data');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static String _name(String type) =>
      'list_${type.isEmpty ? 'all' : type}.json';

  /// 过期、坏文件、缺文件一律当没有；缓存永远不能阻断列表。
  static Future<Map<String, dynamic>?> readList(String type) async {
    try {
      final f = File('${(await _dir()).path}/${_name(type)}');
      if (!f.existsSync()) return null;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map<String, dynamic>) return null;
      final saved = (j['savedAt'] as num?)?.toInt() ?? 0;
      if (saved <= 0 ||
          DateTime.now().millisecondsSinceEpoch - saved > ttl.inMilliseconds) {
        return null;
      }
      final items = j['items'];
      if (items is! List) return null;
      return {'items': items, 'nextCursor': ''};
    } catch (_) {
      return null;
    }
  }

  static Future<void> writeList(
      String type, Map<String, dynamic>? response) async {
    if (response == null || response['items'] is! List) return;
    try {
      final f = File('${(await _dir()).path}/${_name(type)}');
      await f.writeAsString(jsonEncode({
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'items': response['items'],
      }));
    } catch (_) {
      // 落盘失败不影响这一次请求，下次再写。
    }
  }

  /// 存储空间页「商品资料」用：目录大小由页面自己算，这里只负责清空。
  static Future<void> clear() async {
    try {
      final d = await _dir();
      for (final e in d.listSync(followLinks: false)) {
        if (e is File) await e.delete();
      }
    } catch (_) {}
  }
}
