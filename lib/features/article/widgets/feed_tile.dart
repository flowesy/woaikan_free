import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/image_url.dart';
import '../../../widgets/avatar_image.dart';
import '../../../widgets/disk_image.dart';
import '../article_models.dart';

/// 瀑布流里的一张卡片。
///
/// 封面按原图宽高比显示（限 0.62–1.75，防止一条竖长图占满整屏）。
/// 宽高必须来自服务端：等图片加载完再量高度，整列会在滚动中不停跳动。
///
/// 2026-11-16 第二轮：曾短暂改成固定 3:4 配「每两条一行」的行对齐排法，
/// 用户实机反馈不好看，已恢复原图比例 + 瀑布流。
/// 数据顺序仍然严格按 `published_at DESC`，只是布局上跟着列高走。
class FeedTile extends StatelessWidget {
  const FeedTile({
    super.key,
    required this.item,
    required this.width,
    required this.onTap,
    this.onAvatarTap,
  });

  final ArticleItem item;
  final double width;
  final VoidCallback onTap;

  /// 点头像。目前作者主页还没做，所以是 null；
  /// 等主页做出来，在这里调 `ImageDiskCache.invalidate(...)` 就能实现
  /// 「点了才刷新头像」。
  final VoidCallback? onAvatarTap;

  /// 封面高度上限：竖长图不能无限高，否则一条就占满一屏。
  static const double _maxRatio = 1.75;
  static const double _minRatio = 0.62;

  /// 纯文字帖的卡片比例（高 = 宽 × 1.25）。
  ///
  /// 为什么不是 3:4：3:4 会让文字卡比同屏的图片卡还高，而且 40 字的标题
  /// 用不上那么多竖向空间，下半张会空。4:5 正好放下 5 行 16sp。
  static const double _textCardRatio = 1.25;

  /// 这张卡是不是「纯文字帖」。
  ///
  /// 三个条件缺一不可：
  ///   - 没有封面：有封面就照常显示图片，哪怕媒体数算错了；
  ///   - 媒体数为 0：**有一张图或一个视频就不做文字卡**。图片帖只要有图，
  ///     服务端 `resolveCover` 一定会给封面（最后会兜到「第一张 ready 的图」），
  ///     所以「无封面 + 媒体数 > 0」实际只可能是视频截帧失败，那种情况
  ///     该显示灰块 + 播放角标，不能变成一张文字卡；
  ///   - 不是视频：媒体数是发布时服务端自己数的，视频恒 ≥ 1，这条是防脏数据的。
  ///
  /// 媒体数用服务端算的值，不看 `articleType` 之外的任何东西——
  /// 帖子以后编辑加了图，封面就有了，这里自动变回图片卡，不需要额外标记。
  static bool isTextCard(ArticleItem item) =>
      item.coverUrl.isEmpty && item.mediaCount == 0 && !item.isVideo;

  double get coverHeight {
    final r = item.aspectRatio.clamp(_minRatio, _maxRatio);
    return width / r;
  }

