import '../../core/api_client.dart';

/// 公开用户资料（看别人主页用）。
///
/// 服务端只下发白名单字段：id / 昵称 / 头像 / 背景图 / 简介 / 注册时间，
/// 外加昵称右侧要展示的会员码、靓号标记与「任务累计获得」。
/// 生日、性别、角色、状态、会员到期这些不在里面，**不要指望能拿到**。
class PublicProfile {
  const PublicProfile({
    required this.id,
    required this.nickname,
    required this.avatarUrl,
    required this.coverUrl,
    required this.bio,
    required this.createdAt,
    this.memberCode,
    this.isVanity = false,
    this.earnedAuto,
    this.deleted = false,
    this.followingCount = 0,
    this.followerCount = 0,
    this.isFollowing = false,
    this.followsMe = false,
    this.favoriteCount = 0,
  });

  final int id;
  final String nickname;
  final String avatarUrl;
  final String coverUrl;
  final String bio;
  final String createdAt;

  /// 昵称右侧的会员码。null 表示后台没设过（老数据），此时不画胶囊。
  final int? memberCode;

  /// 靓号：会员码胶囊换金色，文字不变。
  final bool isVanity;

  /// 任务累计获得（自然获得，排除后台补偿）。
  ///
  /// 等级由它在客户端换算（阈值写死在 `point_level.dart`），服务端不算等级。
  /// null = 从未得分 → 不画等级胶囊，而不是画一个假的 Lv.1。
  final int? earnedAuto;

  /// 账号已注销，这是一份「墓碑资料」：只有身份四项，其余字段都是空。
  ///
  /// 注销者的帖子仍在站内（软注销不删帖），看帖的人点作者头像会进到这里，
  /// 客户端画一个说明页而不是「加载失败」。
  final bool deleted;

  /// 关注数 / 粉丝数：服务端直接读 users 的计数列，不现算。
  final int followingCount;
  final int followerCount;

  /// 我和他的关系。未登录时两项都是 false。
  final bool isFollowing;
  final bool followsMe;

  /// 我收藏了多少篇。**只有查自己时服务端才下发**，查别人恒为 0。
  ///
  /// 收藏是隐私：个人主页对别人也只开「帖子 / 视频」两个 tab。
  final int favoriteCount;

  factory PublicProfile.fromJson(Map<String, dynamic> json) {
    return PublicProfile(
      id: (json['id'] as num?)?.toInt() ?? 0,
      nickname: json['nickname'] as String? ?? '',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      coverUrl: json['coverUrl'] as String? ?? '',
      bio: json['bio'] as String? ?? '',
      createdAt: json['createdAt'] as String? ?? '',
      memberCode: (json['memberCode'] as num?)?.toInt(),
      isVanity: json['isVanity'] == true,
      earnedAuto: (json['earnedAuto'] as num?)?.toInt(),
      deleted: json['deleted'] == true,
      followingCount: (json['followingCount'] as num?)?.toInt() ?? 0,
      followerCount: (json['followerCount'] as num?)?.toInt() ?? 0,
      isFollowing: json['isFollowing'] == true,
      followsMe: json['followsMe'] == true,
      favoriteCount: (json['favoriteCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 用户域里「不属于自己」的那部分接口。
class ProfileApi {
  ProfileApi._();

  /// 公开资料。**不需要登录**，所以没登录也能点开别人的主页。
  static Future<PublicProfile> get(int userId) async {
    final data = await ApiClient.get('/usr/$userId');
    return PublicProfile.fromJson(data ?? const <String, dynamic>{});
  }
}
