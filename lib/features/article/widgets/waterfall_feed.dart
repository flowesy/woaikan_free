import 'package:flutter/material.dart';

import '../article_models.dart';
import 'feed_tile.dart';

/// 双列瀑布流。
///
/// 规则只有一条：**下一张放进当前较矮的那列**。
/// 不引第三方瀑布流包 —— 三十行能写完，多一个依赖就多一个跟着 Flutter
/// 版本升级的负担。
///
/// 2026-11-16 第二轮：曾改成「每两条一行」的行对齐排法（为了视觉顺序严格），
/// 用户实机反馈不好看，已经改回来。现在：
///
/// - 封面按原图比例（见 `FeedTile`），两列高矮错落，才是瀑布流的样子；
/// - 数据顺序仍然严格按服务端 `published_at DESC, id DESC` —— 取数据的顺序
///   没变，只是布局时按列高分配，所以逐列扫会有跳序，这是瀑布流的固有属性；
/// - 第一屏前几条仍然是从新到旧依次填入，用户看到的「最新的在最上面」成立。
class WaterfallFeed extends StatelessWidget {
  const WaterfallFeed({
    super.key,
    required this.items,
    required this.onTap,
    this.onAvatarTap,
    this.padding = 12,
    this.gap = 10,
  });

  final List<ArticleItem> items;
  final void Function(ArticleItem item) onTap;

  /// 点卡片上的头像。为空时头像不可点（老调用方不受影响）。
  final void Function(ArticleItem item)? onAvatarTap;
  final double padding;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final colWidth = (constraints.maxWidth - padding * 2 - gap) / 2;
        final left = <ArticleItem>[];
        final right = <ArticleItem>[];
        var leftH = 0.0;
        var rightH = 0.0;

        for (final item in items) {
          final h = FeedTile.estimateHeight(item, colWidth) + gap;
          if (leftH <= rightH) {
            left.add(item);
            leftH += h;
          } else {
            right.add(item);
            rightH += h;
          }
        }

        Widget column(List<ArticleItem> list) {
          return SizedBox(
            width: colWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in list)
                  Padding(
                    padding: EdgeInsets.only(bottom: gap),
                    child: FeedTile(
                      item: item,
                      width: colWidth,
                      onTap: () => onTap(item),
                      onAvatarTap: onAvatarTap == null
                          ? null
                          : () => onAvatarTap!(item),
                    ),
                  ),
              ],
            ),
          );
        }

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: padding),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              column(left),
              SizedBox(width: gap),
              column(right),
            ],
          ),
        );
      },
    );
  }
}