  /// 估算卡片总高度（封面 + 标题两行 + 作者行），给瀑布流算「进哪一列」用。
  /// 不需要精确，只要高的图排在高位这个相对关系对就行。
  ///
  /// ⚠️ 文字卡必须在这里单独算，而且要和 [build] 里的实际高度对得上：
  /// 只改渲染不改这里，卡片会进错列，滚动时整页轻微跳。
  static double estimateHeight(ArticleItem item, double colWidth) {
    if (isTextCard(item)) return colWidth * _textCardRatio + 40;
    final r = item.aspectRatio.clamp(_minRatio, _maxRatio);
    return colWidth / r + 74;
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final textCard = isTextCard(item);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 纯文字帖没有封面，用卡片本身把标题画出来；
          // 其余情况照旧按封面的原图比例出图。
          if (textCard)
            _TextCard(item: item, width: width)
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: width,
                height: coverHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _Cover(
                      item: item,
                      // 按列宽解码，别把 800 宽的图整张塞进内存。
                      cacheWidth: (width * dpr).round(),
                    ),
                    if (item.isVideo) const _PlayBadge(),
                    if (item.isPrivate) const _PrivateBadge(),
                    // 只有作者在自己主页看得到（feed 带 includeOwnPending），
                    // 别人刷不到这两种状态。放左上，避开右上的播放/仅自己角标。
                    if (item.status == 'pending' || item.status == 'rejected')
                      _ReviewBadge(rejected: item.status == 'rejected'),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 7),
          // 文字卡的标题已经画在卡里了，卡下再写一遍就是同一句出现两次。
          if (!textCard) ...[
            Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Row(
            children: [
              GestureDetector(
                onTap: onAvatarTap,
                child: AvatarImage(
                  url: item.authorAvatar,
                  size: 16,
                  name: item.authorName,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  item.authorName.isEmpty ? '匿名用户' : item.authorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              // 圈名标签。卡片上的位置很紧，所以只给到 4 个字宽，
              // 再长就省略——它的作用是「让人知道帖子有归属」，
              // 不是把圈名完整展示出来，完整的那份在详情页。
              if (item.hasCircle) ...[
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 50),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3EFFE),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      item.circleName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.5,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}

/// 纯文字帖的卡片：没有封面，就把标题本身画成封面。
///
/// 为什么不做成「把文字渲染成一张图存在服务器」：那样改标题就得重新出图、
/// 覆盖对象存储、还要管旧图清理；现在这样每次现画，标题一改刷新就变。
///
/// 底色**不写进数据库**，按帖子 id 从五套里取：同一篇永远同色，
/// 编辑标题也不会换色，相邻两篇大概率不同色。
class _TextCard extends StatelessWidget {
  const _TextCard({required this.item, required this.width});

  final ArticleItem item;
  final double width;

  /// 五套「浅底 + 深字」。
  ///
  /// 为什么不用抖音那种深底白字：抖音是全屏一条，深色块塞进双列小卡里
  /// 会像一块广告位；而且全 App 是浅色，突然来一张深卡很突兀。
  static const List<(Color, Color)> _palettes = [
    (Color(0xFFF2EDFE), Color(0xFF4A2E8F)), // 淡紫（主色系）
    (Color(0xFFE7F4EE), Color(0xFF1F5C46)), // 淡绿
    (Color(0xFFFCF0E3), Color(0xFF7A4A15)), // 淡橙
    (Color(0xFFE9F0FC), Color(0xFF1E4A78)), // 淡蓝
    (Color(0xFFFAEDF2), Color(0xFF7C2C49)), // 淡粉
  ];

  /// 按字数反推字号，**不是按档位写死字号**。
  ///
  /// 写死档位的后果在第一版预览里就很明显：「测试评论艾特」6 个字用 26sp
  /// 一行只放得下 5 字，断成「测试评论艾 / 特」，最后一行孤零零一个字。
  /// 中文没有词边界，只能靠「让每行放得下几个字」倒过来定字号。
  ///
  /// 但这个「算」只是**起点**：汉字实际宽度随字体、字重、标点浮动
  /// （第二版预览里 12 个字算出来该是 6+6，实际只放下 5 个字，第二行被省略号吃了）。
  /// 所以算完必须用 [TextPainter] 实测，放不下就一档一档往下缩，直到真的放得下。
  static (double, int) _typography(
    String text,
    double usableW,
    double usableH,
  ) {
    const maxSize = 26.0;
    const minSize = 14.0;
    const lineHeight = 1.4;
    final n = text.runes.length;

    // 字数越少越希望一行放完，这样短标题才有「大字」的气势。
    // 上限 40 字（服务端 MaxTitleRunes）：6 行 × 每行 7 字 = 42，放得下。
    final maxRows = n <= 6
        ? 1
        : n <= 12
            ? 2
            : n <= 18
                ? 3
                : n <= 26
                    ? 4
                    : n <= 34
                        ? 5
                        : 6;

    // 字号有上限，所以每行至少要放得下这么多字，否则 6 个字会算出 60sp。
    final minPerLine = (usableW / maxSize).ceil();
    var perLine = (n / maxRows).ceil();
    if (perLine < minPerLine) perLine = minPerLine;

    while (perLine <= n) {
      final rows = (n / perLine).ceil();
      final lastLine = n - (rows - 1) * perLine;
      // 最后一行至少 3 个字（perLine 本来就更小时就放宽到整个 perLine），
      // 否则就多放一个字再试，避免结尾孤零零一个字。
      final wanted = perLine >= 4 ? 3 : perLine;
      if (rows <= maxRows && lastLine >= wanted) break;
      perLine++;
    }

    final rows = (n / perLine).ceil();
    // 两个上限都要满足：每行放得下 perLine 个字，且 rows 行不顶破卡片高度。
    // 只看宽度的话，35 个字用 6 行会把卡撑出界。
    final byWidth = usableW / perLine;
    final byHeight = usableH / (rows * lineHeight);
    var size = (byWidth < byHeight ? byWidth : byHeight)
        .floorToDouble()
        .clamp(minSize, maxSize);

    // 实测兜底：这是唯一不靠猜字宽的地方。通常一次就过。
    while (size > minSize) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: size,
            height: lineHeight,
            fontWeight: FontWeight.w600,
          ),
        ),
        maxLines: maxRows,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: usableW);
      if (!tp.didExceedMaxLines) break;
      size -= 1;
    }

    return (size, maxRows);
  }

