import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import 'point_level.dart';
import 'point_level_style.dart';

/// 等级中心。
///
/// 等级原本只在签到页有一条进度条，信息量太少：看不到门槛、看不到附近几级、
/// 也看不出"再往上还有什么"。这一页把它补全，同时给"等级越高越好看"这件事
/// 一个能看全的地方。
///
/// 页面不发请求：等级只由 `earned_auto` 推导，进页时由调用方把那个数带进来。
/// 我的页和任务中心本来就握着最新的汇总，没必要再问一次后端。
class PointLevelPage extends StatelessWidget {
  const PointLevelPage({super.key, required this.earned});

  /// 任务累计获得（后端 `user_points.earned_auto`）。等级完全由它推导。
  final int earned;

  static Route<void> route(int earned) =>
      MaterialPageRoute(builder: (_) => PointLevelPage(earned: earned));

  @override
  Widget build(BuildContext context) {
    final lv = levelOf(earned);
    final next = nextLevelAt(lv);
    final gap = pointsToNextLevel(earned);

    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          color: AppColors.textPrimary,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          '等级',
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
          _buildHero(lv, next, gap),
          const SizedBox(height: 12),
          _buildGallery(lv),
          const SizedBox(height: 14),
          Center(
            child: Text(
              // 这句是必须的：等级看的是任务累计，不是余额。
              // 用户花掉爱看点后发现没掉级，会用这句话找答案。
              '按任务累计计算，消耗不降级',
              style: TextStyle(
                fontSize: 10.5,
                color: AppColors.textTertiary.withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 顶部卡

  Widget _buildHero(int lv, int next, int gap) {
    final maxed = next == 0;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        // 深棕固定不随档位变：它是签到卡、明细页共用的品牌锚点，
        // 每 10 级换一次底色会让这张卡变成另一个体系。
        color: AppColors.goldDark,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '当前等级',
            style: TextStyle(
              fontSize: 10.5,
              color: AppColors.gold.withValues(alpha: 0.62),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Lv.$lv',
                style: const TextStyle(
                  fontSize: 28,
                  height: 1,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.5,
                  color: AppColors.gold,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  maxed ? '已满级' : '距 Lv.${lv + 1} 还需 $gap',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: AppColors.gold.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: levelProgress(earned),
              minHeight: 4,
              backgroundColor: AppColors.goldDarkSoft,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.gold),
            ),
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              _heroStat('任务累计', BrandConfig.amount(earned)),
              _heroStat('本级门槛', BrandConfig.amount(levelMin(lv))),
              _heroStat('下一级', maxed ? '—' : BrandConfig.amount(next)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroStat(String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: AppColors.gold.withValues(alpha: 0.48),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(fontSize: 13.5, color: Color(0xFFF0E6D2)),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 等级一览

  Widget _buildGallery(int cur) {
    final levels = levelWindow(cur);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
            child: Row(
              children: [
                const Text(
                  '等级一览',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  '共 $kMaxLevel 级',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          for (final lv in levels) _galleryRow(lv, cur),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _galleryRow(int lv, int cur) {
    final on = lv == cur;
    final tier = tierStyleOf(lv);
    final status = lv < cur ? '已达成' : (lv == cur ? '当前等级' : '未达成');

    return Container(
      // 当前行用淡金底压一条：这是"你在哪"的标记，故意不用档位色——
      // 否则钢蓝标签 + 钢蓝底 + 钢蓝字，层次会糊成一片。
      color: on ? AppColors.goldSoft : null,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          Container(
            height: 18,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: tier.bg,
              borderRadius: BorderRadius.circular(9),
              border: tier.border == null
                  ? null
                  : Border.all(color: tier.border!, width: 0.8),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                'Lv.$lv',
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  color: tier.fg,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${BrandConfig.amount(levelMin(lv))} 分',
              style: TextStyle(
                fontSize: 12,
                fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                color: on ? AppColors.goldOnSoft : AppColors.textSecondary,
              ),
            ),
          ),
          Text(
            status,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
              color: on ? AppColors.goldDeep : AppColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}
