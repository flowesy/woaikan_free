import '../../core/api_client.dart';

/// 邀请人（拉我进来的人，也是落地页展示的那张卡片）。
///
/// `deleted` 为真表示对方已注销：页面显示「该用户已注销」且不可点，
/// 与个人主页的墓碑态同一口径。
class InviterCard {
  const InviterCard({
    required this.id,
    required this.nickname,
    required this.avatarUrl,
    required this.memberCode,
    this.isVanity = false,
    this.deleted = false,
  });

  final int id;
  final String nickname;
  final String avatarUrl;
  final int memberCode;
  final bool isVanity;
  final bool deleted;

  factory InviterCard.fromJson(Map<String, dynamic> j) => InviterCard(
        id: (j['id'] as num?)?.toInt() ?? 0,
        nickname: j['nickname'] as String? ?? '',
        avatarUrl: j['avatarUrl'] as String? ?? '',
        memberCode: (j['memberCode'] as num?)?.toInt() ?? 0,
        isVanity: j['isVanity'] == true,
        deleted: j['deleted'] == true,
      );
}

/// 已邀请的人。服务端只给昵称、头像、日期。
class Invitee {
  const Invitee({
    required this.id,
    required this.nickname,
    required this.avatarUrl,
    required this.joinedAt,
  });

  final int id;
  final String nickname;
  final String avatarUrl;
  final String joinedAt;

  factory Invitee.fromJson(Map<String, dynamic> j) => Invitee(
        id: (j['id'] as num?)?.toInt() ?? 0,
        nickname: j['nickname'] as String? ?? '',
        avatarUrl: j['avatarUrl'] as String? ?? '',
        joinedAt: j['joinedAt'] as String? ?? '',
      );
}

/// 邀请页要的全部数字，一次请求拿全。
///
/// 分值与每日上限都来自服务端（`point_tasks`），**客户端不写死**：
/// 运营在后台改 30→50、5→3，这里跟着变，不用发版。
class InviteSummary {
  const InviteSummary({
    required this.code,
    this.invitedTotal = 0,
    this.invitedToday = 0,
    this.pointsPerInvite = 0,
    this.dailyLimit = 0,
    this.todayCount = 0,
    this.earnedTotal = 0,
    this.claimable = false,
    this.inviter,
  });

  /// 我的会员码，也就是我的邀请码。0 表示账号没有会员码（被后台清空过）。
  final int code;
  final int invitedTotal;
  final int invitedToday;
  final int pointsPerInvite;

  /// 0 表示不限次数（服务端 `daily_limit = 0` 的语义）。
  final int dailyLimit;
  final int todayCount;
  final int earnedTotal;

  /// 还能不能填邀请码。由服务端算「未绑定 + 未超 24 小时」，客户端不自己算时间。
  final bool claimable;
  final InviterCard? inviter;

  bool get hasCode => code > 0;

  factory InviteSummary.fromJson(Map<String, dynamic> j) {
    final inv = j['inviter'];
    return InviteSummary(
      code: (j['code'] as num?)?.toInt() ?? 0,
      invitedTotal: (j['invitedTotal'] as num?)?.toInt() ?? 0,
      invitedToday: (j['invitedToday'] as num?)?.toInt() ?? 0,
      pointsPerInvite: (j['pointsPerInvite'] as num?)?.toInt() ?? 0,
      dailyLimit: (j['dailyLimit'] as num?)?.toInt() ?? 0,
      todayCount: (j['todayCount'] as num?)?.toInt() ?? 0,
      earnedTotal: (j['earnedTotal'] as num?)?.toInt() ?? 0,
      claimable: j['claimable'] == true,
      inviter: inv is Map<String, dynamic> ? InviterCard.fromJson(inv) : null,
    );
  }
}

/// 已邀请列表的一页。
class InviteePage {
  const InviteePage({
    required this.items,
    this.nextCursor = 0,
    this.hasMore = false,
  });

  final List<Invitee> items;
  final int nextCursor;
  final bool hasMore;
}

/// 邀请系统接口。
class InviteApi {
  InviteApi._();

  /// 落地页用：按码取邀请人卡片。不需要登录。
  static Future<InviterCard> card(int code) async {
    final data = await ApiClient.get('/invite/$code');
    return InviterCard.fromJson(data ?? const <String, dynamic>{});
  }

  /// 我这一屏的数字。
  static Future<InviteSummary> summary() async {
    final data = await ApiClient.get('/invite/summary');
    return InviteSummary.fromJson(data ?? const <String, dynamic>{});
  }

  /// 我邀请来的人，游标翻页。
  static Future<InviteePage> list({int cursor = 0}) async {
    final q = StringBuffer('/invite/list?limit=20');
    if (cursor > 0) q.write('&cursor=$cursor');
    final data = await ApiClient.get(q.toString());
    final j = data ?? const <String, dynamic>{};
    final raw = (j['items'] as List?) ?? const [];
    return InviteePage(
      items: raw
          .whereType<Map<String, dynamic>>()
          .map(Invitee.fromJson)
          .toList(growable: false),
      nextCursor: (j['nextCursor'] as num?)?.toInt() ?? 0,
      hasMore: j['hasMore'] == true,
    );
  }

  /// 认领邀请码。返回邀请人；失败抛 [ApiException]，文案由服务端给。
  ///
  /// [source] 只进统计：`link`（落地页下载）/ `post`（帖子分享）/ `manual`。
  static Future<InviterCard> claim(String code, {String source = 'manual'}) async {
    final data = await ApiClient.post(
      '/invite/claim',
      {'code': code, 'source': source},
    );
    final inv = (data ?? const <String, dynamic>{})['inviter'];
    if (inv is Map<String, dynamic>) return InviterCard.fromJson(inv);
    return const InviterCard(id: 0, nickname: '', avatarUrl: '', memberCode: 0);
  }
}