  @override
  Widget build(BuildContext context) {
    final cardHeight = width * FeedTile._textCardRatio;
    final title = item.title.isEmpty ? '无标题' : item.title;
    final (size, maxLines) = _typography(title, width - 28, cardHeight - 28);

    // 极短标题（6 字以内）居中，像一张金句卡；长标题左对齐，跟正文一样从
    // 左边起。两个字左对齐会在右边留一大片空，看着像没排完版。
    final centered = title.runes.length <= 6;

    final (bg, fg) = _palettes[item.id % _palettes.length];

    return Container(
      width: width,
      height: cardHeight,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Align(
              alignment: centered ? Alignment.center : Alignment.centerLeft,
              child: Text(
                title,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                textAlign: centered ? TextAlign.center : TextAlign.start,
                style: TextStyle(
                  fontSize: size,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
          ),
          if (item.isPrivate) const _PrivateBadge(),
        ],
      ),
    );
  }
}

/// 封面。没有封面时不留白屏，用一个安静的占位——
/// 视频截帧失败、老数据都可能走到这里。
class _Cover extends StatelessWidget {
  const _Cover({required this.item, required this.cacheWidth});

  final ArticleItem item;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    if (item.coverUrl.isEmpty) {
      return Container(
        color: const Color(0xFFF0EDF8),
        alignment: Alignment.center,
        child: Icon(
          item.isVideo ? Icons.play_circle_outline : Icons.image_outlined,
          size: 30,
          color: AppColors.primary.withValues(alpha: 0.35),
        ),
      );
    }
    return AppImage(
      // 800 宽的缩略图，不是原图。原图动辄 3–5MB，一屏六张就是几十兆。
      url: ImageUrl.feed(item.coverUrl),
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      placeholderColor: const Color(0xFFF3F1F9),
    );
  }
}

class _PlayBadge extends StatelessWidget {
  const _PlayBadge();

  @override
  Widget build(BuildContext context) {
    // 参考图里视频角标是**右上角一个半透明小三角**，不是带文字的胶囊。
    // 放在右上而不是右下：右下会和「仅自己可见」角标抢位置。
    return Positioned(
      right: 8,
      top: 8,
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.32),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: const Icon(
          Icons.play_arrow_rounded,
          size: 15,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _PrivateBadge extends StatelessWidget {
  const _PrivateBadge();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 8,
      top: 8,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Text(
          '仅自己',
          style: TextStyle(
            fontSize: 10,
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}


/// 卡片左上角的审核态角标。
class _ReviewBadge extends StatelessWidget {
  const _ReviewBadge({required this.rejected});

  final bool rejected;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 8,
      top: 8,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: rejected
              ? const Color(0xCCB4283C)
              : const Color(0xCCB26A00),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          rejected ? '已驳回' : '审核中',
          style: const TextStyle(
            fontSize: 10.5,
            color: Colors.white,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
