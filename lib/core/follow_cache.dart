import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../features/article/article_models.dart';
import '../../features/profile/follow_api.dart';

/// 关注相关的本地缓存。
///
/// 存三样东西，都是**按账号分键**（换账号/退出登录不会串数据）：
///   · 关注流第一页（原始 JSON，和首页快照一个思路，只存 20 条）；
///   · 我的关注列表、我的粉丝列表；
///   · 各自的时间戳。
///
/// 刷新口径（用户 2026-11-23 定）：**只有用户主动刷新、或点开列表、或
/// 重新登录时才请求**；冷启动、切 tab、从别的页面返回一律读本地。
class FollowCache {
  FollowCache._();

  static final FollowCache instance = FollowCache._();

  Database? _db;

  /// 测试环境（Dart VM）没有 sqflite 的平台实现，open 会抛。
  /// 这里吞掉并返回 null，上层走「没有缓存」的降级分支。
  Future<Database?> _open() async {
    if (_db != null) return _db;
    try {
      final path = '${await getDatabasesPath()}/follow.db';
      _db = await openDatabase(
        path,
        version: 1,
        onCreate: (d, _) async {
          await d.execute(
            'CREATE TABLE kv (k TEXT PRIMARY KEY, body TEXT NOT NULL, at INTEGER NOT NULL)',
          );
        },
      );
      return _db;
    } catch (_) {
      return null;
    }
  }

  static String _feedKey(int uid) => 'feed:$uid';
  static String _listKey(int uid, bool followers) =>
      'list:${followers ? 'followers' : 'following'}:$uid';

  Future<void> _put(String key, String body) async {
    final db = await _open();
    if (db == null) return;
    try {
      await db.insert(
        'kv',
        {'k': key, 'body': body, 'at': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // 缓存写失败不影响功能
    }
  }

  Future<String?> _get(String key) async {
    final db = await _open();
    if (db == null) return null;
    try {
      final rows = await db.query('kv', where: 'k = ?', whereArgs: [key], limit: 1);
      if (rows.isEmpty) return null;
      return rows.first['body']?.toString();
    } catch (_) {
      return null;
    }
  }

  // ---- 关注流 ----

  /// 只存第一页，存的是服务端原始 JSON，后端加字段不会失配。
  Future<void> writeFeed(int uid, String raw) async {
    if (raw.isEmpty) return;
    await _put(_feedKey(uid), raw);
  }

  Future<List<ArticleItem>?> readFeed(int uid) async {
    final body = await _get(_feedKey(uid));
    if (body == null || body.isEmpty) return null;
    try {
      final map = jsonDecode(body);
      if (map is! Map<String, dynamic>) return null;
      return ArticleFeed.fromJson(map).items;
    } catch (_) {
      return null;
    }
  }

  // ---- 关注 / 粉丝列表 ----

  Future<void> writeList(int uid, bool followers, List<FollowUser> items) async {
    await _put(
      _listKey(uid, followers),
      jsonEncode([for (final u in items) u.toJson()]),
    );
  }

  Future<List<FollowUser>?> readList(int uid, bool followers) async {
    final body = await _get(_listKey(uid, followers));
    if (body == null || body.isEmpty) return null;
    try {
      final list = jsonDecode(body);
      if (list is! List) return null;
      return [
        for (final e in list)
          if (e is Map<String, dynamic>) FollowUser.fromJson(e),
      ];
    } catch (_) {
      return null;
    }
  }

  /// 取关后清掉关注流缓存：否则还能刷到这个人的旧帖。
  ///
  /// 只清流、不清列表——列表页自己会把那一行改成「关注」按钮。
  Future<void> clearFeed(int uid) async {
    final db = await _open();
    if (db == null) return;
    try {
      await db.delete('kv', where: 'k = ?', whereArgs: [_feedKey(uid)]);
    } catch (_) {}
  }

  /// 退出登录 / 换账号：整库清掉，别把上一个账号的数据留给下一个人。
  Future<void> clearAll() async {
    final db = await _open();
    if (db == null) return;
    try {
      await db.delete('kv');
    } catch (_) {}
  }
}
