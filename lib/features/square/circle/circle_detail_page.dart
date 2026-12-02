import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';
import '../../article/article_api.dart';
import '../../article/article_detail_page.dart';
import '../../article/article_models.dart';
import '../../article/video_page.dart';
import '../../article/widgets/waterfall_feed.dart';
import 'circle_api.dart';
import 'circle_icon.dart';
import 'circle_models.dart';

/// 小圈子详情。
///
/// 一期只做「看」：
///   真做的 —— 封面 / 图标 / 名称 / 帖子数 / 描述 / 推荐流；
///   只显示不做的 —— 置顶、精选、最新、回复、最热、获赞、加入圈子、签到、更多。
/// 后者的统一口径是「点了给一句该功能暂未开放」，不灰掉也不藏起来。
/// 藏起来会让人以为这个圈子没有这些功能；灰掉又要解释为什么灰。
///
/// **版面（2026-11-18 二次评审，按 `示例素材UI/圈子页/圈子详情.jpg`）**：
/// 头像、名称、帖子数、介绍、加入按钮全部压在封面图上，头部固定
/// `topInset + 210`，比上一版（封面 200 + 图下三块，合计 420 左右）矮一半，
/// 第一屏就能看到第一排帖子。
///
/// **封面图不再被放大裁切**：上一版用 `BoxFit.cover` 居中裁，运营传一张竖图
/// 就会被放大到只看见中间一条，看着像「图装不进去」。现在两层：
///   底层 = 同一张图放大 + 高斯模糊 + 压暗，负责把四周填满；
///   上层 = 原图 `contain`，保证整张图完整可见。
/// 固定高度这件事没变（见下），变的是「怎么把图放进这个固定高度里」。
///
/// **封面高度必须固定**（这条别改成「按图自适应」）：
/// 圈子封面由运营手填，长宽比各不相同。按比例撑开会出现
/// 4:3 的图被放得很大、长图又被压得很扁，同一屏里两个圈子的头部
/// 完全不是一个体量。
///
/// 数据流是「先用列表传过来的对象直接渲染，再静默刷新」：
/// 从圈子页点进来时那十几个字段已经在手上，先画出来，
/// 用户看不到二次转圈；只有从深链直接进来（没有对象）才会走加载态。
class CircleDetailPage extends StatefulWidget {
  const CircleDetailPage({super.key, required this.circle});

  final CircleInfo circle;

  @override
  State<CircleDetailPage> createState() => _CircleDetailPageState();
}

class _CircleDetailPageState extends State<CircleDetailPage> {
  late CircleInfo _circle = widget.circle;

  final List<ArticleItem> _items = <ArticleItem>[];

  /// 已经进列表的帖子 id。`addAll` 之前过一遍这个集合，
  /// 是「重复帖子」的最后一道闸（前两道是代际与刷新锁）。
  final Set<int> _ids = <int>{};

  String _cursor = '';
  bool _hasMore = true;
  bool _loadingMore = false;
  bool _refreshing = false;
  bool _firstLoaded = false;
  String _error = '';

  /// 请求代际。每刷新一次 +1；任何请求回来时对不上就直接丢掉。
  ///
  /// 没有它就会出现「下拉刷新后同一条帖子出现两次」：
  /// 刷新时把 cursor 重置为空，而滚动监听同时触发的 `_loadMore`
  /// 用空 cursor 又拉了一遍第一页，两个响应先后往同一个列表里 addAll。
  /// 代际让「刷新前发出的请求」全部失效，不再写状态。
  int _gen = 0;

  /// 一期只有「推荐」是真的。另外六个点了给提示，
  /// 但标签本身照常显示 —— 藏起来会让人以为这个圈子没有这些排序。
  String _sortSelected = 'recommend';

  /// 头部身份区固定高度（不含状态栏）。加起来算，
  /// 从屏幕顶到标签行一共约 210~260，比上一版省一半。
  static const double _identityH = 210;

  @override
  void initState() {
    super.initState();
    // 两个请求并发：头部刷新 + 帖子流首屏。互不等待。
    unawaited(_refreshCircle());
    unawaited(_loadMore());
  }

  Future<void> _refreshCircle() async {
    try {
      final c = await CircleApi.detail(_circle.id);
      if (!mounted) return;
      setState(() => _circle = c);
    } catch (_) {
      // 头部刷新失败就继续用列表带过来的那份，不打扰用户。
    }
  }

  /// 往列表尾部追加，跳过已经存在的 id。
  void _append(List<ArticleItem> list) {
    for (final item in list) {
      if (_ids.add(item.id)) _items.add(item);
    }
  }

  /// 整表替换（刷新专用）。
  void _replace(List<ArticleItem> list) {
    _items.clear();
    _ids.clear();
    _append(list);
  }

