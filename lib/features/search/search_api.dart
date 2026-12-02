import '../../core/api_client.dart';
import '../article/article_models.dart';

/// 搜索结果里的一个人。
///
/// 比个人主页的 `PublicProfile` 轻：搜索页只显示头像、昵称、会员码、一句简介，
/// 不需要背景图、关注数、我与他的关系。
class SearchUser {
  const SearchUser({
    required this.id,
    required this.nickname,
    required this.avatarUrl,
    this.bio = '',
    this.memberCode,
    this.isVanity = false,
  });

  final int id;
  final String nickname;
  final String avatarUrl;
  final String bio;

  /// null = 后台还没设过会员码，不画胶囊。
  final int? memberCode;

  /// 靓号：会员码用金色（与详情页、主页同一套口径）。
  final bool isVanity;

  static SearchUser fromJson(Map<String, dynamic> j) => SearchUser(
        id: (j['id'] as num?)?.toInt() ?? 0,
        nickname: j['nickname']?.toString() ?? '',
        avatarUrl: j['avatarUrl']?.toString() ?? '',
        bio: j['bio']?.toString() ?? '',
        memberCode: (j['memberCode'] as num?)?.toInt(),
        isVanity: j['isVanity'] == true,
      );
}

/// 帖子搜索结果一页。
class ArticleSearchPage {
  const ArticleSearchPage({
    required this.items,
    required this.total,
    required this.offset,
  });

  final List<ArticleItem> items;

  /// 命中总数（不是已加载数），tab 上显示它。
  final int total;
  final int offset;

  /// 还有没有下一页：已加载数小于总数。
  bool get hasMore => offset + items.length < total;
}

/// 用户搜索结果一页。
class UserSearchPage {
  const UserSearchPage({
    required this.items,
    required this.total,
    required this.offset,
  });

  final List<SearchUser> items;
  final int total;
  final int offset;

  bool get hasMore => offset + items.length < total;
}

/// 搜索接口。**不需要登录**（与首页、广场一致）。
class SearchApi {
  SearchApi._();

  static Future<ArticleSearchPage> articles(
    String kw, {
    int offset = 0,
    int limit = 20,
  }) async {
    final data = await ApiClient.get(
      '/search/articles?kw=${Uri.encodeQueryComponent(kw)}&offset=$offset&limit=$limit',
    );
    final raw = data?['items'];
    final items = <ArticleItem>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map<String, dynamic>) items.add(ArticleItem.fromJson(e));
      }
    }
    return ArticleSearchPage(
      items: items,
      total: (data?['total'] as num?)?.toInt() ?? items.length,
      offset: (data?['offset'] as num?)?.toInt() ?? offset,
    );
  }

  static Future<UserSearchPage> users(
    String kw, {
    int offset = 0,
    int limit = 20,
  }) async {
    final data = await ApiClient.get(
      '/search/users?kw=${Uri.encodeQueryComponent(kw)}&offset=$offset&limit=$limit',
    );
    final raw = data?['items'];
    final items = <SearchUser>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map<String, dynamic>) items.add(SearchUser.fromJson(e));
      }
    }
    return UserSearchPage(
      items: items,
      total: (data?['total'] as num?)?.toInt() ?? items.length,
      offset: (data?['offset'] as num?)?.toInt() ?? offset,
    );
  }
}
