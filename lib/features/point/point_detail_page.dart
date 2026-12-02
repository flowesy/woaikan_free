import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import '../../widgets/aikan_point_icon.dart';
import '../market/order_detail_page.dart';
import '../market/withdraw_page.dart';
import 'point_api.dart';
import 'point_task_catalog.dart';

/// 爱看点明细：余额 + 流水。
///
/// 为什么余额和流水放同一页：用户看到数字的第一反应是「这些是怎么来的」，
/// 分两页会让他多点一次。顶部一块深色卡给余额和累计数，下面直接按日期排流水。
class PointDetailPage extends StatefulWidget {
  const PointDetailPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const PointDetailPage());

  @override
  State<PointDetailPage> createState() => _PointDetailPageState();
}

/// 流水筛选。全部 / 只看得 / 只看花。
enum _Filter { all, earn, spend }

class _PointDetailPageState extends State<PointDetailPage> {
  PointSummary _summary = PointSummary.empty;
  final List<PointLog> _items = [];
  String _cursor = '';
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  String _error = '';
  _Filter _filter = _Filter.all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final results = await Future.wait([
        PointApi.summary(),
        PointApi.logs(),
      ]);
      if (!mounted) return;
      final page = results[1] as PointLogPage;
      setState(() {
        _summary = results[0] as PointSummary;
        _items
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败，请下拉重试';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await PointApi.logs(cursor: _cursor);
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  List<PointLog> get _visible {
    switch (_filter) {
      case _Filter.earn:
        return _items.where((e) => e.isEarn).toList(growable: false);
      case _Filter.spend:
        return _items.where((e) => !e.isEarn).toList(growable: false);
      case _Filter.all:
        return _items;
    }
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
        title: Text(
          BrandConfig.pointsName,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
          : RefreshIndicator(
              onRefresh: _load,
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.pixels >= n.metrics.maxScrollExtent - 320) {
                    _loadMore();
                  }
                  return false;
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                  children: [
                    _buildBalanceCard(),
                    const SizedBox(height: 14),
                    _buildFilters(),
                    const SizedBox(height: 8),
                    if (_error.isNotEmpty)
                      _buildEmpty(_error)
                    else if (_visible.isEmpty)
                      _buildEmpty('还没有${BrandConfig.pointsName}记录')
                    else
                      ..._buildGroups(),
                    if (_loadingMore)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  /// 顶部余额卡：深棕金底，与签到页同一套语言。
  ///
  /// 2026-11-24 从深紫改成深棕金：积分相关的界面统一金色系，
  /// 用户从签到页点「查看全部」进来时不该换一套配色。
  Widget _buildBalanceCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: AppColors.goldDark,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AikanPointIcon(color: AppColors.gold, size: 15),
              const SizedBox(width: 7),
              Text(
                '当前余额',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.gold.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                BrandConfig.amount(_summary.balance),
                style: const TextStyle(
                  fontSize: 32,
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
                  fontSize: 12,
                  color: AppColors.gold.withValues(alpha: 0.58),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // 两格一左一右撑满卡宽。原来两个数字挤在左边，右半张卡全是空白，
          // 看着像内容没加载完。
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 标题写「任务累计获得」而不是「累计获得」：这一格只算用户自己
              // 挣的那部分（earned_auto），后台补偿不在里面。余额里有它，
              // 所以两格相加不等于余额，标题必须把范围说死。
              Expanded(
                child: _buildStat(
                  '任务累计获得',
                  BrandConfig.amount(_summary.earnedAuto ?? _summary.totalEarned),
                ),
              ),
              // 「总消耗」而不是「累计消耗」：与左边那格配对，
              // 一眼看出一个算自己挣的、一个算全部花出去。
              Expanded(
                child: _buildStat(
                  '总消耗',
                  BrandConfig.amount(_summary.totalSpent),
                  alignEnd: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// [alignEnd] 为真时整格靠右对齐，用于卡片最右那一列——
  /// 两格各占一半，右格的数字顶住卡片右内边距，卡宽才被用满。
  Widget _buildStat(String label, String value, {bool alignEnd = false}) {
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          textAlign: alignEnd ? TextAlign.right : TextAlign.left,
          style: TextStyle(
            fontSize: 11,
            color: AppColors.gold.withValues(alpha: 0.44),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          textAlign: alignEnd ? TextAlign.right : TextAlign.left,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ],
    );
  }

  Widget _buildFilters() {
    Widget chip(String label, _Filter value) {
      final on = _filter == value;
      return GestureDetector(
        onTap: () => setState(() => _filter = value),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? const Color(0xFFF3EFFE) : Colors.white,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
              color: on ? AppColors.primary : AppColors.textSecondary,
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        chip('全部', _Filter.all),
        const SizedBox(width: 8),
        chip('获得', _Filter.earn),
        const SizedBox(width: 8),
        chip('消耗', _Filter.spend),
      ],
    );
  }

  /// 按日期分组。同一天的多条放一张白卡里，组与组之间用小标题隔开。
  List<Widget> _buildGroups() {
    final groups = <String, List<PointLog>>{};
    for (final it in _visible) {
      groups.putIfAbsent(_dayLabel(it.createdAt), () => []).add(it);
    }

    final out = <Widget>[];
    groups.forEach((label, list) {
      out.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            color: AppColors.textTertiary,
          ),
        ),
      ));
      out.add(Container(
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(AppSizes.cardRadius),
        ),
        child: Column(
          children: [
            for (var i = 0; i < list.length; i++) ...[
              _buildRow(list[i]),
              if (i != list.length - 1)
                const Divider(
                  height: 0.6,
                  thickness: 0.6,
                  indent: 56,
                  color: Color(0xFFF2F2F2),
                ),
            ],
          ],
        ),
      ));
    });
    return out;
  }

  Widget _buildRow(PointLog it) {
    final earn = it.isEarn;
    final detail = it.detailText;
    final canOpen = (it.refType == 'order' || it.refType == 'withdrawal') &&
        it.refId > 0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: canOpen ? () => _openRef(it) : null,
      child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: earn ? const Color(0xFFF3EFFE) : const Color(0xFFF1F1F1),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              reasonIcon(it.reason),
              size: 16,
              color: earn ? AppColors.primary : AppColors.textTertiary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  it.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      _timeLabel(it.createdAt),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textTertiary,
                      ),
                    ),
                    if (canOpen) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.chevron_right,
                          size: 12, color: AppColors.textTertiary),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Text(
            BrandConfig.pointsSigned(it.change),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              // 获得用主色，消耗用中性灰：红色在中文语境里像「出错了」，
              // 花掉爱看点本身是正常行为，不该带警报感。
              color: earn ? AppColors.primary : AppColors.textSecondary,
            ),
          ),
        ],
      ),
      ),
    );
  }

  /// 订单/提现流水点开对应详情。查不到就留在明细页，不打断对账。
  Future<void> _openRef(PointLog it) async {
    final route = it.refType == 'order'
        ? OrderDetailPage.route(it.refId)
        : WithdrawPage.route();
    await Navigator.of(context).push(route);
  }

  Widget _buildEmpty(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 60),
      child: Center(
        child: Text(
          text,
          style: const TextStyle(fontSize: 13, color: AppColors.textTertiary),
        ),
      ),
    );
  }

  static String _dayLabel(DateTime t) {
    final now = DateTime.now();
    final d = DateTime(t.year, t.month, t.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return '今天';
    if (diff == 1) return '昨天';
    if (d.year == now.year) return '${t.month} 月 ${t.day} 日';
    return '${t.year} 年 ${t.month} 月 ${t.day} 日';
  }

  static String _timeLabel(DateTime t) {
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}
