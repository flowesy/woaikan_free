import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/circle_asset_cache.dart';
import '../../../widgets/disk_image.dart';
import 'circle_api.dart';
import 'circle_detail_page.dart';
import 'circle_icon.dart';
import 'circle_models.dart';

/// 广场 · 圈子。
///
/// 一屏三块：顶部大图（可空）+ 若干分组，每组标题加两列白色卡片。
///
/// 视觉口径（2026-11-18 按视觉稿重做，改之前先看）：
///
///  1. **小圈子是卡片，不是裸图标**。灰底上直接摆 12 组图标文字会「又散又空」，
///     白卡给了每格一个边界，2 列排下来自然成栏，不靠大间距撑版式。
///  2. **密度取中**。卡片内边距 12、图标 48、卡片间距 10、组间 26 ——
///     比「一屏塞两组」略松，但不至于一屏只看得到一个分组。
///  3. **首屏不用转圈，用骨架**。图标是十几张远端小图，预热要几百毫秒；
///     这期间转圈会让整页「空着等」，骨架则是「内容已经有了，图还没到」。
///  4. **图标淡入 200ms**。预热命中时是瞬间出现，没命中时若直接「啪」地
///     换上去，视觉上是一次闪白。淡入把它变成「渐显」。
class CirclePage extends StatefulWidget {
  const CirclePage({super.key, required this.topInset});

  /// 状态栏高度。TabBarView 铺满整屏（视频页要沉浸），
  /// 所以这一页得自己把内容推到顶部浮层下面。
  final double topInset;

  /// 浮层总高度：上下留白 8 + TabBar 45（Tab 42 + 指示条 3）。
  ///
  /// 2026-11-27 修正：原先写 58，漏算了指示条的 3dp。TabBar 的
  /// 实际高度取「Tab 高度 + indicatorWeight」，不是 Tab 的 42，
  /// 所以浮层是 61 而非 58。写小了 3dp 的后果是所有子页内容顶部有
  /// 3dp 压在白色浮层底下——平时那 3dp 是透明留白，看不出来；
  /// 商城页要在这条缝上画分隔线时才会发现线被浮层盖住。
  /// 与 square_page 的 _TopBar 保持一致，改一处要改两处。
  static const double topBarHeight = 61;

  /// 页面左右留白。banner、分组标题、卡片网格共用这一个值，
  /// 三者左边缘对齐才不会「越往下越缩进」。
  static const double pagePadding = 16;

  @override
  State<CirclePage> createState() => _CirclePageState();
}

class _CirclePageState extends State<CirclePage>
    with AutomaticKeepAliveClientMixin {
  CircleListData? _data;
  String _error = '';
  bool _loading = true;

  /// 三个板块都保活：切走再切回来不重新请求、不重新解码图片。
  /// TabBarView 默认会回收相邻以外的页，那样每次切回来都是「白一下再出图」。
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = await CircleApi.list();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
        _error = '';
      });
      // 预热与对齐一起做：缺的下载、不在这一批里的删掉。
      // 不 await —— 图片晚几百毫秒到没关系，界面不能等它。
      unawaited(CircleAssetCache.instance.syncTo(data.assetUrls));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '圈子加载失败，检查网络后重试';
      });
    }
  }

  Future<void> _refresh() async {
    try {
      final data = await CircleApi.list();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = '';
      });
      unawaited(CircleAssetCache.instance.syncTo(data.assetUrls));
    } catch (_) {
      if (!mounted) return;
      _toast('刷新失败，检查网络后重试');
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  void _openCircle(CircleInfo c) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => CircleDetailPage(circle: c)),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final top = widget.topInset + CirclePage.topBarHeight;

    if (_loading) {
      return ListView(
        padding: EdgeInsets.fromLTRB(
          CirclePage.pagePadding,
          top + 6,
          CirclePage.pagePadding,
          24,
        ),
        physics: const NeverScrollableScrollPhysics(),
        children: const [_CircleSkeleton()],
      );
    }
    if (_error.isNotEmpty || _data == null) {
      return _ErrorView(top: top, onRetry: _load);
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      color: AppColors.primary,
      child: CircleBoard(data: _data!, top: top, onTapCircle: _openCircle),
    );
  }
}

/// 圈子页的列表主体：大图 + 若干分组 + 底部提示。
///
/// 从 [CirclePage] 拆出来是为了**能在没有网络时也把它渲染出来**
/// （golden 截图用）。它不请求、不持状态，给什么画什么。
class CircleBoard extends StatelessWidget {
  const CircleBoard({
    super.key,
    required this.data,
    required this.top,
    required this.onTapCircle,
  });

  final CircleListData data;

  /// 顶部让位给浮层 TabBar 的高度。
  final double top;

  final void Function(CircleInfo) onTapCircle;

  @override
  Widget build(BuildContext context) {
    final groups = data.grouped;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        CirclePage.pagePadding,
        // +6：TabBar 底边到内容之间留一点气口，否则大图会贴在标签栏上。
        top + 6,
        CirclePage.pagePadding,
        32,
      ),
      // 内容不足一屏时也要能下拉刷新，所以垫一层 AlwaysScrollable。
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      children: [
        if (data.banners.isNotEmpty) _BannerCarousel(banners: data.banners),
        if (groups.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(
              child: Text(
                '还没有开放的小圈子',
                style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
              ),
            ),
          ),
        for (var i = 0; i < groups.length; i++) ...[
          _GroupHeader(
            title: groups[i].title,
            // 第一组跟在 banner 后面，间距给 20；后面各组之间 26，
            // 让「换组」比「换行」明显，但又不至于断开成一页页。
            topGap: i == 0 ? 20 : 26,
          ),
          _CircleGrid(items: groups[i].items, onTap: onTapCircle),
        ],
        const SizedBox(height: 22),
        const Center(
          child: Text(
            '发帖时选择一个小圈子，内容更容易被同好看到',
            style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
          ),
        ),
      ],
    );
  }
}

