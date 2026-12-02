/// 内容域的数据模型。
///
/// 字段与服务端 `internal/article/article.go` 的 View 结构一一对应，
/// 服务端改字段这里必须同步——客户端不做兼容层，缺字段就当空值，
/// 因为这类不一致很快会在联调时暴露，藏起来反而更难查。
library;

/// 把服务端下发的 `2026-11-16 14:20:03` 截成 `2026-11-16 14:20`。
///
/// 图文详情作者行与视频页左下信息区共用，格式必须一致，
/// 所以放在模型文件里而不是各自页面里写一份。不引 intl：只用到这一个格式。
String formatArticleTime(String raw) => raw.length >= 16 ? raw.substring(0, 16) : raw;

/// 列表里的一条文章。
class ArticleItem {
  const ArticleItem({
    required this.id,
    required this.articleType,
    required this.title,
    required this.coverUrl,
    required this.coverWidth,
    required this.coverHeight,
    required this.mediaCount,
    required this.visibility,
    this.status = 'published',
    this.reviewNote = '',
    required this.authorId,
    required this.authorName,
    required this.authorAvatar,
    required this.publishedAt,
    this.authorMemberCode,
    this.authorIsVanity = false,
    this.circleId = 0,
    this.circleName = '',
  });

  final int id;
  final String articleType; // image_text / video
  final String title;
  final String coverUrl;
  final int coverWidth;
  final int coverHeight;
  final int mediaCount;
  final String visibility;
  /// published / pending / rejected。列表与详情都会下发；
  /// 老后端没有这个字段时按 published 处理。
  final String status;
  /// 驳回理由，只有作者本人拿到的详情/列表里才有值。
  final String reviewNote;
  final int authorId;
  final String authorName;
  final String authorAvatar;
  final String publishedAt;

  /// 作者会员码与靓号标记。**只有详情页与视频页读这两个字段**，
  /// 瀑布流卡片不用——那边空间只够昵称，塞编号会挤掉标题。
  final int? authorMemberCode;
  final bool authorIsVanity;

  /// 作者行右侧显示的文案。null 表示后台没设过会员码，不画胶囊。
  String? get authorMemberLabel =>
      authorMemberCode == null ? null : '会员码 $authorMemberCode';

  /// 归属的小圈子。0 表示没有归属（圈子域上线前的历史数据），
  /// 这时卡片上不显示圈名标签，而不是显示一个空白胶囊。
  final int circleId;
  final String circleName;

  bool get hasCircle => circleId > 0 && circleName.isNotEmpty;

  bool get isVideo => articleType == 'video';
  bool get isPrivate => visibility == 'private';

  /// 封面宽高比，瀑布流算卡片高度用。
  ///
  /// 服务端可能没存宽高（视频截帧失败、老数据），这时退回 3:4——
  /// 比退回 1:1 好，因为竖屏内容占多数，1:1 会让卡片矮一截、排版显得扁。
  double get aspectRatio {
    if (coverWidth > 0 && coverHeight > 0) {
      return coverWidth / coverHeight;
    }
    return 3 / 4;
  }

  factory ArticleItem.fromJson(Map<String, dynamic> json) {
    return ArticleItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      articleType: json['articleType']?.toString() ?? 'image_text',
      title: json['title']?.toString() ?? '',
      coverUrl: json['coverUrl']?.toString() ?? '',
      coverWidth: (json['coverWidth'] as num?)?.toInt() ?? 0,
      coverHeight: (json['coverHeight'] as num?)?.toInt() ?? 0,
      mediaCount: (json['mediaCount'] as num?)?.toInt() ?? 0,
      visibility: json['visibility']?.toString() ?? 'public',
      status: json['status']?.toString() ?? 'published',
      reviewNote: json['reviewNote']?.toString() ?? '',
      authorId: (json['authorId'] as num?)?.toInt() ?? 0,
      authorName: json['authorName']?.toString() ?? '',
      authorAvatar: json['authorAvatar']?.toString() ?? '',
      publishedAt: json['publishedAt']?.toString() ?? '',
      authorMemberCode: (json['memberCode'] as num?)?.toInt(),
      authorIsVanity: json['isVanity'] == true,
      circleId: (json['circleId'] as num?)?.toInt() ?? 0,
      circleName: json['circleName']?.toString() ?? '',
    );
  }
}

/// 正文里的一个块。
class ArticleBlock {
  const ArticleBlock({
    required this.id,
    required this.seq,
    required this.type,
    this.mediaId = 0,
    this.text = '',
    this.url = '',
    this.width = 0,
    this.height = 0,
    this.durationMs = 0,
  });

  final int id;
  final int seq;
  final String type; // text / image / video
  /// 图片/视频块引用的 media_assets.id。编辑重提时必须原样回传。
  final int mediaId;
  final String text;
  final String url;
  final int width;
  final int height;
  final int durationMs;

  bool get isText => type == 'text';
  bool get isImage => type == 'image';
  bool get isVideo => type == 'video';

  /// 图片宽高比。拿不到就用 4:3，避免除零。
  double get aspectRatio {
    if (width > 0 && height > 0) return width / height;
    return 4 / 3;
  }

