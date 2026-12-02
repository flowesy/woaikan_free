import 'dart:convert';

import '../../core/api_client.dart';

/// 首页「分组横幅」。
///
/// 与广场圈子页的轮播大图**不是一回事**，也不是同一张表：
///   - 广场那批：圈子页顶部横向轮播，最多 5 张一起滑，归圈子板块；
///   - 这里这批：首页每个一级分组正文上方各一张固定图，推荐页也算一组，
///     归首页板块。表在 `home_banners`，接口是 `/home/banners`。
///
/// 一期每个分组只显示第一张（服务端已按 sort 排好），所以没有轮播、
/// 没有指示点——也就不会跟 [TabBarView] 抢横滑手势。
class HomeBanner {
  const HomeBanner({
    required this.id,
    required this.groupKey,
    required this.imageUrl,
    required this.linkType,
    required this.linkId,
    required this.linkUrl,
  });

  /// 推荐页的分组键。它不是一个真实分组（`circles.group_key` 里没有），
  /// 但推荐页同样要一张横幅，所以单独占一个键。
  static const String groupRecommend = 'recommend';

  /// 跳转类型。与后端 `homebanner.LinkXxx` 一一对应。
  static const String typeNone = 'none';
  static const String typeArticle = 'article';
  static const String typeCircle = 'circle';
  static const String typeUrl = 'url';

  final int id;
  final String groupKey;
  final String imageUrl;
  final String linkType;
  final int linkId;
  final String linkUrl;

  bool get hasImage => imageUrl.isNotEmpty;

  /// 点了有没有地方去。外链没填地址的脏数据也当作不可点，
  /// 避免点下去什么反应都没有（用户会以为是卡了）。
  bool get canTap {
    switch (linkType) {
      case typeArticle:
      case typeCircle:
        return linkId > 0;
      case typeUrl:
        return linkUrl.isNotEmpty;
      default:
        return false;
    }
  }

  factory HomeBanner.fromJson(Map<String, dynamic> json) {
    return HomeBanner(
      id: (json['id'] as num?)?.toInt() ?? 0,
      groupKey: json['groupKey']?.toString() ?? '',
      imageUrl: json['imageUrl']?.toString() ?? '',
      linkType: json['linkType']?.toString() ?? typeNone,
      linkId: (json['linkId'] as num?)?.toInt() ?? 0,
      linkUrl: json['linkUrl']?.toString() ?? '',
    );
  }
}

/// `/home/banners` 的返回：按分组键索引，每组只留第一张。
///
/// 服务端按 `group_key, sort, id` 排序，所以这里「先到先得」拿到的就是
/// 每组 sort 最小的那张。多张的情况只会在后台配了轮播后才出现，
/// 一期 App 不轮播，取第一张是既定口径。
class HomeBannerData {
  const HomeBannerData({required this.byGroup, this.raw = ''});

  final Map<String, HomeBanner> byGroup;

  /// 服务端原始 JSON 串，给本地快照用（后端加字段不会失配）。
  final String raw;

  HomeBanner? operator [](String? groupKey) =>
      groupKey == null ? null : byGroup[groupKey];

  factory HomeBannerData.fromJson(Map<String, dynamic> json, {String raw = ''}) {
    final out = <String, HomeBanner>{};
    final list = json['banners'];
    if (list is List) {
      for (final e in list.whereType<Map>()) {
        final b = HomeBanner.fromJson(Map<String, dynamic>.from(e));
        if (b.groupKey.isEmpty || !b.hasImage) continue;
        out.putIfAbsent(b.groupKey, () => b);
      }
    }
    return HomeBannerData(byGroup: out, raw: raw);
  }
}

/// 首页横幅接口。公开读，不需要令牌。
class HomeBannerApi {
  HomeBannerApi._();

  static Future<HomeBannerData> list() async {
    final data = await ApiClient.get('/home/banners');
    final map = data ?? const <String, dynamic>{};
    if (map.isEmpty) return const HomeBannerData(byGroup: {});
    return HomeBannerData.fromJson(map, raw: jsonEncode(map));
  }
}