/// 顶部大图轮播。
///
/// 张数 = 接口实际返回的张数，最多 5 张（服务端两道闸拦着）。
/// 只有 1 张时仍然显示 1 个指示点 —— 不显示会让下方留白像没画完，
/// 显示「1/5」这类文字才是误导。
///
/// 指示点**压在图上**而不是垫在下方：垫在下方会多出一行高度，
/// 而且和下面的分组标题挤在一起，视觉上像两个同级标题。
class _BannerCarousel extends StatefulWidget {
  const _BannerCarousel({required this.banners});

  final List<CircleBanner> banners;

  @override
  State<_BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<_BannerCarousel> {
  late final PageController _ctrl = PageController();
  int _index = 0;

  /// 大图高度。16:9 在 360 宽屏上是 184，太高会把第一组挤下去；
  /// 152 大约是 2.1:1，横图裁掉上下也好看，而且一屏能露出第一组卡片。
  static const double _height = 152;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.banners.length;
    return SizedBox(
      height: _height,
      child: Stack(
        children: [
          Positioned.fill(
            child: PageView.builder(
              controller: _ctrl,
              itemCount: n,
              physics: const PageScrollPhysics().applyTo(
                const BouncingScrollPhysics(),
              ),
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, i) {
                final b = widget.banners[i];
                return GestureDetector(
                  // 一期的口径：只显示不跳转。
                  // 点击什么都不做（没有水波纹）比弹提示更安静，但大图是
                  // 很强的视觉焦点，点它没反应用户会以为卡了，所以给一句轻提示。
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('该功能暂未开放'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                  child: AppImage(
                    url: b.imageUrl,
                    height: _height,
                    fit: BoxFit.cover,
                    radius: 16,
                    placeholderColor: const Color(0xFFF1EEFA),
                    diskCache: CircleAssetCache.instance.cachedFileSync,
                  ),
                );
              },
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 10,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < n; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    width: i == _index ? 14 : 5,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(
                        alpha: i == _index ? 0.95 : 0.5,
                      ),
                      borderRadius: BorderRadius.circular(2),
                      // 白点落在浅色图上会消失，加一层极淡的投影兜底。
                      boxShadow: const [
                        BoxShadow(color: Color(0x33000000), blurRadius: 3),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 分组标题：一根 3.5×16 的紫色竖条 + 15.5/w700 标题。
///
/// 竖条比整块色带轻——12 个圈子被四个大色块切开会显得碎，
/// 一根竖条足够标记层级，又不抢卡片网格的注意力。
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, required this.topGap});

  final String title;
  final double topGap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: topGap, bottom: 12),
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 16,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// 两列小圈子卡片。手动两两一行而不是 GridView：
/// GridView 要给死高度，而这里的名称可能换行（超长省略）、
/// 卡片高度也不该由网格参数决定；两两一行让每行自己撑开。
class _CircleGrid extends StatelessWidget {
  const _CircleGrid({required this.items, required this.onTap});

  final List<CircleInfo> items;
  final void Function(CircleInfo) onTap;

  /// 卡片之间的缝。横向和纵向用同一个值，否则砖块看着不齐。
  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 2) {
      final left = items[i];
      final right = i + 1 < items.length ? items[i + 1] : null;
      if (i > 0) rows.add(const SizedBox(height: _gap));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: CircleCell(circle: left, onTap: () => onTap(left))),
            const SizedBox(width: _gap),
            Expanded(
              child: right == null
                  ? const SizedBox.shrink()
                  : CircleCell(circle: right, onTap: () => onTap(right)),
            ),
          ],
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}

/// 首屏骨架。形状照着真实内容画，不画抽象灰条 ——
/// 骨架的意义是「让你先看到版式」，抽象灰条反而更像坏了。
class _CircleSkeleton extends StatelessWidget {
  const _CircleSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget block(double w, double h, [double r = 6]) {
      return Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: const Color(0xFFEDEBF3),
          borderRadius: BorderRadius.circular(r),
        ),
      );
    }

    /// 骨架的卡片画成白色实体块：白块在灰底上的轮廓就是最终版式。
    Widget cell() {
      return Container(
        height: 72,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            block(48, 48, 16),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                block(54, 12),
                const SizedBox(height: 7),
                block(34, 9),
              ],
            ),
          ],
        ),
      );
    }

    Widget row() {
      return Row(
        children: [
          Expanded(child: cell()),
          const SizedBox(width: 10),
          Expanded(child: cell()),
        ],
      );
    }

    Widget group() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 26),
          Row(
            children: [
              block(3.5, 16, 2),
              const SizedBox(width: 8),
              block(66, 13),
            ],
          ),
          const SizedBox(height: 12),
          row(),
          const SizedBox(height: 10),
          row(),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        block(double.infinity, 152, 16),
        group(),
        group(),
      ],
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.top, required this.onRetry});

  final double top;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, top + 60, 16, 0),
      child: Column(
        children: [
          const Icon(Icons.cloud_off_rounded,
              size: 40, color: AppColors.textTertiary),
          const SizedBox(height: 12),
          const Text(
            '圈子加载失败',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '检查一下网络，然后重新试一次',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => onRetry(),
            child: const Text('重新加载'),
          ),
        ],
      ),
    );
  }
}
