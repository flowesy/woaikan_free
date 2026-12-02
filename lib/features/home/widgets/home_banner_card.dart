import 'package:flutter/material.dart';

import '../../../core/image_url.dart';
import '../../../widgets/disk_image.dart';
import '../home_banner.dart';

/// 首页分组横幅。
///
/// 尺寸口径（2026-11-19 需求方定）：满宽、左右各留 12（与瀑布流的两列
/// 外边距对齐）、**2.35 : 1**。12 而不是 0：贴到屏幕边缘会和上面的
/// 标签栏、下面的卡片都对不齐，看着像一张没画完的图。
///
/// 只有一张，所以没有 PageView、没有指示点 —— 这也顺手避掉了
/// 「横幅横滑和 TabBarView 抢手势」那个坑。
class HomeBannerCard extends StatelessWidget {
  const HomeBannerCard({super.key, required this.banner, required this.onTap});

  /// 宽高比。约 2.4:1，需求方给的参考图就是这个比例。
  static const double aspectRatio = 2.35;

  /// 与瀑布流 `padding: 12` 保持一致。
  static const double sidePadding = 12;

  final HomeBanner banner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return Padding(
      // 2026-11-21 压缩：上 10 → 6，让横幅更贴近筛选条/标签栏。
      padding: const EdgeInsets.fromLTRB(sidePadding, 6, sidePadding, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final img = ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: w,
              height: w / aspectRatio,
              child: AppImage(
                // 按屏宽裁到 1080，别把 4000 宽的原图整张塞进来
                url: ImageUrl.banner(banner.imageUrl),
                fit: BoxFit.cover,
                cacheWidth: (w * dpr).round(),
                placeholderColor: const Color(0xFFF1EEFA),
              ),
            ),
          );

          // 没配跳转时不给点击：点了有涟漪却没反应，比不能点更像坏了。
          if (!banner.canTap) return img;
          return GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: img,
          );
        },
      ),
    );
  }
}
