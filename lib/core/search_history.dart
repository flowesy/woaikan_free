import 'package:shared_preferences/shared_preferences.dart';

/// 搜索历史：**只存本地，不上报、不进库**。
///
/// 为什么不建服务端表：
///  1. 搜索历史是「这台手机上的操作痕迹」，换设备本来就该重来；
///  2. 一旦落库就成了可被审计的行为数据，隐私口径要另写一段；
///  3. 需求只是「让我不用重复打字」，本地一个字符串列表完全够。
///
/// 规则：最多 10 条、最新的在最前、重复关键词提到最前而不是新增一条。
class SearchHistory {
  SearchHistory._();

  static const _key = 'search.history';

  /// 上限。10 条正好一屏（不滚动就能看完），再多就变成列表而不是快捷入口。
  static const int maxItems = 10;

  static Future<List<String>> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getStringList(_key) ?? const [];
    return raw.where((e) => e.trim().isNotEmpty).toList(growable: false);
  }

  /// 记一条，返回记完之后的完整列表（页面直接拿来重画，不用再 load 一次）。
  static Future<List<String>> add(String kw) async {
    final word = kw.trim();
    if (word.isEmpty) return load();
    final sp = await SharedPreferences.getInstance();
    final list = (sp.getStringList(_key) ?? <String>[])
        .where((e) => e.trim().isNotEmpty)
        .toList();
    list.remove(word); // 已存在就提到最前，不产生重复项
    list.insert(0, word);
    if (list.length > maxItems) list.removeRange(maxItems, list.length);
    await sp.setStringList(_key, list);
    return list;
  }

  static Future<List<String>> remove(String kw) async {
    final sp = await SharedPreferences.getInstance();
    final list = (sp.getStringList(_key) ?? <String>[])..remove(kw);
    await sp.setStringList(_key, list);
    return list;
  }

  static Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_key);
  }
}
