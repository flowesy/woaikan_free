import '../../core/api_client.dart';
import 'point_task_catalog.dart';

/// 爱看点汇总。**没有名字字段**——「爱看点」三个字由 `BrandConfig` 提供，
/// 服务端只给数字。
class PointSummary {
  const PointSummary({
    this.balance = 0,
    this.totalEarned = 0,
    this.earnedAuto,
    this.totalSpent = 0,
    this.signedToday = false,
    this.streakDay = 0,
    this.todayPoints = 0,
    this.nextPoints = 0,
    this.signRules = const [],
  });

  final int balance;
  final int totalEarned;

  /// 自然获得：只统计用户自己挣来的爱看点，不含后台人工补偿。
  ///
  /// 等级按它换算（见 `point_level.dart`），所以花掉爱看点不掉级。
  /// 与 [totalEarned] 的差额就是后台一共补偿过多少。
  ///
  /// **可空是刻意的**：老后端不下发这个字段，解析出来是 null。
  /// 这时整颗等级徽章都不画——显示 Lv.1 会让所有人看起来都是新手，
  /// 比暂时没有等级更糟。
  final int? earnedAuto;
  final int totalSpent;

  /// 今天签过没有。
  final bool signedToday;

  /// 当前连续天数（今天签过就含今天）。
  final int streakDay;

  /// 今天签到实得。
  final int todayPoints;

  /// 下次签到可得（已签则指明天）。
  final int nextPoints;

  /// 七天各档签到分值，顺序即第 1~7 天。
  /// 签到日历要显示七个数字，只靠 [nextPoints] 一个值画不出来。
  /// 后台改完分值后下次拉取就是新值，客户端不写死。
  final List<int> signRules;

  static const PointSummary empty = PointSummary();

  /// 第 [day] 天（从 1 开始）的分值。超出档位就按最后一档——
  /// 与服务端 pointsForStreak 的 clamp 口径一致，两边不会显示不同数字。
  int pointsOfDay(int day) {
    if (signRules.isEmpty) return 0;
    if (day <= 0) return signRules.first;
    if (day > signRules.length) return signRules.last;
    return signRules[day - 1];
  }

