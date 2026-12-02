import 'package:flutter/material.dart';

import '../../app/theme.dart';
import 'point_level.dart';

/// 等级配色：十档，每 10 级一档。
///
/// 为什么不是 100 个颜色：100 档里相邻两级的差别肉眼分不出来，维护成本却是十倍。
/// 十档用**换色系**而不是同一颜色渐深，用户跨档时能一眼看出来；
/// 视觉重量逐档抬升，Lv.71 起从浅底深字翻成实色底，跨过 70 级有明显换挡感。
///
/// 金色不再独占：前八档是灰/青/玉/蓝/紫/珊瑚/琥珀/赤，金只留给第 9 档，
/// 这样"金=爱看点"仍然成立，等级的前八档与签到、横幅的金色彻底分开。
///
/// 色值集中在这一张表里，业务代码不许再写这些 hex。
class LevelTier {
  const LevelTier({
    required this.bg,
    required this.fg,
    this.border,
  });

  /// 胶囊底色。
  final Color bg;

  /// 胶囊文字色。
  final Color fg;

  /// 描边色。只有最高档用，做"镶边"的质感；其余为 null。
  final Color? border;
}

/// 下标即 [tierOf] 的返回值。
const List<LevelTier> kLevelTiers = <LevelTier>[
  // 0 · Lv.1-10 石：无彩，新人期不与金色横幅抢视线。
  LevelTier(bg: Color(0xFFF1EFE8), fg: Color(0xFF444441)),
  // 1 · Lv.11-20 青：第一档有色。
  LevelTier(bg: Color(0xFFE1F5EE), fg: Color(0xFF0F6E56)),
  // 2 · Lv.21-30 玉：饱和度上来，卡片上开始显眼。
  LevelTier(bg: Color(0xFF5DCAA5), fg: Color(0xFF04342C)),
  // 3 · Lv.31-40 钢蓝。
  LevelTier(bg: Color(0xFFB5D4F4), fg: Color(0xFF0C447C)),
  // 4 · Lv.41-50 晶紫：与页面主色同族但更淡，不抢主色。
  LevelTier(bg: Color(0xFFAFA9EC), fg: Color(0xFF26215C)),
  // 5 · Lv.51-60 珊瑚：从这里开始转暖。
  LevelTier(bg: Color(0xFFF0997B), fg: Color(0xFF4A1B0C)),
  // 6 · Lv.61-70 琥珀：第一个高饱和实色底。
  LevelTier(bg: Color(0xFFEF9F27), fg: Color(0xFF412402)),
  // 7 · Lv.71-80 赤：白字，视觉重量明显跳一级。
  LevelTier(bg: Color(0xFFA32D2D), fg: Color(0xFFFFFFFF)),
  // 8 · Lv.81-90 金：与爱看点同色，代表"熬到了金"。
  LevelTier(bg: AppColors.gold, fg: AppColors.goldInk),
  // 9 · Lv.91-100 黑金：最深底 + 亮金字 + 金描边，全站最贵的一档。
  LevelTier(
    bg: AppColors.goldDark,
    fg: Color(0xFFF5CE72),
    border: Color(0xFFF5CE72),
  ),
];

/// 取某一级的配色。越界等级夹到 1~100，不抛异常。
LevelTier tierStyleOf(int level) => kLevelTiers[tierOf(level)];
