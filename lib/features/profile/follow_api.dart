import '../../core/api_client.dart';

/// 关注关系接口。
///
/// 放在 profile 板块：关注本质是「人和人」的关系，不属于内容域。
/// 首页关注流只是消费它，不拥有它。
class FollowApi {
  FollowApi._();

  /// 关注 / 取关。返回目标的最新关注数、粉丝数，以及现在的关注状态。
  ///
  /// 服务端在同一个事务里改两行 users 的计数列，所以这里拿到的数字
  /// 可以直接画到主页上，不用再查一次。
  static Future<FollowState> follow(int userId) async {
    final data = await ApiClient.post('/usr/$userId/follow', const {});
    return FollowState.fromJson(data ?? const {});
  }

  static Future<FollowState> unfollow(int userId) async {
    final data = await ApiClient.delete('/usr/$userId/follow');
    return FollowState.fromJson(data ?? const {});
  }

  /// 关注列表（[followers]=false）或粉丝列表（[followers]=true）。
  static Future<FollowUserPage> list(
    int userId, {
    required bool followers,
    String cursor = '',
    int limit = 20,
  }) async {
    final kind = followers ? 'followers' : 'following';
    final q = StringBuffer('/usr/$userId/$kind?limit=$limit');
    if (cursor.isNotEmpty) {
      q.write('&cursor=${Uri.encodeQueryComponent(cursor)}');
    }
    final data = await ApiClient.get(q.toString());
    return FollowUserPage.fromJson(data ?? const {});
  }
}

/// 关注/取关之后的状态。
class FollowState {
  const FollowState({
    required this.isFollowing,
    required this.followerCount,
  });

  final bool isFollowing;
  final int followerCount;

  factory FollowState.fromJson(Map<String, dynamic> json) => FollowState(
        isFollowing: json['isFollowing'] == true,
        followerCount: (json['followerCount'] as num?)?.toInt() ?? 0,
      );
}

/// 列表里的一行。
class FollowUser {
  const FollowUser({
    required this.id,
    required this.nickname,
    required this.avatarUrl,
    required this.bio,
    required this.followedAt,
    required this.isFollowing,
  });

  final int id;
  final String nickname;
  final String avatarUrl;
  final String bio;
  final String followedAt;
  final bool isFollowing;

  FollowUser copyWith({bool? isFollowing}) => FollowUser(
        id: id,
        nickname: nickname,
        avatarUrl: avatarUrl,
        bio: bio,
        followedAt: followedAt,
        isFollowing: isFollowing ?? this.isFollowing,
      );

  factory FollowUser.fromJson(Map<String, dynamic> json) => FollowUser(
        id: (json['id'] as num?)?.toInt() ?? 0,
        nickname: json['nickname']?.toString() ?? '',
        avatarUrl: json['avatarUrl']?.toString() ?? '',
        bio: json['bio']?.toString() ?? '',
        followedAt: json['followedAt']?.toString() ?? '',
        isFollowing: json['isFollowing'] == true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'nickname': nickname,
        'avatarUrl': avatarUrl,
        'bio': bio,
        'followedAt': followedAt,
        'isFollowing': isFollowing,
      };
}

class FollowUserPage {
  const FollowUserPage({required this.items, required this.nextCursor});

  final List<FollowUser> items;
  final String nextCursor;

  bool get hasMore => nextCursor.isNotEmpty;

  factory FollowUserPage.fromJson(Map<String, dynamic> json) => FollowUserPage(
        items: (json['items'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(FollowUser.fromJson)
            .toList(growable: false),
        nextCursor: json['nextCursor']?.toString() ?? '',
      );
}