  factory PointSummary.fromJson(Map<String, dynamic> j) => PointSummary(
        balance: (j['balance'] as num?)?.toInt() ?? 0,
        totalEarned: (j['totalEarned'] as num?)?.toInt() ?? 0,
        earnedAuto: (j['earnedAuto'] as num?)?.toInt(),
        totalSpent: (j['totalSpent'] as num?)?.toInt() ?? 0,
        signedToday: j['signedToday'] == true,
        streakDay: (j['streakDay'] as num?)?.toInt() ?? 0,
        todayPoints: (j['todayPoints'] as num?)?.toInt() ?? 0,
        nextPoints: (j['nextPoints'] as num?)?.toInt() ?? 0,
        signRules: ((j['signRules'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(growable: false),
      );
}

/// 一条可做的任务。**只有 code**，显示名由客户端名词表翻译。
/// 后端上了新任务而 App 还是旧版时，`metaOf` 查不到就不显示，不会崩。
class PointTask {
  const PointTask({
    required this.code,
    required this.points,
    required this.dailyLimit,
    required this.onceOnly,
    required this.doneToday,
  });

  final String code;
  final int points;
  final int dailyLimit;
  final bool onceOnly;
  final int doneToday;

  /// 今天/本账号是否已经做满。
  bool get finished {
    if (onceOnly) return doneToday > 0;
    if (dailyLimit <= 0) return false;
    return doneToday >= dailyLimit;
  }

  /// 副标题：次数由服务端下发的规则拼，不写死在客户端。
  String get noteText {
    if (onceOnly) return '限一次';
    if (dailyLimit <= 0) return '不限次数';
    return '每天 $dailyLimit 次';
  }

  /// 已完成的进度文案，例如「已完成 1/3」。
  String get progressText {
    if (onceOnly) return doneToday > 0 ? '已完成' : '未完成';
    if (dailyLimit <= 0) return '';
    return '已完成 $doneToday/$dailyLimit';
  }

  factory PointTask.fromJson(Map<String, dynamic> j) => PointTask(
        code: (j['code'] ?? '') as String,
        points: (j['points'] as num?)?.toInt() ?? 0,
        dailyLimit: (j['dailyLimit'] as num?)?.toInt() ?? 0,
        onceOnly: j['onceOnly'] == true,
        doneToday: (j['doneToday'] as num?)?.toInt() ?? 0,
      );
}

/// 一条流水。
class PointLog {
  const PointLog({
    required this.id,
    required this.change,
    required this.balanceAfter,
    required this.reason,
    required this.refType,
    required this.refId,
    required this.createdAt,
    this.note = '',
  });

  final int id;

  /// 正数获得，负数消耗。
  final int change;
  final int balanceAfter;
  final String reason;
  final String refType;
  final int refId;
  final DateTime createdAt;

  /// 纯原因文本。只有后台人工调分才有值，其余为空串。
  ///
  /// 后台调分时管理员必须填一句「给他看的话」，这里就显示那句原文，
  /// 比固定显示「人工调整」有用得多——用户能知道这 100 分是怎么来的。
  final String note;

  bool get isEarn => change > 0;

  /// 流水标题：后台调分用 note 原文（管理员写给用户的那句话），
  /// 其余一律按 reason 翻中文——商城流水的 note 里有订单号，
  /// 放在第二行比挤进标题里更清楚。
  String get title =>
      (reason == 'admin_adjust' && note.trim().isNotEmpty)
          ? note.trim()
          : reasonText(reason);

  /// 第二行说明：目前只有商城/提现流水有（含订单号或提现单号）。
  /// 后台调分的 note 已经做了标题，不重复显示。
  String get detailText =>
      (reason == 'admin_adjust' || note.trim().isEmpty) ? '' : note.trim();

  factory PointLog.fromJson(Map<String, dynamic> j) => PointLog(
        id: (j['id'] as num?)?.toInt() ?? 0,
        change: (j['change'] as num?)?.toInt() ?? 0,
        balanceAfter: (j['balanceAfter'] as num?)?.toInt() ?? 0,
        reason: (j['reason'] ?? '') as String,
        refType: (j['refType'] ?? '') as String,
        refId: (j['refId'] as num?)?.toInt() ?? 0,
        note: (j['note'] ?? '') as String,
        createdAt: DateTime.tryParse((j['createdAt'] ?? '') as String)?.toLocal() ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// 明细分页。游标是上一页最后一条的 id。
class PointLogPage {
  const PointLogPage({required this.items, required this.nextCursor});

  final List<PointLog> items;
  final String nextCursor;

  bool get hasMore => nextCursor.isNotEmpty;

  static const PointLogPage empty = PointLogPage(items: [], nextCursor: '');
}

/// 爱看点接口。
///
/// 客户端**没有任何「给我加分」的调用**——加分是发帖/评论/关注成功后的
/// 服务端副作用，签到是唯一一个用户能主动触发的入口，分值也由服务端算。
class PointApi {
  PointApi._();

  static Future<PointSummary> summary() async {
    final d = await ApiClient.get('/point/summary');
    return PointSummary.fromJson(d ?? const {});
  }

  static Future<List<PointTask>> tasks() async {
    final d = await ApiClient.get('/point/tasks');
    final list = (d?['tasks'] as List?) ?? const [];
    return list
        .map((e) => PointTask.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  /// 签到。请求体为空：分值与连续天数全由服务端判定。
  /// 今天已签会返回 409，调用方按提示处理即可。
  static Future<PointSummary> signIn() async {
    final d = await ApiClient.post('/point/sign-in', const {});
    return PointSummary.fromJson(d ?? const {});
  }

  static Future<PointLogPage> logs({String cursor = '', int limit = 20}) async {
    final q = StringBuffer('/point/logs?limit=$limit');
    if (cursor.isNotEmpty) q.write('&cursor=$cursor');
    final d = await ApiClient.get(q.toString());
    if (d == null) return PointLogPage.empty;

    final list = (d['items'] as List?) ?? const [];
    return PointLogPage(
      items: list
          .map((e) => PointLog.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      nextCursor: (d['nextCursor'] ?? '') as String,
    );
  }
}
