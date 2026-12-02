import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/circle_asset_cache.dart';
import '../../../widgets/disk_image.dart';
import 'circle_models.dart';

/// 小圈子图标：圆角方形，没填图时显示名称首字。
///
/// **为什么是圆角方形不是正圆**：正圆是头像的语言。圈子图标做成圆，
/// 用户第一眼会以为那是个人，点进去才发现是分类。
/// 圆角方形 + 44dp 这个尺寸，在列表里跟头像一眼就能分开。
///
/// 首字颜色的逻辑：按 `id % 6` 从六组浅底深字里取。
/// 图标初期大概率是空的（由运营逐张手填 URL），如果所有占位都是同一个紫，
/// 12 个格子会像 12 个「加载中」；给点颜色变化，空状态也是成型的界面。
class CircleIcon extends StatelessWidget {
  const CircleIcon({
    super.key,
    required this.circle,
    this.size = 44,
    this.radius,
  });

  final CircleInfo circle;
  final double size;

  /// 圆角。默认按尺寸推算（约 0.32 倍），传了就按传的来。
  final double? radius;

  /// 六组浅底 + 深字。只够 12 个圈子循环两轮，视觉上已经足够不单调。
  static const List<(Color, Color)> _palette = <(Color, Color)>[
    (Color(0xFFEEEDFE), Color(0xFF534AB7)),
    (Color(0xFFFBEAF0), Color(0xFF993556)),
    (Color(0xFFE1F5EE), Color(0xFF0F6E56)),
    (Color(0xFFE6F1FB), Color(0xFF185FA5)),
    (Color(0xFFFAEEDA), Color(0xFF854F0B)),
    (Color(0xFFEAF3DE), Color(0xFF3B6D11)),
  ];

  double get _r => radius ?? size * 0.33;

  @override
  Widget build(BuildContext context) {
    if (!circle.hasIcon) {
      return _initialBlock();
    }
    return SizedBox(
      width: size,
      height: size,
      child: AppImage(
        url: circle.iconUrl,
        width: size,
        height: size,
        radius: _r,
        fit: BoxFit.cover,
        placeholderColor: const Color(0xFFF4F2FA),
        errorIcon: Icons.image_outlined,
        // 走独立目录：不参与 files/img 的 LRU，不会被首页封面挤掉。
        diskCache: CircleAssetCache.instance.cachedFileSync,
      ),
    );
  }

  Widget _initialBlock() {
    final pair = _palette[circle.id % _palette.length];
    final bg = pair.$1;
    final fg = pair.$2;

    // 首字取法：中文名取 1 个字；拉丁字母 / 数字开头（"AI 工具"、"3D 打印"）
    // 取前 2 个字符 —— 只显示一个孤零零的 "A" 看不出是什么。
    var initial = '·';
    if (circle.name.isNotEmpty) {
      final runes = circle.name.runes.toList();
      final take = runes.first < 128 && runes.length > 1 ? 2 : 1;
      initial = String.fromCharCodes(runes.take(take));
    }
    final multi = initial.runes.length > 1;

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(_r),
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * (multi ? 0.34 : 0.42),
          fontWeight: FontWeight.w600,
          color: fg,
          height: 1,
        ),
      ),
    );
  }
}

/// 小圈子的一格：白色卡片 + 左侧图标 + 右侧「名称 / 帖子数」两行。
///
/// **为什么是卡片，不是裸列表**（2026-11-18 改）：
/// 12 个图标直接铺在灰色页底上，没有边界，视线只能靠行距去分组，
/// 结果就是「又散又空」；给每一格一块白卡，2 列排下来是整齐的砖块，
/// 卡片本身就承担了分栏的职责，不需要再靠间距撑开。
///
/// 尺寸按视觉稿：卡片内边距 12、图标 48、名称 15/w600、帖子数 12。
class CircleCell extends StatelessWidget {
  const CircleCell({
    super.key,
    required this.circle,
    required this.onTap,
    this.iconSize = 48,
    this.flat = false,
    this.trailing,
  });

  final CircleInfo circle;
  final VoidCallback onTap;
  final double iconSize;

  /// true = 不画卡片底与阴影。发帖选圈面板本身是白底弹层，
  /// 再叠白卡会看不出边界，那边用扁平样式。
  final bool flat;

  /// 行尾附加件。发帖选圈面板用它挂「仅官方」的锁标，
  /// 表示这个圈子看得见但不能选。
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: flat
          ? const EdgeInsets.symmetric(vertical: 7)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        children: [
          CircleIcon(circle: circle, size: iconSize),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  circle.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: flat ? 14 : 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                    height: 1.15,
                  ),
                ),
                SizedBox(height: flat ? 4 : 5),
                Text(
                  circle.postCountLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: flat ? 11.5 : 12,
                    color: AppColors.textTertiary,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );

    if (flat) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: content,
      );
    }

    // 阴影色带一点紫（#1A1030），比纯黑柔和，灰底上不会显脏。
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x121A1030),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: content),
      ),
    );
  }
}
