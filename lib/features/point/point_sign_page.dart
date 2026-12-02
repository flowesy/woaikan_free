import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../widgets/aikan_point_icon.dart';
import '../../widgets/app_toast.dart';
import '../invite/invite_page.dart';
import 'point_api.dart';
import 'point_detail_page.dart';
import 'point_level.dart';
import 'point_level_page.dart';
import 'point_task_cards.dart';
import 'point_tasks_page.dart';

/// 任务中心（原「签到中心」）。
///
/// 我的页原来把「余额卡 + 任务列表」都摊在首页，占了将近一屏半。
/// 2026-11-24 改成：我的页只留一条金色横幅当入口，签到、任务、明细都收到这一页。
///
/// 2026-11-25 两处调整：
///  - 改名「任务中心」。页里装的是签到 + 两类任务，叫签到中心名不副实。
///  - 等级进度条搬去等级中心，这里只在余额右侧留一颗可点的 Lv 胶囊。
///
/// 任务分两块：**一次任务**（终身一次，做完永远勾着）和**每日任务**（每天刷新）。
/// 混在一列会让「今日 N/M」这个计数器失真——把终身任务算进"今日"，第二天就归零。
///
/// 一页到底而不是拆成三页：用户进来就是「签到 → 看还能赚什么 → 看刚才到账没有」，
/// 拆开每步都要跳一次，收益为零。
///
/// 2026-11-25 再调：一次任务在这里收成**一行折叠条**（右侧 `1/2` + 查看全部），
/// 点进去是「全部任务」二级页，三块任务全排。首页留给每天都会做的事——
/// 两条终身任务占了首屏两张卡的位置，而用户实际上只做一次。
/// 折叠条不额外查库：二级页复用首页这份任务与明细。
///
/// 返回时把最新的 [PointSummary] 带给我的页——不然用户在这里签完退回去，
/// 头部那个胶囊还是「签到」，看着像没签成。
class PointSignPage extends StatefulWidget {
  const PointSignPage({super.key});

  static Route<PointSummary> route() =>
      MaterialPageRoute(builder: (_) => const PointSignPage());

  @override
  State<PointSignPage> createState() => _PointSignPageState();
}

