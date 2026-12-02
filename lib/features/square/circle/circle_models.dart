/// 圈子域的数据模型。
///
/// 字段与服务端 `internal/circle/circle.go` 的 View 一一对应，
/// 服务端改字段这里必须同步。
library;

/// 一个分组（App 内写死的那一层）。
///
/// 为什么分组标题不进数据库：分组是「版式」，不是「数据」。
/// 版式要跟着视觉稿走、要能一次改所有端的措辞，放进库反而多一套增删改查。
/// 代价是加分组要发版 —— 这个代价在只有 4 个分组时完全值得。
class CircleGroup {
  const CircleGroup(this.key, this.title);

  final String key;
  final String title;
}

/// 展示顺序就是这里的前后顺序：精选图集 → 技术专区 → 生活杂谈 → 官方发布。
const List<CircleGroup> kCircleGroups = <CircleGroup>[
  CircleGroup('gallery', '精选图集'),
  CircleGroup('tech', '技术专区'),
  CircleGroup('life', '生活杂谈'),
  CircleGroup('official', '官方发布'),
];

/// 分组键拼错时的兜底。
///
/// 服务端遇到未知 groupKey 只记日志、照常下发；客户端把它归到「其他」组，
/// 而不是丢掉。丢掉的话那个小圈子会凭空消失——运营以为建好了、
/// 用户看不到、谁都没报错，是最难发现的一种故障。
const String kCircleGroupOtherKey = '__other__';
const String kCircleGroupOtherTitle = '其他';

/// 一个小圈子。
class CircleInfo {
  const CircleInfo({
    required this.id,
    required this.name,
    required this.iconUrl,
    required this.coverUrl,
    required this.intro,
    required this.groupKey,
    required this.postCount,
    this.postRole = '',
  });

  final int id;
  final String name;
  final String iconUrl;
  final String coverUrl;
  final String intro;
  final String groupKey;
  final int postCount;

  /// 发帖权限：'admin' = 仅管理员，其余（含空串）= 所有人。
  ///
  /// 2026-11-20 起这是**唯一**依据，`groupKey` 只决定它出现在哪个 tab，
  /// 不再参与「谁能发」的判定。口径与服务端 `article.PostAdminOnly` 一致。
  final String postRole;

  /// 只有 `post_role = 'admin'` 才受限；空串按「所有人」处理。
  bool get postAdminOnly => postRole == 'admin';

  bool get hasIcon => iconUrl.isNotEmpty;

  /// 帖子数的展示文案。0 显示「还没有帖子」比「0 帖」好看。
  String get postCountLabel => postCount > 0 ? '$postCount 帖子' : '还没有帖子';

  factory CircleInfo.fromJson(Map<String, dynamic> json) {
    return CircleInfo(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? '',
      iconUrl: json['iconUrl']?.toString() ?? '',
      coverUrl: json['coverUrl']?.toString() ?? '',
      intro: json['intro']?.toString() ?? '',
      groupKey: json['groupKey']?.toString() ?? '',
      postCount: (json['postCount'] as num?)?.toInt() ?? 0,
      // 服务端用 omitempty：空串不下发，于是这里拿到 ''，正好表示「所有人」。
      postRole: json['postRole']?.toString() ?? '',
    );
  }
}

/// 顶部轮播大图。一期全部 `linkType=none`，点击不跳转。
class CircleBanner {
  const CircleBanner({
    required this.id,
    required this.imageUrl,
    required this.linkType,
    required this.linkId,
  });

  final int id;
  final String imageUrl;
  final String linkType;
  final int linkId;

  factory CircleBanner.fromJson(Map<String, dynamic> json) {
    return CircleBanner(
      id: (json['id'] as num?)?.toInt() ?? 0,
      imageUrl: json['imageUrl']?.toString() ?? '',
      linkType: json['linkType']?.toString() ?? 'none',
      linkId: (json['linkId'] as num?)?.toInt() ?? 0,
    );
  }
}

/// `/circle/list` 的完整返回：首屏一个请求拿完。
class CircleListData {
  const CircleListData({
    required this.banners,
    required this.circles,
    this.raw = '',
  });

  final List<CircleBanner> banners;
  final List<CircleInfo> circles;

  /// 服务端返回的原始 JSON 串，只给首页分组快照用（原样落盘，不解码重拼）。
  /// 空串表示这份数据不是从接口拿的（例如手工构造）。
  final String raw;

  /// 按 [kCircleGroups] 的顺序分组，未知键归到末尾「其他」。
  ///
  /// 返回的是「键 + 标题 + 列表」的三元结构，且**过滤掉空组**——
  /// 某个分组下暂时没有小圈子时，不该留一个孤零零的标题在那儿。
  ///
  /// 为什么要带 key：首页拿它去请求 `feed?groupKey=` 与取分组横幅，
  /// 只有标题的话就得反查一遍常量表，「其他」组还反查不出来。
  List<({String key, String title, List<CircleInfo> items})> get grouped {
    final buckets = <String, List<CircleInfo>>{};
    for (final c in circles) {
      final key = kCircleGroups.any((g) => g.key == c.groupKey)
          ? c.groupKey
          : kCircleGroupOtherKey;
      buckets.putIfAbsent(key, () => <CircleInfo>[]).add(c);
    }
    final out = <({String key, String title, List<CircleInfo> items})>[];
    for (final g in kCircleGroups) {
      final items = buckets[g.key];
      if (items == null || items.isEmpty) continue;
      out.add((key: g.key, title: g.title, items: items));
    }
    final other = buckets[kCircleGroupOtherKey];
    if (other != null && other.isNotEmpty) {
      out.add((key: kCircleGroupOtherKey, title: kCircleGroupOtherTitle, items: other));
    }
    return out;
  }

  /// 首屏要预热的全部图片地址：图标 + 大图。
  ///
  /// 交给 CircleAssetCache 一次性对齐，不逐张在各处预热——
  /// 那样同一个 URL 会被请求两次，白花流量。
  List<String> get assetUrls => <String>[
        for (final c in circles)
          if (c.iconUrl.isNotEmpty) c.iconUrl,
        for (final b in banners)
          if (b.imageUrl.isNotEmpty) b.imageUrl,
      ];

  factory CircleListData.fromJson(
    Map<String, dynamic> json, {
    String raw = '',
  }) {
    final rawBanners = json['banners'];
    final rawCircles = json['circles'];
    return CircleListData(
      raw: raw,
      banners: rawBanners is List
          ? rawBanners
              .whereType<Map>()
              .map((e) => CircleBanner.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false)
          : const <CircleBanner>[],
      circles: rawCircles is List
          ? rawCircles
              .whereType<Map>()
              .map((e) => CircleInfo.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false)
          : const <CircleInfo>[],
    );
  }
}
