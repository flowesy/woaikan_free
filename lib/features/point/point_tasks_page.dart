import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../invite/invite_page.dart';
import '../settings/settings_page.dart';
import 'point_api.dart';
import 'point_detail_page.dart';
import 'point_task_cards.dart';

/// 任务中心与全部任务页之间传的数据。
///
/// 二级页里点「去完成」跳到设置页，用户可能刚设了头像或补了资料：
/// 余额、等级、任务勾选、最近明细都会变。用一个 record 把三样一起带回首页，
/// 首页 setState 一次就同步了，不用再拉第二遍。
typedef TaskSnapshot = ({
  PointSummary summary,
  List<PointTask> tasks,
  List<PointLog> logs,
});

/// 全部任务（任务中心首页「一次任务」折叠条的二级页）。
///
/// 为什么把每日任务也写进来：用户点「查看全部」时想看的是**所有能赚的事**，
/// 只给他两条一次任务会像漏了一半。三块都排在这里，与首页同一套卡片。
///
/// **不再查库**：任务与明细由首页那次 `Future.wait` 一并取回，构造时传进来。
/// 多一次请求只会让这一页白屏一下，而内容首页已经拿到了。
class PointTasksPage extends StatefulWidget {
  const PointTasksPage({
    super.key,
    required this.tasks,
    required this.logs,
    required this.onChanged,
  });

  final List<PointTask> tasks;
  final List<PointLog> logs;

  /// 数据被刷新后通知首页（首页还在栈里，setState 立即生效）。
  final ValueChanged<TaskSnapshot> onChanged;

  static Route<void> route({
    required List<PointTask> tasks,
    required List<PointLog> logs,
    required ValueChanged<TaskSnapshot> onChanged,
  }) {
    return MaterialPageRoute(
      builder: (_) => PointTasksPage(
        tasks: tasks,
        logs: logs,
        onChanged: onChanged,
      ),
    );
  }

  @override
  State<PointTasksPage> createState() => _PointTasksPageState();
}

class _PointTasksPageState extends State<PointTasksPage> {
  late List<PointTask> _tasks = widget.tasks;
  late List<PointLog> _logs = widget.logs;

  /// 从设置页回来要重拉：用户可能刚设了头像或补了资料，
  /// 不刷的话这里还挂着「去完成」，余额、等级和最近明细也没跟着涨。
  ///
  /// 明细也要重拉：设完头像会多一条「设置头像 +50」的流水，
  /// 不拉的话回到首页那三条还是旧的，用户会以为分没到。
  /// 邀请任务那一行的入口，与任务中心首页同一处理：回来重拉。
  Future<void> _openInvite() async {
    await Navigator.of(context).push(InvitePage.route());
    if (!mounted) return;
    try {
      final r = await Future.wait([PointApi.summary(), PointApi.tasks()]);
      if (!mounted) return;
      final s = r[0] as PointSummary;
      final t = r[1] as List<PointTask>;
      setState(() => _tasks = t);
      widget.onChanged((summary: s, tasks: t, logs: _logs));
    } catch (_) {
      // 静默：刷新失败不该弹错，用户要的信息还在。
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(SettingsPage.route());
    if (!mounted) return;
    try {
      final r = await Future.wait([
        PointApi.summary(),
        PointApi.tasks(),
        PointApi.logs(limit: 3),
      ]);
      if (!mounted) return;
      final s = r[0] as PointSummary;
      final t = r[1] as List<PointTask>;
      final l = (r[2] as PointLogPage).items;
      setState(() {
        _tasks = t;
        _logs = l;
      });
      widget.onChanged((summary: s, tasks: t, logs: l));
    } catch (_) {
      // 静默：回来刷新失败不该弹错，用户要的信息还在。
    }
  }

  void _openLogs() {
    Navigator.of(context).push(PointDetailPage.route());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        title: const Text(
          '全部任务',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        children: [
          DailyTaskCard(tasks: _tasks, onInvite: _openInvite),
          const SizedBox(height: 12),
          OnceTaskCard(tasks: _tasks, onGo: _openSettings),
          const SizedBox(height: 12),
          RecentLogCard(logs: _logs, onSeeAll: _openLogs),
        ],
      ),
    );
  }
}