class _PointSignPageState extends State<PointSignPage> {
  PointSummary _summary = PointSummary.empty;
  List<PointTask> _tasks = const [];
  List<PointLog> _logs = const [];
  bool _loading = true;
  bool _signing = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 「邀请好友」那一行点进来的入口。
  ///
  /// 回来后重拉一次：刚认领或刚分享出去，今日计分次数与任务进度都会变，
  /// 不刷的话那一行还挂着「去邀请」。
  Future<void> _openInvite() async {
    await Navigator.of(context).push(InvitePage.route());
    if (!mounted) return;
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _error = '');
    try {
      final r = await Future.wait([
        PointApi.summary(),
        PointApi.tasks(),
        PointApi.logs(limit: 3),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = r[0] as PointSummary;
        _tasks = r[1] as List<PointTask>;
        _logs = (r[2] as PointLogPage).items;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败，下拉重试';
      });
    }
  }

  Future<void> _signIn() async {
    if (_signing || _summary.signedToday) return;
    setState(() => _signing = true);
    try {
      final s = await PointApi.signIn();
      if (!mounted) return;
      setState(() {
        _summary = s;
        _signing = false;
      });
      AppToast.show(
        context,
        '签到成功  +${s.todayPoints} ${BrandConfig.pointsShort}',
        tone: AppToastTone.success,
      );
      // 只补流水，不整页重拉：重拉会让任务卡闪一下，没必要。
      PointApi.logs(limit: 3).then((p) {
        if (mounted) setState(() => _logs = p.items);
      }).catchError((_) {});
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _signing = false);
      AppToast.show(context, e.message, tone: AppToastTone.error);
      // 409 = 今天已经签过（另一个端签的）。重拉一次把状态对齐。
      _load();
    } catch (_) {
      if (!mounted) return;
      setState(() => _signing = false);
      AppToast.show(context, '签到失败，请重试', tone: AppToastTone.error);
    }
  }

  void _pop() => Navigator.of(context).pop(_summary);

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // 拦下返回，把签到后的最新余额带回我的页。
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _pop();
      },
      child: Scaffold(
        backgroundColor: AppColors.page,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          titleSpacing: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new, size: 18),
            color: AppColors.textPrimary,
            onPressed: _pop,
          ),
          title: const Text(
            '任务中心',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
            : _error.isNotEmpty
                ? _buildError()
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                      children: [
                        _buildSignCard(),
                        const SizedBox(height: 12),
                        if (dailyTasksOf(_tasks).isNotEmpty) ...[
                          DailyTaskCard(tasks: _tasks, onInvite: _openInvite),
                          const SizedBox(height: 12),
                        ],
                        if (onceTasksOf(_tasks).isNotEmpty) ...[
                          _buildOnceCollapsed(),
                          const SizedBox(height: 12),
                        ],
                        RecentLogCard(
                          logs: _logs,
                          // 明细页自己查库（它要支持翻页与筛选），这里只给入口。
                          onSeeAll: () => Navigator.of(context)
                              .push(PointDetailPage.route()),
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _error,
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          TextButton(onPressed: _load, child: const Text('重新加载')),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 签到卡

  /// 深棕底 + 金色强调。
  ///
  /// 为什么不用整片金色：积分页整块金在手机大屏上像理财广告，
  /// 而且页面主色是紫，一大片金会打架。深棕把金衬出来，数字最清楚，
  /// 也继续承担「压住页面重心」——原来那张深紫卡就是这个作用，只换了色系。
  Widget _buildSignCard() {
    final signed = _summary.signedToday;
    final streak = _summary.streakDay;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.goldDark,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AikanPointIcon(color: AppColors.gold, size: 14),
              const SizedBox(width: 6),
              Text(
                '${BrandConfig.pointsName}余额',
                style: TextStyle(
                  fontSize: 11.5,
                  color: AppColors.gold.withValues(alpha: 0.62),
                ),
              ),
              const Spacer(),
              if (streak > 0)
                Text(
                  '已连续签到 $streak 天',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.gold.withValues(alpha: 0.52),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    BrandConfig.amount(_summary.balance),
                    style: const TextStyle(
                      fontSize: 31,
                      height: 1,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.8,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    BrandConfig.pointsName,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.gold.withValues(alpha: 0.58),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              _buildLevelBadge(),
            ],
          ),
          const SizedBox(height: 16),
          _buildWeek(),
          // 等级进度条已搬去等级中心（点余额右侧的 Lv 胶囊进入）。
          // 这里删掉后卡片矮了一截，签到按钮上移，签到这件事更直接。
          const SizedBox(height: 13),
          _buildSignButton(signed),
        ],
      ),
    );
  }

  /// 七天日历：已签=实心金+勾，今天=金描边+分值，未来=压暗。
  ///
  /// 只给分母不给分子的进度条没有意义，所以这里把每一档的分值都摆出来——
  /// 用户能看到「再签两天就从 8 跳到 10」，这比一句「连续签到有奖励」有用。
  Widget _buildWeek() {
    final days = _summary.signRules.isEmpty ? 7 : _summary.signRules.length;
    final p = signProgress(_summary, days);

    return Row(
      children: [
        for (var d = 1; d <= days; d++) ...[
          if (d > 1) const SizedBox(width: 5),
          Expanded(
            child: _dayCell(
              d,
              signed: d <= p.signedCount,
              today: d == p.todayIndex,
            ),
          ),
        ],
      ],
    );
  }

  Widget _dayCell(int day, {required bool signed, required bool today}) {
    final pts = _summary.pointsOfDay(day);

    // 已签格：金底 + 勾。今天未签：深棕底 + 金描边 + 分值。未来：深棕底 + 暗金分值。
    final Color bg;
    final Color fg;
    Border? border;
    if (signed) {
      bg = AppColors.gold;
      fg = AppColors.goldInk;
    } else {
      bg = AppColors.goldDarkSoft;
      fg = today
          ? AppColors.gold
          : AppColors.gold.withValues(alpha: 0.38);
      if (today) {
        border = Border.all(color: AppColors.gold.withValues(alpha: 0.85));
      }
    }

    final labelColor = signed
        ? AppColors.gold.withValues(alpha: 0.72)
        : today
            ? AppColors.gold
            : AppColors.gold.withValues(alpha: 0.34);

    return Column(
      children: [
        Container(
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            border: border,
            borderRadius: BorderRadius.circular(8),
          ),
          child: signed
              ? const Icon(Icons.check, size: 15, color: AppColors.goldInk)
              : Text(
                  '$pts',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
        ),
        const SizedBox(height: 4),
        Text(
          today ? '今天' : '$day天',
          style: TextStyle(fontSize: 9.5, color: labelColor),
        ),
      ],
    );
  }

  /// 余额右侧的等级胶囊：可点，进等级中心。
  ///
  /// 用透明底 + 金描边而不是实心金：它紧挨着下方那颗金色签到按钮，
  /// 两个实心块会互相抢；描边同时把"这是能点的"说出来。
  ///
  /// 颜色固定金色，不跟档位走。深棕底上十档色里的浅蓝、浅绿都会发灰，
  /// 反而分不出高低——档位色留给浅底的我的页和等级中心。
  Widget _buildLevelBadge() {
    final earned = _summary.earnedAuto;
    // 老后端不下发 earnedAuto：不画，而不是画一个假的 Lv.1。
    if (earned == null) return const SizedBox.shrink();
    final lv = levelOf(earned);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(PointLevelPage.route(earned)),
      child: Container(
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.gold.withValues(alpha: 0.55)),
        ),
        child: Text(
          'Lv.$lv',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: AppColors.gold,
          ),
        ),
      ),
    );
  }

  Widget _buildSignButton(bool signed) {
    if (signed) {
      return Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.goldDarkSoft,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Text(
          '今日已签 · 明天 +${_summary.nextPoints}',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: AppColors.gold.withValues(alpha: 0.72),
          ),
        ),
      );
    }

    return SizedBox(
      height: 40,
      width: double.infinity,
      child: Material(
        color: AppColors.gold,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: _signing ? null : _signIn,
          child: Center(
            child: Text(
              _signing
                  ? '签到中…'
                  : '签到领 ${_summary.nextPoints} ${BrandConfig.pointsShort}',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.goldInk,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------- 一次任务折叠条

  /// 一次任务收成一行：标题 + 终身一次说明 + 完成度 `1/2` + 查看全部。
  ///
  /// 首页不再摊开两条终身任务（设置头像 / 完善资料）的明细：
  /// 它们占掉两张卡的位置，而用户一辈子只做一次。整行可点，进二级页看全量。
  Widget _buildOnceCollapsed() {
    final list = onceTasksOf(_tasks);
    final done = list.where((t) => t.finished).length;

    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
        onTap: _openAllTasks,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: const Color(0xFFF3EFFE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.task_alt,
                  size: 16,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '一次任务',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '终身一次，做完不再重复计分',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              _onceProgress(done, list.length, allDone: done == list.length),
              const SizedBox(width: 4),
              const Text(
                '查看全部',
                style: TextStyle(fontSize: 11.5, color: AppColors.primary),
              ),
              const Icon(
                Icons.chevron_right,
                size: 15,
                color: AppColors.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 完成度胶囊：未完成金描边、全部完成金实心。
  ///
  /// 用金色而不是主色紫：它和签到、余额是同一件事（赚点数），
  /// 紫色在这页只留给任务图标。
  Widget _onceProgress(int done, int total, {required bool allDone}) {
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: allDone ? AppColors.gold : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppColors.gold.withValues(alpha: allDone ? 1.0 : 0.55),
        ),
      ),
      child: Text(
        '$done/$total',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: allDone ? AppColors.goldInk : AppColors.goldDeep,
        ),
      ),
    );
  }

  /// 进「全部任务」二级页。任务与明细原样带过去，二级页不再查库。
  void _openAllTasks() {
    Navigator.of(context).push(
      PointTasksPage.route(
        tasks: _tasks,
        logs: _logs,
        onChanged: (s) {
          if (!mounted) return;
          setState(() {
            _summary = s.summary;
            _tasks = s.tasks;
            _logs = s.logs;
          });
        },
      ),
    );
  }
}

/// 日历上「已签几格」与「今天在第几格」。
///
/// 单独抽成顶层函数，是因为这段最容易算错，而它只跟数字有关、跟界面无关：
/// 脱离 widget 就能把几种边界直接测掉（连签 9 天、已签与未签、从未签过）。
///
/// 规则：
///  - 未签时「今天」那格不算已签，所以已签数比 streakDay 少一档；
///  - 已签时今天就在最后一格已签的位置，不额外高亮；
///  - 超过天数一律封顶，不让索引越界——第 8 天仍然停在第 7 格。
({int signedCount, int todayIndex}) signProgress(PointSummary s, int days) {
  if (days <= 0) return (signedCount: 0, todayIndex: 0);

  final signedCount = s.signedToday
      ? s.streakDay.clamp(0, days)
      : s.streakDay.clamp(0, days - 1);
  final todayIndex = s.signedToday ? signedCount : signedCount + 1;
  return (signedCount: signedCount, todayIndex: todayIndex);
}
