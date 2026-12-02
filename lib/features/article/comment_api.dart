import '../../core/api_client.dart';

/// 一条评论。
///
/// 楼层只有一层：`parentId == 0` 是一级评论，`> 0` 是挂在某个一级评论下的回复。
/// 回复列表里不会再出现二级嵌套。
class CommentItem {
  const CommentItem({
    required this.id,
    required this.articleId,
    required this.authorId,
    required this.nickname,
    required this.avatarUrl,
    required this.content,
    required this.parentId,
    required this.replyCount,
    required this.createdAt,
    this.mentions = const {},
  });

  final int id;
  final int articleId;
  final int authorId;
  final String nickname;
  final String avatarUrl;

  /// 入库文本。可能含两种「@」：
  ///   · `回复 @昵称：` 前缀——服务端拼的普通文字，不高亮、不可点、不是 @ 功能；
  ///   · `@[用户ID]` 标记——用户点了输入框的 @ 按钮选的人，真 @。
  /// 渲染时只有后者会被换成蓝色可点的昵称。
  final String content;

  /// 正文里真 @ 的人：uid → 昵称。没有 @ 时是空 Map。
  ///
  /// 昵称由服务端随评论下发（一次批量查出来），客户端不用为每条评论
  /// 再发一次用户请求。
  final Map<int, String> mentions;

  final int parentId;

  /// 仅一级评论有意义（其下回复条数）；回复恒为 0。
  final int replyCount;

  final DateTime createdAt;

  static CommentItem fromJson(Map<String, dynamic> j) {
    return CommentItem(
      id: (j['id'] as num?)?.toInt() ?? 0,
      articleId: (j['articleId'] as num?)?.toInt() ?? 0,
      authorId: (j['authorId'] as num?)?.toInt() ?? 0,
      nickname: j['nickname'] as String? ?? '',
      avatarUrl: j['avatarUrl'] as String? ?? '',
      content: j['content'] as String? ?? '',
      parentId: (j['parentId'] as num?)?.toInt() ?? 0,
      replyCount: (j['replyCount'] as num?)?.toInt() ?? 0,
      createdAt:
          DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
      mentions: _parseMentions(j['mentions']),
    );
  }

  CommentItem copyWith({int? replyCount}) {
    return CommentItem(
      id: id,
      articleId: articleId,
      authorId: authorId,
      nickname: nickname,
      avatarUrl: avatarUrl,
      content: content,
      parentId: parentId,
      replyCount: replyCount ?? this.replyCount,
      createdAt: createdAt,
      mentions: mentions,
    );
  }
}

/// 解析 `[{userId, nickname}]`。脏数据（id<=0、类型不对）直接跳过，
/// 不让一条坏记录把整页评论解析失败。
Map<int, String> _parseMentions(Object? raw) {
  final out = <int, String>{};
  if (raw is! List) return out;
  for (final e in raw) {
    if (e is! Map<String, dynamic>) continue;
    final uid = (e['userId'] as num?)?.toInt() ?? 0;
    if (uid <= 0) continue;
    out[uid] = e['nickname']?.toString() ?? '';
  }
  return out;
}

/// 一页评论。
class CommentPage {
  const CommentPage({
    required this.items,
    this.nextCursor = '',
    this.total = 0,
  });

  final List<CommentItem> items;
  final String nextCursor;

  /// 含回复的总数。**只在第一页有值**，翻页返回 0。
  final int total;

  bool get hasMore => nextCursor.isNotEmpty;

  static CommentPage fromJson(Map<String, dynamic>? j) {
    final map = j ?? const <String, dynamic>{};
    final raw = map['items'] as List<dynamic>? ?? const [];
    return CommentPage(
      items: [
        for (final e in raw)
          if (e is Map<String, dynamic>) CommentItem.fromJson(e),
      ],
      nextCursor: map['nextCursor'] as String? ?? '',
      total: (map['total'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 评论接口。
///
/// 与 `article_api.dart` 分开：那边已经背着发布、签票、直传、上下架，
/// 再塞三条评论进去会变成第二个大杂烩。
class CommentApi {
  CommentApi._();

  /// 某篇的一级评论，时间倒序（最新在前）。
  static Future<CommentPage> list(
    int articleId, {
    String cursor = '',
    int limit = 20,
  }) async {
    final q = StringBuffer('/article/$articleId/comments?limit=$limit');
    if (cursor.isNotEmpty) {
      q.write('&cursor=${Uri.encodeQueryComponent(cursor)}');
    }
    return CommentPage.fromJson(await ApiClient.get(q.toString()));
  }

  /// 某个一级评论下的回复，时间正序。用户点「展开」时才调。
  static Future<CommentPage> replies(
    int rootId, {
    String cursor = '',
    int limit = 20,
  }) async {
    final q = StringBuffer('/comment/$rootId/replies?limit=$limit');
    if (cursor.isNotEmpty) {
      q.write('&cursor=${Uri.encodeQueryComponent(cursor)}');
    }
    return CommentPage.fromJson(await ApiClient.get(q.toString()));
  }

  /// 发表。
  ///
  /// [parentId] 0=一级评论；>0=回复该一级评论。
  /// [replyToUid] 仅在点某条楼层回复时传，服务端会校验后决定「回复 @谁：」。
  static Future<CommentItem> create(
    int articleId, {
    required String content,
    int parentId = 0,
    int replyToUid = 0,
  }) async {
    final data = await ApiClient.post('/article/$articleId/comments', {
      'content': content,
      'parentId': parentId,
      'replyToUid': replyToUid,
    });
    return CommentItem.fromJson(data ?? const {});
  }

  /// 删自己的评论。服务端会连带软删其下回复。
  static Future<void> remove(int commentId) async {
    await ApiClient.delete('/comment/$commentId');
  }
}

/// 发一条评论 / 一条楼层回复，两处页面共用。
///
/// 楼层映射规则（与后端一致）：
/// - 回复一级评论：`parentId = 评论 id`，`replyToUid = 0`（服务端按层主拼前缀）
/// - 回复楼层里的某条：`parentId = 那条的 parentId`（**楼层只有一层**），
///   `replyToUid = 被回复者 id`，服务端校验后决定 @ 谁
Future<CommentItem> sendComment({
  required int articleId,
  required String text,
  CommentItem? target,
}) {
  if (target == null) {
    return CommentApi.create(articleId, content: text);
  }
  final isReply = target.parentId > 0;
  return CommentApi.create(
    articleId,
    content: text,
    parentId: isReply ? target.parentId : target.id,
    replyToUid: isReply ? target.authorId : 0,
  );
}