  factory ArticleBlock.fromJson(Map<String, dynamic> json) {
    return ArticleBlock(
      id: (json['id'] as num?)?.toInt() ?? 0,
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      type: json['type']?.toString() ?? 'text',
      mediaId: (json['mediaId'] as num?)?.toInt() ?? 0,
      text: json['text']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 被 @ 的人。
class MentionItem {
  const MentionItem({required this.userId, required this.nickname});

  final int userId;
  final String nickname;

  factory MentionItem.fromJson(Map<String, dynamic> json) {
    return MentionItem(
      userId: (json['userId'] as num?)?.toInt() ?? 0,
      nickname: json['nickname']?.toString() ?? '',
    );
  }
}

/// 文章详情。
class ArticleDetail {
  const ArticleDetail({
    required this.item,
    required this.blocks,
    required this.topics,
    required this.mentions,
    required this.audioUrl,
  });

  final ArticleItem item;
  final List<ArticleBlock> blocks;
  final List<String> topics;
  final List<MentionItem> mentions;
  final String audioUrl;

  /// 视频帖里那个视频块（全屏播放用）。
  ArticleBlock? get videoBlock {
    for (final b in blocks) {
      if (b.isVideo) return b;
    }
    return null;
  }

  /// 视频帖的文字简介：只有一块，直接取。
  String get intro {
    for (final b in blocks) {
      if (b.isText) return b.text;
    }
    return '';
  }

  factory ArticleDetail.fromJson(Map<String, dynamic> json) {
    return ArticleDetail(
      item: ArticleItem.fromJson(json),
      blocks: (json['blocks'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ArticleBlock.fromJson)
          .toList(growable: false),
      topics: (json['topics'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      mentions: (json['mentions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(MentionItem.fromJson)
          .toList(growable: false),
      audioUrl: json['audioUrl']?.toString() ?? '',
    );
  }
}

/// 收藏状态：我有没有收藏这篇 + 这篇一共被收藏多少次。
///
/// 服务端 `/article/{id}/favorite` 三件事（查/收藏/取消）返回的都是这个结构，
/// 客户端拿它直接覆盖本地状态，不用再猜自己点成功了没有。
class FavoriteState {
  const FavoriteState({required this.favorited, required this.count});

  final bool favorited;
  final int count;

  factory FavoriteState.fromJson(Map<String, dynamic> json) => FavoriteState(
        favorited: json['favorited'] == true,
        count: (json['count'] as num?)?.toInt() ?? 0,
      );
}

/// 列表一页。
class ArticleFeed {
  const ArticleFeed({
    required this.items,
    required this.nextCursor,
    this.raw = '',
  });

  final List<ArticleItem> items;
  final String nextCursor;

  /// 服务端返回的原始 JSON 串，只有第一页会带上。
  ///
  /// 给「离屏快照」用：存原样字符串，后端加字段、改字段名都不会失配。
  /// 翻页请求不带（存了也用不上），省一次序列化。
  final String raw;

  bool get hasMore => nextCursor.isNotEmpty;

  factory ArticleFeed.fromJson(Map<String, dynamic> json, {String raw = ''}) {
    return ArticleFeed(
      items: (json['items'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ArticleItem.fromJson)
          .toList(growable: false),
      nextCursor: json['nextCursor']?.toString() ?? '',
      raw: raw,
    );
  }
}

/// 提交骨架后的返回：文章编号 + 每块的块号。
class DraftResult {
  const DraftResult({
    required this.articleId,
    required this.blockIds,
    this.circleId = 0,
  });

  final int articleId;
  final List<int> blockIds;

  /// 实际写入的圈子归属。视频帖这一项由服务端决定，
  /// 客户端拿它来确认「绑到哪个圈了」，不用自己猜。
  final int circleId;

  factory DraftResult.fromJson(Map<String, dynamic> json) {
    return DraftResult(
      articleId: (json['articleId'] as num?)?.toInt() ?? 0,
      blockIds: (json['blockIds'] as List<dynamic>? ?? const [])
          .map((e) => (e as num).toInt())
          .toList(growable: false),
      circleId: (json['circleId'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 一张上传票。字段名与服务端 `article.TicketView` 一致。
class MediaTicket {
  const MediaTicket({
    required this.mediaId,
    required this.key,
    required this.putUrl,
    required this.headers,
    required this.publicUrl,
    required this.expiresIn,
  });

  final int mediaId;
  final String key;
  final String putUrl;
  final Map<String, String> headers;
  final String publicUrl;
  final int expiresIn;

  factory MediaTicket.fromJson(Map<String, dynamic> json) {
    return MediaTicket(
      mediaId: (json['mediaId'] as num?)?.toInt() ?? 0,
      key: json['key']?.toString() ?? '',
      putUrl: json['putUrl']?.toString() ?? '',
      headers: (json['headers'] as Map<String, dynamic>? ?? const {}).map(
        (k, v) => MapEntry(k, v.toString()),
      ),
      publicUrl: json['publicUrl']?.toString() ?? '',
      expiresIn: (json['expiresIn'] as num?)?.toInt() ?? 60,
    );
  }
}

/// 本地待上传的一件媒体（客户端自己的结构，不来自服务端）。
class PendingMedia {
  PendingMedia({
    required this.localPath,
    required this.kind,
    required this.ext,
    required this.sizeBytes,
    this.blockId = 0,
    this.width = 0,
    this.height = 0,
    this.durationMs = 0,
  });

  final String localPath;
  final String kind; // image / video / audio / cover
  final String ext;
  final int sizeBytes;

  /// 媒体块对应的块号；封面为 0。
  final int blockId;
  final int width;
  final int height;
  final int durationMs;

  // 上传过程中回填
  int mediaId = 0;
  double progress = 0;
  int attempts = 0;
  String error = '';

  bool get done => mediaId > 0;
}
