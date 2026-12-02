import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'chat_models.dart';

/// 聊天的本地库（`databases/chat.db`）。
///
/// 作用三件：
/// 1. 进页面先读本地，秒开，不等网络
/// 2. 断网也能看历史
/// 3. 待发队列——`local_state = 'sending'` 的消息在 App 重启后还在，重连后自动补发
///
/// 换账号的处理：库里存 `meta.owner_uid`，不一致就清空所有表。
/// 不删文件只清表，避免某些机型上文件句柄没释放导致删不掉、重建失败。
class ChatDb {
  ChatDb._();
  static final ChatDb instance = ChatDb._();

  /// 每个会话本地保留的条数。不设上限的话重度用户几个月后本地库几十 MB，
  /// 而且那些老消息永远不会再被看到。
  static const int keepPerConv = 200;

  Database? _db;
  int? _owner;

  bool get ready => _db != null;

  /// 取库文件路径。测试环境（Dart VM）没有 sqflite 的平台实现，会抛异常，
  /// 这里吞掉返回空串，让上层走「没有本地缓存」的降级分支。
  Future<String> _path() async {
    try {
      return p.join(await getDatabasesPath(), 'chat.db');
    } catch (_) {
      return '';
    }
  }

  Future<void> open(int uid) async {
    if (_db != null && _owner == uid) return;
    await close();

    try {
      final path = await _path();
      final db = await openDatabase(
        path,
        version: 1,
        onCreate: (d, _) async {
          await d.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)');
          await d.execute('''
CREATE TABLE conversations (
  id INTEGER PRIMARY KEY,
  peer_id INTEGER NOT NULL DEFAULT 0,
  peer_nickname TEXT NOT NULL DEFAULT '',
  peer_avatar TEXT NOT NULL DEFAULT '',
  last_msg_id INTEGER NOT NULL DEFAULT 0,
  preview TEXT NOT NULL DEFAULT '',
  last_msg_at TEXT NOT NULL DEFAULT '',
  unread INTEGER NOT NULL DEFAULT 0
)''');
          await d.execute('''
CREATE TABLE messages (
  id INTEGER PRIMARY KEY,
  conversation_id INTEGER NOT NULL,
  sender_id INTEGER NOT NULL DEFAULT 0,
  msg_type TEXT NOT NULL DEFAULT 'text',
  content TEXT NOT NULL DEFAULT '',
  url TEXT NOT NULL DEFAULT '',
  width INTEGER NOT NULL DEFAULT 0,
  height INTEGER NOT NULL DEFAULT 0,
  client_msg_id TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'normal',
  created_at TEXT NOT NULL DEFAULT '',
  local_state TEXT NOT NULL DEFAULT 'sent',
  local_path TEXT NOT NULL DEFAULT ''
)''');
          await d.execute('CREATE INDEX idx_msg_conv ON messages (conversation_id, id)');
        },
      );

      final owner = await _readOwner(db);
      if (owner != 0 && owner != uid) {
        await _wipe(db);
      }
      await db.insert('meta', {'key': 'owner_uid', 'value': '$uid'},
          conflictAlgorithm: ConflictAlgorithm.replace);

      _db = db;
      _owner = uid;
    } catch (e) {
      // 降级：没有本地库时聊天照常能用，只是每次进页面都走网络。
      // 测试环境必然会走到这里（Dart VM 没有 sqflite 的 platform 实现）。
      debugPrint('[chat] 本地库不可用，降级为纯网络模式: $e');
      _db = null;
      _owner = null;
    }
  }

  Future<int> _readOwner(Database db) async {
    try {
      final rows = await db.query('meta', where: 'key = ?', whereArgs: ['owner_uid']);
      if (rows.isEmpty) return 0;
      return int.tryParse(rows.first['value']?.toString() ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _wipe(Database db) async {
    for (final t in ['conversations', 'messages', 'meta']) {
      try {
        await db.delete(t);
      } catch (_) {}
    }
  }

  Future<void> close() async {
    try {
      await _db?.close();
    } catch (_) {}
    _db = null;
    _owner = null;
  }

  /// 清理聊天缓存时调用：关库、删文件，下次进来自动重建。
  Future<void> clearAll() async {
    final path = await _path();
    await close();
    for (final suffix in ['', '-wal', '-shm']) {
      final f = File('$path$suffix');
      try {
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
  }

  /// 本地库占用的字节数，给存储空间页显示。
  Future<int> sizeBytes() async {
    final path = await _path();
    var total = 0;
    for (final suffix in ['', '-wal', '-shm']) {
      final f = File('$path$suffix');
      try {
        if (f.existsSync()) total += await f.length();
      } catch (_) {}
    }
    return total;
  }

  // ---------- 会话 ----------

  Future<void> saveConversations(List<ChatConversation> list) async {
    final db = _db;
    if (db == null) return;
    final batch = db.batch();
    for (final c in list) {
      batch.insert('conversations', c.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> replaceConversations(List<ChatConversation> list) async {
    final db = _db;
    if (db == null) return;
    final batch = db.batch();
    batch.delete('conversations');
    for (final c in list) {
      batch.insert('conversations', c.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<List<ChatConversation>> loadConversations({int limit = 50}) async {
    final db = _db;
    if (db == null) return const [];
    try {
      final rows = await db.query('conversations',
          orderBy: 'last_msg_id DESC', limit: limit);
      return rows.map(ChatConversation.fromRow).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> removeConversation(int id) async {
    final db = _db;
    if (db == null) return;
    await db.delete('conversations', where: 'id = ?', whereArgs: [id]);
    await db.delete('messages', where: 'conversation_id = ?', whereArgs: [id]);
  }

  // ---------- 消息 ----------

  /// 写入消息。**不覆盖 local_path**：服务端回来的消息没有本地路径，
  /// 整行 replace 会把自己发的图片路径冲掉，导致本地图重新下载。
  static const String _upsert = '''
INSERT INTO messages (id, conversation_id, sender_id, msg_type, content, url, width, height,
  client_msg_id, status, created_at, local_state, local_path)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(id) DO UPDATE SET
  content = excluded.content,
  url = excluded.url,
  status = excluded.status,
  local_state = excluded.local_state
''';

  Future<void> upsertMessage(ChatMessage m) async {
    final db = _db;
    if (db == null) return;
    await db.rawInsert(_upsert, [
      m.id, m.conversationId, m.senderId, m.msgType, m.content, m.url,
      m.width, m.height, m.clientMsgId, m.status, m.createdAt,
      m.localState, m.localPath,
    ]);
  }

  Future<void> upsertMessages(List<ChatMessage> list) async {
    final db = _db;
    if (db == null || list.isEmpty) return;
    final batch = db.batch();
    for (final m in list) {
      batch.rawInsert(_upsert, [
        m.id, m.conversationId, m.senderId, m.msgType, m.content, m.url,
        m.width, m.height, m.clientMsgId, m.status, m.createdAt,
        m.localState, m.localPath,
      ]);
    }
    await batch.commit(noResult: true);
  }

  Future<List<ChatMessage>> loadMessages(int convId, {int limit = 30}) async {
    final db = _db;
    if (db == null) return const [];
    try {
      final rows = await db.query('messages',
          where: 'conversation_id = ?',
          whereArgs: [convId],
          orderBy: 'id DESC',
          limit: limit);
      return rows.map(ChatMessage.fromRow).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> deleteMessage(int id) async {
    final db = _db;
    if (db == null) return;
    await db.delete('messages', where: 'id = ?', whereArgs: [id]);
  }

  /// 把本地临时消息换成服务端返回的真消息（ack 到达时用）。
  Future<void> replaceTemp(int tempId, ChatMessage real) async {
    final db = _db;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.delete('messages', where: 'id = ?', whereArgs: [tempId]);
      await txn.rawInsert(_upsert, [
        real.id, real.conversationId, real.senderId, real.msgType, real.content,
        real.url, real.width, real.height, real.clientMsgId, real.status,
        real.createdAt, real.localState, real.localPath,
      ]);
    });
  }

  /// 待发队列：App 重启后仍然是 sending 的消息，重连后补发。
  Future<List<ChatMessage>> pending() async {
    final db = _db;
    if (db == null) return const [];
    try {
      final rows = await db.query('messages',
          where: "local_state = 'sending'", orderBy: 'id ASC');
      return rows.map(ChatMessage.fromRow).toList();
    } catch (_) {
      return const [];
    }
  }

  /// 裁剪单会话历史，只留最近 [keepPerConv] 条。
  Future<void> trim(int convId) async {
    final db = _db;
    if (db == null) return;
    try {
      await db.rawDelete('''
DELETE FROM messages WHERE conversation_id = ? AND id NOT IN (
  SELECT id FROM messages WHERE conversation_id = ? ORDER BY id DESC LIMIT ?
)''', [convId, convId, keepPerConv]);
    } catch (_) {}
  }
}
