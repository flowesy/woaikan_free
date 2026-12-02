import '../../core/api_client.dart';

/// 一条互动提醒。
///
/// 五种 `type` 落在消息页三个格子上：
///   · `mention_article` / `mention_comment` → 艾特
///   · `comment_article` / `reply_comment`   → 评论
///   · `follow_user`                         → 关注
class NotifyItem {
  const NotifyItem({
    required this.id,
    required this.actorId,
    required this.type,
    required this.articleId,
    required this.isRead,
    required this.createdAt,
    this.targetId = 0,
    this.actorNickname = '',
    this.actorAvatar = '',
    this.articleTitle = '',
    this.excerpt = '',
  });

  final int id;
  final int actorId;
  final String type;

  /// 目标 id：文章 id 或评论 id。关注类为 0。
  final int targetId;

  /// 冗余文章 id：评论类提醒也要能跳到文章。
  final int articleId;

  final bool isRead;
  final DateTime createdAt;

  final String actorNickname;
  final String actorAvatar;
  final String articleTitle;
  final String excerpt;

  /// 列表主文案。文案在客户端拼，服务端只给类型——
  /// 改一句话不用重新发后端。
  String get actionText {
    switch (type) {
      case 'mention_article':
        return '在帖子里 @ 了你';
      case 'mention_comment':
        return '在评论里 @ 了你';
      case 'comment_article':
        return '评论了你的帖子';
      case 'reply_comment':
        return '回复了你';
      case 'follow_user':
        return '关注了你';
    }
    return '和你互动了';
  }

  /// 第二行的内容摘要：帖子类看标题，评论类看内容片段。
  String get summary {
    if (articleTitle.isNotEmpty) return articleTitle;
    return excerpt;
  }

  static NotifyItem fromJson(Map<String, dynamic> j) {
    return NotifyItem(
      id: (j['id'] as num?)?.toInt() ?? 0,
      actorId: (j['actorId'] as num?)?.toInt() ?? 0,
      type: j['type']?.toString() ?? '',
      targetId: (j['targetId'] as num?)?.toInt() ?? 0,
      articleId: (j['articleId'] as num?)?.toInt() ?? 0,
      isRead: j['isRead'] == true,
      createdAt:
          DateTime.tryParse(j['createdAt']?.toString() ?? '') ?? DateTime.now(),
      actorNickname: j['actorNickname']?.toString() ?? '',
      actorAvatar: j['actorAvatar']?.toString() ?? '',
      articleTitle: j['articleTitle']?.toString() ?? '',
      excerpt: j['excerpt']?.toString() ?? '',
    );
  }
}

/// 三个格子的未读数 + 系统通知未读。
class NotifyUnread {
  const NotifyUnread({
    this.mention = 0,
    this.comment = 0,
    this.follow = 0,
    this.system = 0,
  });

  final int mention;
  final int comment;
  final int follow;

  /// 系统通知（管理员操作 + 平台告知）。**与另外三格不是同一张表**。
  final int system;

  /// 底栏小红点用总和。
  int get total => mention + comment + follow + system;

  static NotifyUnread fromJson(Map<String, dynamic> j) => NotifyUnread(
        mention: (j['mention'] as num?)?.toInt() ?? 0,
        comment: (j['comment'] as num?)?.toInt() ?? 0,
        follow: (j['follow'] as num?)?.toInt() ?? 0,
        system: (j['system'] as num?)?.toInt() ?? 0,
      );
}

/// 一条系统通知。
///
/// 与 [NotifyItem] 的区别：这里没有触发人，有标题和正文；
/// 已读是**单条**的（点开哪条标哪条），不是整格清空。
class SysNotifyItem {
  const SysNotifyItem({
    required this.id,
    required this.code,
    required this.title,
    required this.body,
    required this.isRead,
    required this.createdAt,
    this.refType = '',
    this.refId = 0,
  });

  final int id;

  /// 触发原因，如 `point_adjust` / `article_removed`。
  /// 客户端**不拿它拼文案**——标题正文由服务端在写入时定型。
  final String code;

  final String title;
  final String body;
  final String refType;
  final int refId;
  final bool isRead;
  final DateTime createdAt;

  SysNotifyItem copyWith({bool? isRead}) => SysNotifyItem(
        id: id,
        code: code,
        title: title,
        body: body,
        refType: refType,
        refId: refId,
        isRead: isRead ?? this.isRead,
        createdAt: createdAt,
      );

  static SysNotifyItem fromJson(Map<String, dynamic> j) => SysNotifyItem(
        id: (j['id'] as num?)?.toInt() ?? 0,
        code: j['code']?.toString() ?? '',
        title: j['title']?.toString() ?? '通知',
        body: j['body']?.toString() ?? '',
        refType: j['refType']?.toString() ?? '',
        refId: (j['refId'] as num?)?.toInt() ?? 0,
        isRead: j['isRead'] == true,
        createdAt:
            DateTime.tryParse(j['createdAt']?.toString() ?? '') ?? DateTime.now(),
      );
}

/// 系统通知一页。
class SysNotifyPage {
  const SysNotifyPage({required this.items, this.nextCursor = ''});

  final List<SysNotifyItem> items;
  final String nextCursor;

  bool get hasMore => nextCursor.isNotEmpty;

  static SysNotifyPage fromJson(Map<String, dynamic> j) => SysNotifyPage(
        items: (j['items'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SysNotifyItem.fromJson)
            .toList(growable: false),
        nextCursor: j['nextCursor']?.toString() ?? '',
      );
}

class NotifyPage {
  const NotifyPage({required this.items, this.nextCursor = ''});

  final List<NotifyItem> items;
  final String nextCursor;

  bool get hasMore => nextCursor.isNotEmpty;

  static NotifyPage fromJson(Map<String, dynamic> j) => NotifyPage(
        items: (j['items'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(NotifyItem.fromJson)
            .toList(growable: false),
        nextCursor: j['nextCursor']?.toString() ?? '',
      );
}

/// 互动提醒接口。三个格子共用一个列表接口，靠 `kind` 区分。
class NotifyApi {
  NotifyApi._();

  static Future<NotifyUnread> unread() async {
    final data = await ApiClient.get('/notify/unread');
    return NotifyUnread.fromJson(data ?? const <String, dynamic>{});
  }

  static Future<NotifyPage> list(
    String kind, {
    String cursor = '',
    int limit = 20,
  }) async {
    final q = StringBuffer('/notify/list?kind=$kind&limit=$limit');
    if (cursor.isNotEmpty) q.write('&cursor=$cursor');
    final data = await ApiClient.get(q.toString());
    return NotifyPage.fromJson(data ?? const <String, dynamic>{});
  }

  /// 整格已读。进页面就调一次。
  static Future<void> read(String kind) async {
    await ApiClient.post('/notify/read', {'kind': kind});
  }

  // ------------------------------------------------------------ 系统通知

  static Future<SysNotifyPage> systemList({
    String cursor = '',
    int limit = 20,
  }) async {
    final q = StringBuffer('/notify/system?limit=$limit');
    if (cursor.isNotEmpty) q.write('&cursor=$cursor');
    final data = await ApiClient.get(q.toString());
    return SysNotifyPage.fromJson(data ?? const <String, dynamic>{});
  }

  /// 单条已读。幂等：重复点同一行不会出错。
  static Future<void> systemRead(int id) async {
    await ApiClient.post('/notify/system/$id/read', const {});
  }

  static Future<void> systemReadAll() async {
    await ApiClient.post('/notify/system/read-all', const {});
  }
}
