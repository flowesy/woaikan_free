/// 任务中心的三张卡：每日任务 / 一次任务 / 最近明细。
///
/// 抽成独立文件，是因为**任务中心首页**与**全部任务二级页**要显示同样的三块，
/// 区别只有一处：首页把一次任务收成一行折叠条。复制一份样式意味着以后
/// 改字改色要改两遍，漏一处就出现两张长得不一样的卡。
///
/// 卡片只负责画，不查库、不导航（除了回调）：
/// 数据由页面一次 `Future.wait` 取回后传进来，二级页因此不用再发请求。
library;

import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import 'point_api.dart';
import 'point_task_catalog.dart';

/// 认不出的 code 直接滤掉：后端上新任务时老版本 App 不该崩，
/// 也不该显示一行没名字的空条目。
List<PointTask> knownTasks(List<PointTask> tasks) =>
    tasks.where((t) => metaOf(t.code) != null).toList(growable: false);

/// 终身一次的任务（设置头像、完善个人资料）。
List<PointTask> onceTasksOf(List<PointTask> tasks) =>
    knownTasks(tasks).where((t) => t.onceOnly).toList(growable: false);

/// 每天刷新的任务（发帖、视频、评论、关注）。
List<PointTask> dailyTasksOf(List<PointTask> tasks) =>
    knownTasks(tasks).where((t) => !t.onceOnly).toList(growable: false);

/// 每日任务卡。右上角分母只算每日任务——终身任务混进来会让
/// 「今日 N/M」第二天归零，用户会以为积分被清了。
class DailyTaskCard extends StatelessWidget {
  const DailyTaskCard({super.key, required this.tasks, this.onInvite});

  final List<PointTask> tasks;

  /// 「邀请好友」这一行的去完成入口。为 null 时该行与其它每日任务一样不可点。
  ///
  /// 每日任务默认不可点（任务是行为发生后的自动记账，做成可点会变成刷分口），
  /// 邀请是唯一的例外：它需要一个明确的去处，否则用户看完「+30」不知道去哪邀。
  final VoidCallback? onInvite;

  @override
  Widget build(BuildContext context) {
    final list = dailyTasksOf(tasks);
    if (list.isEmpty) return const SizedBox.shrink();
    final doneCount = list.where((t) => t.finished).length;

    return TaskCardShell(
      title: '每日任务',
      trailing: '今日 $doneCount/${list.length}',
      children: [for (final t in list) _DailyTaskRow(t, onInvite: onInvite)],
    );
  }
}

/// 一次任务卡。未完成时给「去完成」而不是只写一行名字——
/// 用户看到「设置头像 +50」第一反应是「在哪儿设」。
class OnceTaskCard extends StatelessWidget {
  const OnceTaskCard({super.key, required this.tasks, required this.onGo});

  final List<PointTask> tasks;
  final VoidCallback onGo;

  @override
  Widget build(BuildContext context) {
    final list = onceTasksOf(tasks);
    if (list.isEmpty) return const SizedBox.shrink();
    final doneCount = list.where((t) => t.finished).length;

    return TaskCardShell(
      title: '一次任务',
      trailing: '$doneCount/${list.length}',
      children: [for (final t in list) _OnceTaskRow(t, onGo: onGo)],
    );
  }
}

/// 最近明细卡。[limit] 为 0 表示不限（调用方已截好）。
class RecentLogCard extends StatelessWidget {
  const RecentLogCard({
    super.key,
    required this.logs,
    required this.onSeeAll,
    this.limit = 0,
  });

  final List<PointLog> logs;
  final VoidCallback onSeeAll;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final list = limit > 0 && logs.length > limit
        ? logs.sublist(0, limit)
        : logs;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 8),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '最近明细',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onSeeAll,
                child: const Row(
                  children: [
                    Text(
                      '查看全部',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.primary,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 15,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  '还没有记录',
                  style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
                ),
              ),
            )
          else
            for (final it in list) _LogRow(it),
        ],
      ),
    );
  }
}

/// 两张任务卡的公共外壳：标题 + 右上角计数 + 若干行。
class TaskCardShell extends StatelessWidget {
  const TaskCardShell({
    super.key,
    required this.title,
    this.trailing,
    required this.children,
  });

  final String title;
  final String? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              if (trailing != null)
                Text(
                  trailing!,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textTertiary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
  }
}

Widget _taskIcon(IconData icon) {
  return Container(
    width: 30,
    height: 30,
    decoration: BoxDecoration(
      color: const Color(0xFFF3EFFE),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(icon, size: 16, color: AppColors.primary),
  );
}

class _OnceTaskRow extends StatelessWidget {
  const _OnceTaskRow(this.task, {required this.onGo});

  final PointTask task;
  final VoidCallback onGo;

  @override
  Widget build(BuildContext context) {
    final meta = metaOf(task.code)!;
    final done = task.finished;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          _taskIcon(meta.icon),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meta.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  done
                      ? '已完成，不再重复计分'
                      : '限一次 · 完成得 ${task.points} ${BrandConfig.pointsShort}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (done)
            const Text(
              '已完成',
              style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
            )
          else
            _goButton(onGo),
        ],
      ),
    );
  }
}

/// 「去完成」：头像和资料都在设置页里改，一次跳到位。
Widget _goButton(VoidCallback onGo) {
  return SizedBox(
    height: 24,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onGo,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.gold, width: 0.8),
          ),
          child: const Center(
            widthFactor: 1,
            child: Text(
              '去完成',
              style: TextStyle(fontSize: 11, color: AppColors.goldDeep),
            ),
          ),
        ),
      ),
    ),
  );
}

class _DailyTaskRow extends StatelessWidget {
  const _DailyTaskRow(this.task, {this.onInvite});

  final PointTask task;
  final VoidCallback? onInvite;

  @override
  Widget build(BuildContext context) {
    final meta = metaOf(task.code)!;
    final done = task.finished;
    // 只有「邀请好友」这一行可点，其它每日任务保持不可点。
    final canGo = task.code == 'invite_user' && !done && onInvite != null;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: canGo ? onInvite : null,
      child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          _taskIcon(meta.icon),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meta.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  task.progressText.isEmpty
                      ? task.noteText
                      : '${task.noteText} · ${task.progressText}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (canGo) ...[
            Text(
              '+${task.points}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              height: 24,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.inviteSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.inviteLine),
              ),
              child: const Text(
                '去邀请',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inviteInk,
                ),
              ),
            ),
          ] else
            Text(
              done ? '已完成' : '+${task.points}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: done ? AppColors.textTertiary : AppColors.primary,
              ),
            ),
        ],
      ),
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow(this.log);

  final PointLog log;

  @override
  Widget build(BuildContext context) {
    final earn = log.isEarn;
    // 获得用金色（跟签到同一个来源感），消耗用中性灰——
    // 红色在中文语境里像「扣错了」，消耗是正常行为，灰更合适。
    final color = earn ? AppColors.goldDeep : AppColors.textSecondary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: earn ? AppColors.goldSoft : const Color(0xFFF1F1F1),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(reasonIcon(log.reason), size: 13, color: color),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  log.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  taskTimeText(log.createdAt),
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '${earn ? '+' : ''}${log.change}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// 今天 / 昨天 / 月-日。任务中心只看最近几条，不需要带年份。
String taskTimeText(DateTime t) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(t.year, t.month, t.day);
  final hm =
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  final diff = today.difference(d).inDays;
  if (diff == 0) return '今天 $hm';
  if (diff == 1) return '昨天 $hm';
  return '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} $hm';
}