  Future<void> _loadMore() async {
    // 刷新期间不许再拉：否则会用「已被重置为空」的 cursor 重复拉第一页。
    if (_loadingMore || _refreshing || !_hasMore) return;
    final gen = _gen;
    setState(() => _loadingMore = true);
    try {
      final feed = await ArticleApi.feed(
        // 圈子详情不做形态筛选：图文圈里全是图文，视频圈里全是视频，
        // 混在一起反而是「这个圈的全部内容」。
        type: '',
        circleId: _circle.id,
        cursor: _cursor,
      );
      // 代际对不上 = 这期间用户下拉刷新过，这份数据已经过期。
      if (!mounted || gen != _gen) return;
      setState(() {
        _append(feed.items);
        _cursor = feed.nextCursor;
        _hasMore = feed.nextCursor.isNotEmpty;
        _error = '';
        _firstLoaded = true;
      });
    } catch (_) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _error = _items.isEmpty ? '帖子加载失败，下拉重试' : '';
        _firstLoaded = true;
      });
    } finally {
      // 过期请求不碰 _loadingMore：刷新那边已经接管了这个状态。
      if (mounted && gen == _gen) setState(() => _loadingMore = false);
    }
  }

  Future<void> _refreshAll() async {
    final gen = ++_gen;
    _refreshing = true;
    _hasMore = true;
    _cursor = '';
    _loadingMore = false;

    await Future.wait([_refreshCircle(), _reloadFeed(gen)]);

    if (mounted && gen == _gen) setState(() => _refreshing = false);
  }

  Future<void> _reloadFeed(int gen) async {
    try {
      final feed = await ArticleApi.feed(type: '', circleId: _circle.id);
      if (!mounted || gen != _gen) return;
      setState(() {
        _replace(feed.items);
        _cursor = feed.nextCursor;
        _hasMore = feed.nextCursor.isNotEmpty;
        _error = '';
        _firstLoaded = true;
      });
    } catch (_) {
      if (!mounted || gen != _gen) return;
      _toast('刷新失败，检查网络后重试');
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (_refreshing) return false;
    // 提前 400px 开始加载下一页，滚到底时内容通常已经就位。
    if (n.metrics.extentAfter < 400) {
      unawaited(_loadMore());
    }
    return false;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  void _notOpenYet() => _toast('该功能暂未开放');

  void _open(ArticleItem item) {
    ArticleApi.prefetch(item.id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => item.isVideo
            ? VideoPage(articleId: item.id)
            : ArticleDetailPage(id: item.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    // 头部压着深色封面，状态栏必须用白图标。
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: RefreshIndicator(
          onRefresh: _refreshAll,
          color: AppColors.primary,
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: ListView(
              padding: EdgeInsets.zero,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              children: [
                _header(topInset),
                _sortTabs(),
                if (_items.isEmpty && !_firstLoaded)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  )
                else if (_items.isEmpty)
                  _empty()
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    // 双列瀑布流，两列各自按内容高度往下排（不做等高对齐）。
                    child: WaterfallFeed(
                      items: _items,
                      onTap: _open,
                      padding: 0,
                    ),
                  ),
                _footer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- 头部 ----

  /// 封面 + 全部身份信息，一个固定高度的盒子。
  ///
  /// 为什么用 `Spacer` 把身份块压到底部：介绍可能是空、可能一行、可能两行，
  /// 若从下往上算固定偏移，行数一变就会有的贴着按钮、有的飘在半空。
  /// 用 `Spacer` 让「头两个按钮固定在上、身份信息沉在底」，行数怎么变都齐。
  Widget _header(double topInset) {
    return SizedBox(
      height: topInset + _identityH,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _coverStack(),
          const _HeaderScrim(),
          Padding(
            padding: EdgeInsets.fromLTRB(16, topInset + 6, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 34,
                  child: Row(
                    children: [
                      _roundButton(
                        icon: Icons.arrow_back_ios_new_rounded,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const Spacer(),
                      _roundButton(
                        icon: Icons.more_horiz_rounded,
                        onTap: _notOpenYet,
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _identityRow(),
                if (_circle.intro.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    _circle.intro,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: Color(0xE6FFFFFF),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _joinRow(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 封面两层：模糊铺底 + 原图完整。
  ///
  /// 只做一层 `cover` 的问题是「图被放大到只剩中间一条」；
  /// 只做一层 `contain` 的问题是两边留白（明明是图，却像没加载出来）。
  /// 两层叠起来，任何比例的图都既完整、又不空。
  Widget _coverStack() {
    final url = _circle.coverUrl;
    if (url.isEmpty) return _gradientCover();
    // ImageFiltered 的高斯模糊会向四周扩散（sigma 24 大约溢出 72px），
    // 不裁剪就会把封面的颜色透到下面的排序栏／正文上 —— 就是用户说的
    // 「图标颜色溢出到正文」。用 ClipRect 把模糊限制在封面盒内，
    // 两层结构（模糊铺底 + 原图 contain）和固定高度都不变。
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 底：放大 + 模糊，把四周填满。它只是背景，看不清也没关系。
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Image.network(
              url,
              fit: BoxFit.cover,
              alignment: Alignment.center,
              errorBuilder: (_, _, _) => _gradientCover(),
            ),
          ),
          // 上：原图完整显示，一张不裁。
          Image.network(
            url,
            fit: BoxFit.contain,
            alignment: Alignment.center,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _gradientCover() {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF8A5AF6), Color(0xFFF67296)],
        ),
      ),
    );
  }

  /// 头像 + 名称 + 帖子数/签到数。
  Widget _identityRow() {
    return Row(
      children: [
        Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.92),
              width: 2,
            ),
          ),
          child: CircleIcon(circle: _circle, size: 52, radius: 26),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _circle.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${_circle.postCountLabel}  ·  0 签到',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xB3FFFFFF),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 「加入圈子」一期只显示：实心白按钮 + 描边签到。
  Widget _joinRow() {
    return Row(
      children: [
        Expanded(
          child: _pill(
            label: '加入圈子',
            icon: Icons.add_rounded,
            solid: true,
            onTap: _notOpenYet,
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 78,
          child: _pill(label: '签到', solid: false, onTap: _notOpenYet),
        ),
      ],
    );
  }

  /// 压在封面上的胶囊按钮。
  ///
  /// 主按钮用白底深字：封面图什么颜色都可能，白底是唯一保证看得清的方案；
  /// 次要按钮用 22% 白 + 白字，副得下去又不至于看不见。
  Widget _pill({
    required String label,
    required bool solid,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: solid ? Colors.white.withValues(alpha: 0.94) : Colors.white.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(18),
          border: solid
              ? null
              : Border.all(color: Colors.white.withValues(alpha: 0.36)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: AppColors.textPrimary),
              const SizedBox(width: 3),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: solid ? AppColors.textPrimary : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 封面上的圆形按钮（返回 / 更多）。
  Widget _roundButton({required IconData icon, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.28),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 16, color: Colors.white),
      ),
    );
  }

  /// 排序切换。一期只有「推荐」是真的，另外六个点了给提示。
  ///
  /// 七个标签在 360dp 屏上一定放不下，所以横向可滑。
  /// 不做「自动滚动到选中项」—— 选中的那个永远在第二格，看得见。
  Widget _sortTabs() {
    Widget chip(String key, String label, bool enabled) {
      final active = _sortSelected == key;
      return GestureDetector(
        onTap: enabled ? () => setState(() => _sortSelected = key) : _notOpenYet,
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          height: 26,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: active ? const Color(0xFFF1EBFE) : const Color(0xFFF5F5F7),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? AppColors.primary : AppColors.textSecondary,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            chip('top', '置顶', false),
            chip('recommend', '推荐', true),
            chip('featured', '精选', false),
            chip('latest', '最新', false),
            chip('reply', '回复', false),
            chip('hot', '最热', false),
            chip('like', '获赞', false),
          ],
        ),
      ),
    );
  }

  Widget _empty() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          children: [
            Icon(
              Icons.photo_library_outlined,
              size: 34,
              color: AppColors.textTertiary.withValues(alpha: 0.8),
            ),
            const SizedBox(height: 10),
            Text(
              _error.isNotEmpty ? _error : '这个圈子还没有帖子',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textTertiary,
              ),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 12),
              TextButton(onPressed: _refreshAll, child: const Text('重试')),
            ],
          ],
        ),
      ),
    );
  }

  Widget _footer() {
    if (_items.isEmpty) return const SizedBox(height: 24);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 24),
      child: Center(
        child: _loadingMore
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primary,
                ),
              )
            : Text(
                _hasMore ? '' : '没有更多了',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textTertiary,
                ),
              ),
      ),
    );
  }
}

/// 封面上的压暗层。
///
/// 上淡下浓：状态栏那一条只需要一点点，读得清白图标即可；
/// 到了底部要压到 85%，因为白字、白按钮全落在那里。
/// 中间不能全平 —— 平的压暗等于给整张贴图蒙了层灰，图就白拍了。
class _HeaderScrim extends StatelessWidget {
  const _HeaderScrim();

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0x33000000),
              Color(0x4D000000),
              Color(0xCC000000),
              Color(0xE6000000),
            ],
            stops: [0.0, 0.42, 0.78, 1.0],
          ),
        ),
      ),
    );
  }
}
