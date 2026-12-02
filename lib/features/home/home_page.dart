import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/feed_snapshot.dart';
import '../../core/image_disk_cache.dart';
import '../../core/image_url.dart';
import '../../widgets/user_avatar.dart';
import '../article/article_api.dart';
import '../article/article_detail_page.dart';
import '../article/article_models.dart';
import '../article/feed_signal.dart';
import '../article/publish/publish_page.dart';
import '../article/video_page.dart';
import '../article/widgets/waterfall_feed.dart';
import 'following_feed_page.dart';
import '../auth/auth_store.dart';
import '../auth/login_page.dart';
import '../profile/profile_detail_page.dart';
import '../search/search_page.dart';
import '../square/circle/circle_api.dart';
import '../square/circle/circle_detail_page.dart';
import '../square/circle/circle_models.dart';
import 'home_banner.dart';
import 'widgets/home_banner_card.dart';

/// 首页 · 图文流。
///
/// 三层结构（2026-11-19 按参考图重排）：
///   一级 = 推荐 + 圈子分组（`TabBarView`，可左右滑）；
///   二级 = 当前分组的小圈子筛选条（「全部」+ 各小圈子，横向 chip）；
///   三级 = 分组横幅（2.35:1）+ 双列瀑布流。
///
/// **推荐页没有筛选条**，所以它的横幅紧贴标签栏、正文比其他页高 36 ——
/// 这是对着参考图定的，不是漏了占位。曾经为了「切组不跳」给推荐页
/// 留了一个 36 高的空盒子，结果就是用户说的「推荐下面空一块」。
///
/// **每组一份独立列表状态**（`_FeedPage`），互不干扰：
///   - 当前页与左右相邻页会加载（相邻页静默预取，滑过去不闪骨架）；
///   - 切回不重拉，超过 5 分钟或自己发过帖才静默刷新；
///   - 退出登录换账号时整棵重建（key 带 uid），不会串数据。
///
/// 横滑优先级：手指在小圈子 chip 上时先滚 chip，滚到尽头继续滑
/// 才切组（累计位移超过阈值），这就是「小圈子 > 组别」。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  /// 圈子分组数据。为空表示还没加载成功，此时只有「推荐」。
  List<({String key, String title, List<CircleInfo> items})> _groups = const [];

  /// 每个分组一张横幅，按分组键存。推荐页用 `recommend`。
  Map<String, HomeBanner> _banners = const {};

  TabController? _tab;
  /// 当前一级 tab。0=关注，1=推荐，2+ 是分组。默认推荐。
  int _tabIndex = 1;

  /// 每个分组当前选中的小圈子 **id**（不是下标）。
  ///
  /// 存 id 而不是下标：后台增删圈子后下标会整体错位，
  /// 存 id 最多是「选中的圈子没了」，回落到「全部」即可。
  /// 0 = 「全部」，即该分组下所有可见圈子的帖子。
  final Map<String, int> _circleId = <String, int>{};

  /// 小圈子 chip 的横向滚动控制器，**每个分组一份**。
  ///
  /// 曾经全组共用一个：换组后旧的 offset 还在，新一行内容更短时会被
  /// clamp 回弹，表现就是「小圈子一卡一卡」。分开之后每组各记各的位置。
  final Map<String, ScrollController> _chipScrolls = <String, ScrollController>{};

  /// 手指在 chip 上横向拖动的累计位移。
  ///
  /// 注意：**不能用 ScrollNotification 判断**。chip 少于一屏时
  /// `minScrollExtent == maxScrollExtent == 0`，`shouldAcceptUserOffset`
  /// 返回 false，手势根本不被接受，一条 overscroll 通知都不会产生——
  /// 这就是「小圈子滑了没反应、只有下方 TabBarView 在切组」的根因。
  /// 改用 Listener 收原始指针事件，不参与手势竞技场，两种情况都覆盖。
  double _chipDrag = 0;

  /// 分组签名。内容没变就不重建 TabController，否则每来一次数据都闪一下。
  String _groupsSig = '';

  @override
  bool get wantKeepAlive => true;

  /// 一级 tab：**[关注, 推荐, 分组1, 分组2, …]**（2026-11-23 加「关注」）。
  ///
  /// 下标含义变了，别处不要再写 `tab - 1` —— 统一走下面三个函数：
  ///   _isFollowing(i)  i == 0
  ///   _isRecommend(i)  i == 1
  ///   _groupOf(i)      i >= 2 时对应 _groups[i - 2]，否则 null
  List<String> get _labels => ['关注', '推荐', for (final g in _groups) g.title];

  static bool _isFollowing(int tab) => tab == 0;
  static bool _isRecommend(int tab) => tab == 1;

  /// 分组页对应的分组；关注页与推荐页返回 null。
  ({String key, String title, List<CircleInfo> items})? _groupOf(int tab) {
    final i = tab - 2;
    if (i < 0 || i >= _groups.length) return null;
    return _groups[i];
  }

  @override
  void initState() {
    super.initState();
    // 分组还没回来时只有「关注 + 推荐」两页，默认停在推荐（index 1）。
    _tab = TabController(length: 2, vsync: this, initialIndex: 1);
    _bindTab(_tab!);
    // 分组与横幅并行：两条互不依赖，串行只会让首屏晚一个来回。
    unawaited(_loadGroups());
    unawaited(_loadBanners());
  }

  @override
  void dispose() {
    if (_tab != null) _unbindTab(_tab!);
    _tab?.dispose();
    for (final c in _chipScrolls.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// TabController 的两条通知要分开挂：
  ///   - [TabController.addListener] 只在 `index` 变化时触发，而 `index`
  ///     要等横滑动画**完全落定**才变——用它换 chips 的话，手已经滑过去
  ///     半屏了筛选条还是上一组的，观感就是「反应慢半拍」。
  ///   - [TabController.animation] 每帧都在变，用 `value.round()` 就能在
  ///     滑动过半的瞬间切换，比落定早 150~200ms。
  void _bindTab(TabController t) {
    t.addListener(_onTabChanged);
    t.animation?.addListener(_onTabAnim);
  }

  void _unbindTab(TabController t) {
    t.removeListener(_onTabChanged);
    t.animation?.removeListener(_onTabAnim);
  }

  void _onTabChanged() {
    final t = _tab;
    if (t == null || t.index == _tabIndex) return;
    setState(() => _tabIndex = t.index);
  }

  /// 横滑过程中按「过半」切组，chips 与列表的 active 状态都跟着提前。
  void _onTabAnim() {
    final t = _tab;
    final anim = t?.animation;
    if (t == null || anim == null) return;
    final max = _labels.length - 1;
    if (max < 0) return;
    final idx = anim.value.round().clamp(0, max);
    if (idx == _tabIndex) return;
    setState(() => _tabIndex = idx);
  }

  ScrollController _chipScrollOf(String title) =>
      _chipScrolls.putIfAbsent(title, () => ScrollController());

  /// 分组快照的 key。和首页 feed 快照同一个目录（`files/feed/`），
  /// 存的都是服务端原始 JSON 串，后端加字段不会失配。
  /// 分组快照的 key。与发布页选圈面板共用同一份（`kCircleSnapshotKey`），
  /// 两边要的都是 `/circle/list` 的原始 JSON。
  static const String _circleSnapshotKey = kCircleSnapshotKey;
  static const String _bannerSnapshotKey = 'home_banners';

  Future<void> _loadGroups() async {
    // 1) 先用本地快照把 tab 一次铺满。
    //    否则冷启动时先只有「推荐」一个 tab，网络回来才变成 5 个，
    //    这一下重排就是用户感知到的「闪一下、像每次都重新加载」。
    final snap = await FeedSnapshot.read(_circleSnapshotKey);
    if (snap != null && mounted) {
      final cached = _decodeGroups(snap.body);
      if (cached != null) _applyGroups(cached);
    }

    // 2) 再静默刷新。内容没变时 _applyGroups 会直接返回，不重建 controller。
    try {
      final data = await CircleApi.list();
      if (!mounted) return;
      _applyGroups(data.grouped);
      if (data.raw.isNotEmpty) {
        unawaited(FeedSnapshot.write(_circleSnapshotKey, data.raw));
      }
    } catch (_) {
      // 分组拿不到就只留「推荐」，推荐流本身不受影响。
    }
  }

  /// 横幅与分组并行加载。
  ///
  /// 快照策略与分组一致：先铺上一份（冷启动首屏立刻有图），再静默刷新。
  /// 图走同一个磁盘缓存，所以「有快照但图还没下载」也不会闪白。
  Future<void> _loadBanners() async {
    final snap = await FeedSnapshot.read(_bannerSnapshotKey);
    if (snap != null && mounted) {
      final cached = _decodeBanners(snap.body);
      if (cached != null) {
        setState(() => _banners = cached.byGroup);
        _warmBanners(cached.byGroup.values);
      }
    }

    try {
      final data = await HomeBannerApi.list();
      if (!mounted) return;
      if (data.raw.isNotEmpty) {
        unawaited(FeedSnapshot.write(_bannerSnapshotKey, data.raw));
      }
      setState(() => _banners = data.byGroup);
      _warmBanners(data.byGroup.values);
    } catch (_) {
      // 横幅拿不到就不显示，正文照常。
    }
  }

  /// 把横幅写进磁盘缓存。
  ///
  /// [AppImage] 只在磁盘命中时才走 `Image.file`（同步、零闪）；没命中就是
  /// `Image.network` + 首帧占位色。之前横幅没预热，5 张 1080 宽的图在切组
  /// 重建时被内存缓存挤出，表现就是「每次滑动闪一下」。
  ///
  /// URL 必须与 `HomeBannerCard` 里 `ImageUrl.banner(...)` **完全一致**，
  /// 否则缓存 key 对不上，写进去也命中不了。
  void _warmBanners(Iterable<HomeBanner> banners) {
    final urls = <String>{
      for (final b in banners)
        if (b.imageUrl.isNotEmpty) ImageUrl.banner(b.imageUrl),
    };
    if (urls.isEmpty) return;
    unawaited(ImageDiskCache.instance.warm(urls));
  }

  HomeBannerData? _decodeBanners(String raw) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      return HomeBannerData.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  List<({String key, String title, List<CircleInfo> items})>? _decodeGroups(
    String raw,
  ) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      return CircleListData.fromJson(map).grouped;
    } catch (_) {
      return null;
    }
  }

  /// 分组到了要重建 controller（length 变了），同时保住当前选中项。
  ///
  /// 内容签名没变就不动——快照和网络回来各调一次，这里必须挡住第二次，
  /// 否则 tab 会重建两次、闪两次。
  void _applyGroups(
    List<({String key, String title, List<CircleInfo> items})> groups,
  ) {
    final sig = groups
        .map((g) => '${g.key}:${g.items.map((c) => c.id).join(',')}')
        .join('|');
    if (sig == _groupsSig) return;
    _groupsSig = sig;

    final old = _tab;
    // 0=关注、1=推荐、2..=各分组，所以上限是 groups.length + 1。
    final idx = _tabIndex.clamp(0, groups.length + 1);
    final next = TabController(
      length: groups.length + 2,
      vsync: this,
      initialIndex: idx,
    );
    _bindTab(next);
    if (old != null) _unbindTab(old);
    if (old != null) {
      // 这一帧 TabBarView 还在用旧 controller，帧后再销毁。
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    setState(() {
      _groups = groups;
      _tab = next;
      _tabIndex = idx;
    });
  }

  /// 某个一级 tab 对应的 circleId：0 = 推荐 / 「全部」/ 关注页。
  int _circleIdOf(int tab) {
    final g = _groupOf(tab);
    if (g == null) return 0;
    final id = _circleId[g.title] ?? 0;
    if (id == 0) {
      // 「其他」组是由未知 group_key 拼出来的，后端不认这个键，
      // 所以它没有「全部」档，默认落在第一个圈子上。
      if (g.key == kCircleGroupOtherKey && g.items.isNotEmpty) {
        return g.items.first.id;
      }
      return 0;
    }
    // 选中的圈子可能已被后台删除或隐藏，回落「全部」，不要请求一个死 id。
    return g.items.any((c) => c.id == id) ? id : 0;
  }

  /// 某个一级 tab 对应的分组键：关注页与推荐页返回空。
  String _groupKeyOf(int tab) {
    final g = _groupOf(tab);
    if (g == null) return '';
    final key = g.key;
    // 「其他」是客户端兜底拼出来的键，服务端不认识，不能直接发过去。
    return key == kCircleGroupOtherKey ? '' : key;
  }

  HomeBanner? _bannerOf(int tab) {
    // 关注页不配横幅：那里是「你关注的人」，放一张运营图会串味。
    if (_isFollowing(tab)) return null;
    if (_isRecommend(tab)) return _banners[HomeBanner.groupRecommend];
    final g = _groupOf(tab);
    if (g == null) return null;
    return _banners[g.key];
  }

  void _goTab(int i) {
    final t = _tab;
    if (t == null || i < 0 || i >= t.length || i == t.index) return;
    t.animateTo(i);
  }

  void _selectCircle(String title, int circleId) {
    if ((_circleId[title] ?? 0) == circleId) return;
    setState(() => _circleId[title] = circleId);
  }

  /// chip 上的原始指针事件 → 到边界后继续滑就切组。
  ///
  /// 为什么不用 ScrollNotification：
  /// chip 少于一屏时 `maxScrollExtent == 0`，`shouldAcceptUserOffset` 返回
  /// false，手势被直接丢弃，一条 overscroll 通知都不会产生——表现就是
  /// 「小圈子怎么滑都没反应」。Listener 收原始事件，不参与手势竞技场，
  /// 可滚 / 不可滚两种情形都能判定。
  void _onChipPointerMove(PointerMoveEvent e, ScrollController ctrl) {
    final pos = ctrl.hasClients ? ctrl.position : null;
    final canScroll = pos != null && pos.maxScrollExtent > 0.5;
    final atStart = !canScroll || pos.pixels <= pos.minScrollExtent + 0.5;
    final atEnd = !canScroll || pos.pixels >= pos.maxScrollExtent - 0.5;

    final dx = e.delta.dx;
    // 手指向左拖（dx<0）= 想看下一组；到右边界才允许。
    if ((dx < 0 && atEnd) || (dx > 0 && atStart)) {
      _chipDrag += dx;
      if (_chipDrag <= -60) {
        _chipDrag = 0;
        _goTab(_tabIndex + 1);
      } else if (_chipDrag >= 60) {
        _chipDrag = 0;
        _goTab(_tabIndex - 1);
      }
    } else {
      // 还能滚就交给 chip 自己滚，累计清零，避免两种滚动叠加。
      _chipDrag = 0;
    }
  }

  /// 横幅点击：不跳 / 帖子（含视频）/ 小圈子 / 外链。
  Future<void> _openBanner(HomeBanner b) async {
    switch (b.linkType) {
      case HomeBanner.typeArticle:
        // 视频帖也是 articles 的一行，详情页内部会走播放分支，
        // 所以这里不用判断类型。
        ArticleApi.prefetch(b.linkId);
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ArticleDetailPage(id: b.linkId),
          ),
        );
        return;

      case HomeBanner.typeCircle:
        final hit = _findCircle(b.linkId);
        if (hit != null) {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => CircleDetailPage(circle: hit)),
          );
          return;
        }
        // 内存里没有（比如刚被别处刷新掉了），回源拿一次再进。
        try {
          final info = await CircleApi.detail(b.linkId);
          if (!mounted) return;
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CircleDetailPage(circle: info),
            ),
          );
        } on ApiException catch (e) {
          if (mounted) _toast(e.message);
        }
        return;

      case HomeBanner.typeUrl:
        final uri = Uri.tryParse(b.linkUrl);
        // 只放行 http/https：别的 scheme 等于把 intent 直接递给系统，
        // 后台虽然也校验了，客户端这一道不能省。
        if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
          _toast('这个链接打不开');
          return;
        }
        // 有些机型没装浏览器 / 被系统策略拦下时会直接抛 PlatformException，
        // 不兜这一下就是「点了 App 卡住一下然后什么都没发生」。
        try {
          final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
          if (!ok && mounted) _toast('没有可用的浏览器');
        } catch (_) {
          if (mounted) _toast('这个链接打不开');
        }
        return;

      default:
        return;
    }
  }

  CircleInfo? _findCircle(int id) {
    for (final g in _groups) {
      for (final c in g.items) {
        if (c.id == id) return c;
      }
    }
    return null;
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = _tab;
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          const _Header(),
          if (t != null) _tabBar(t),
          // 筛选条：推荐页高度 0，分组页 36，切换时平滑让位而不是硬跳。
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _chipsBar(),
          ),
          Expanded(
            child: t == null
                ? const SizedBox.shrink()
                : ListenableBuilder(
                    listenable: AuthStore.instance,
                    builder: (context, _) {
                      // key 带 uid：换账号/退出登录时整棵重建，
                      // 否则上一个账号的列表会留在内存里被新账号看到。
                      final uid = AuthStore.instance.user?.id ?? 0;
                      return TabBarView(
                        key: ValueKey('feed-$uid'),
                        controller: t,
                        physics: const PageScrollPhysics()
                            .applyTo(const BouncingScrollPhysics()),
                        children: [
                          FollowingFeedPage(
                            key: ValueKey('follow-$uid'),
                            active: _tabIndex == 0,
                            // 空态里的「去推荐看看」：切到推荐页（index 1）
                            onExplore: () => _goTab(1),
                          ),
                          for (var i = 1; i < _labels.length; i++)
                            _FeedPage(
                              key: ValueKey('feed-$uid-$i'),
                              circleId: _circleIdOf(i),
                              groupKey: _groupKeyOf(i),
                              active: i == _tabIndex,
                              // 左右相邻页静默预取：滑过去时内容已经在，
                              // 不会先闪一屏灰骨架。
                              prefetch: (i - _tabIndex).abs() == 1,
                              isRecommend: _isRecommend(i),
                              banner: _bannerOf(i),
                              onBannerTap: _openBanner,
                            ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _tabBar(TabController t) {
    return TabBar(
      controller: t,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      // 左边距必须是 16 且只靠 padding 给：原先 12(padding) + 8(labelPadding)
      // = 20，比小圈子 chip 的 16 多 4px，两行看着不齐。
      padding: const EdgeInsets.symmetric(horizontal: 16),
      labelPadding: const EdgeInsets.only(right: 16),
      indicatorSize: TabBarIndicatorSize.label,
      indicator: const UnderlineTabIndicator(
        borderSide: BorderSide(color: AppColors.primary, width: 2.5),
        insets: EdgeInsets.symmetric(horizontal: 1),
      ),
      dividerColor: Colors.transparent,
      labelColor: AppColors.primary,
      unselectedLabelColor: AppColors.textSecondary,
      labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      unselectedLabelStyle: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
      ),
      tabs: [for (final l in _labels) Tab(height: 34, text: l)],
    );
  }

  /// 二级：当前分组的小圈子筛选条，**「全部」+ 各小圈子**。
  ///
  /// 推荐页返回零高度——不再是「留 36 的占位」。需求方 2026-11-19 明确：
  /// 推荐下面没有小圈子，正文就该紧贴横幅往上走。
  ///
  /// 高度变化交给外面的 [AnimatedSize]，这里只负责「有没有」。
  Widget _chipsBar() {
    final group = _groupOf(_tabIndex);
    if (group == null || group.items.isEmpty) return const SizedBox.shrink();

    // 「其他」组没有「全部」档：它是未知 group_key 拼出来的，
    // 服务端不认这个键，给了也只会返回空。
    final showAll = group.key != kCircleGroupOtherKey;
    final selected = _circleIdOf(_tabIndex);
    final ctrl = _chipScrollOf(group.title);

    final chips = <Widget>[
      if (showAll)
        _chip(
          label: '全部',
          selected: selected == 0,
          onTap: () => _selectCircle(group.title, 0),
        ),
      for (final c in group.items)
        _chip(
          label: c.name,
          selected: selected == c.id,
          onTap: () => _selectCircle(group.title, c.id),
        ),
    ];

    return SizedBox(
      height: 32,
      // **宽度必须定死**：横向 SingleChildScrollView 在 loose 约束下宽度取
      // 子内容宽度，而外层 Column 默认 crossAxisAlignment.center，
      // 于是整行会按内容宽度居中（只有两三个胶囊时最明显）。
      // 之前只改了 AnimatedSwitcher 的 alignment，没动这里，所以仍然居中。
      width: double.infinity,
      child: Listener(
        onPointerDown: (_) => _chipDrag = 0,
        onPointerMove: (e) => _onChipPointerMove(e, ctrl),
        onPointerUp: (_) => _chipDrag = 0,
        onPointerCancel: (_) => _chipDrag = 0,
        child: SingleChildScrollView(
          controller: ctrl,
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          // 换组时内容淡入 + 轻微右移，不再是「啪」地换一整行。
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 120),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.06, 0),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            // 显式 centerLeft：默认布局是 `Stack(alignment: center)`，
            // 换组时新旧两行并存 120ms，新组 chip 少时会被摆到旧行中间。
            // 注意这只解决「并存的那 120ms」，整行居中另有原因，见上面宽度注释。
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.centerLeft,
              children: <Widget>[
                ...previous,
                ?current,
              ],
            ),
            child: Row(
              key: ValueKey(group.title),
              // min：让 Row 只占内容宽度，绝不被父级拉宽后再居中。
              mainAxisSize: MainAxisSize.min,
              children: chips,
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        // 容器 32 = 胶囊 25 + 上下各 3.5，别让 margin 把行高顶回 36。
        margin: const EdgeInsets.fromLTRB(0, 3.5, 8, 3.5),
        height: 25,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF1EBFE) : const Color(0xFFF5F5F7),
          borderRadius: BorderRadius.circular(12.5),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? AppColors.primary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// 一页列表：推荐页、某分组的「全部」、或某个小圈子。
///
/// 每页自管 items / 游标 / 重试 / 滚动位置，互不影响。
/// 只有「推荐」写本地快照 —— 圈子流写进去会把推荐缓存污染成某个圈子。
class _FeedPage extends StatefulWidget {
  const _FeedPage({
    super.key,
    required this.circleId,
    required this.groupKey,
    required this.active,
    required this.prefetch,
    required this.isRecommend,
    required this.banner,
    required this.onBannerTap,
  });

  final int circleId;

  /// 分组键。circleId 为 0 且这个非空时，请求的是「该分组全部」。
  /// 推荐页这里是空串（全站流）。
  final String groupKey;

  /// 是否是当前选中的一级 tab。切回来时用它判断要不要补拉。
  final bool active;

  /// 是否是当前页的左右邻居。邻居提前加载，滑过去不闪骨架。
  final bool prefetch;

  final bool isRecommend;

  /// 本分组的分组横幅。为空就不占位（该分组还没配图）。
  final HomeBanner? banner;

  final Future<void> Function(HomeBanner) onBannerTap;

  @override
  State<_FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<_FeedPage>
    with AutomaticKeepAliveClientMixin {
  final _scroll = ScrollController();

  final List<ArticleItem> _items = [];
  String _cursor = '';
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  String _error = '';
  bool _offline = false;
  DateTime? _snapshotAt;

  /// 上次成功拉第一页的时间，用来判断切回来时要不要静默刷新。
  DateTime? _loadedAt;

  /// 别处发帖后标记为脏：切回来再拉，不在后台空跑请求。
  bool _dirty = false;

  /// 有没有发起过第一次加载。预取的邻居也走它，避免重复请求。
  bool _started = false;

  int _gen = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    homeFeedTick.addListener(_onFeedSignal);
    // 当前页立刻加载；左右邻居也加载（静默，屏外看不见转圈）。
    if (widget.active || widget.prefetch) _bootstrap();
  }

  @override
  void dispose() {
    homeFeedTick.removeListener(_onFeedSignal);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _FeedPage old) {
    super.didUpdateWidget(old);
    // 组内换了小圈子（或从「全部」切到某个圈子）：换一份数据，回顶部。
    if (old.circleId != widget.circleId || old.groupKey != widget.groupKey) {
      _resetAndReload();
      return;
    }
    // 从邻居变成当前页、或反过来：邻居那一页也要有内容。
    if (!_started && (widget.active || widget.prefetch)) {
      _bootstrap();
      return;
    }
    // 切回本页：脏了或超过 5 分钟就静默重拉，否则保留原样。
    if (!old.active && widget.active) {
      // 首次加载还在飞（_loadedAt 为空 / _loading 为真）就不要再发一次：
      // _bootstrap 已经发过了，这里再发会变成两个并发请求，
      // 用户看到的就是「滑到新组闪两下」。
      if (_loading || _loadedAt == null) return;
      final stale =
          DateTime.now().difference(_loadedAt!) > const Duration(minutes: 5);
      if (_dirty || stale) {
        _dirty = false;
        unawaited(_load(refresh: false));
      }
    }
  }

  // ---- 数据 ----

  Future<void> _bootstrap() async {
    if (_started) return;
    _started = true;

    if (widget.isRecommend) {
      final snap = await FeedSnapshot.read(FeedSnapshot.home);
      if (!mounted) return;
      if (snap != null) {
        final restored = _decode(snap.body);
        if (restored != null && restored.items.isNotEmpty) {
          setState(() {
            _items
              ..clear()
              ..addAll(restored.items);
            _cursor = restored.nextCursor;
            _hasMore = restored.hasMore;
            _loading = false;
            _snapshotAt = snap.savedAt;
          });
        }
      }
    }
    await _load(refresh: _items.isEmpty);
  }

  ArticleFeed? _decode(String body) {
    try {
      final map = jsonDecode(body);
      if (map is! Map<String, dynamic>) return null;
      return ArticleFeed.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  void _onFeedSignal() {
    if (!mounted) return;
    if (widget.active) {
      unawaited(_load(refresh: false, jumpTop: true));
    } else {
      _dirty = true;
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.pixels >= pos.maxScrollExtent - 400) {
      _loadMore();
    }
  }

  Future<void> _load({required bool refresh, bool jumpTop = false}) async {
    final gen = ++_gen;
    final circleId = widget.circleId;
    final groupKey = circleId > 0 ? '' : widget.groupKey;
    if (refresh) {
      setState(() {
        _loading = true;
        _error = '';
        _cursor = '';
        _hasMore = true;
      });
    }

    try {
      // 2026-11-23：视频与图文同权，首页推荐与圈子详情都混排，
      // 不再按形态筛选（原来写死 'image_text'）。卡片与详情页
      // 本来就分别处理了两种形态：视频卡带播放角标、点击直接全屏播放。
      final page = await ArticleApi.feed(
        type: '',
        circleId: circleId,
        groupKey: groupKey,
      );
      if (!mounted || gen != _gen) return;

      final oldCovers = _coversOf(_items);
      final newCovers = _coversOf(page.items);

      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _error = '';
        _offline = false;
        _loadedAt = DateTime.now();
        // 只有推荐才配快照。
        _snapshotAt = widget.isRecommend ? DateTime.now() : null;
      });

      // 封面预热：推荐页与分组页都做。
      // 预取的那一页在屏外先把图下载好，滑过来才不会一张张灰块往上冒。
      final warmUrls = <String>[];
      for (final item in page.items) {
        if (item.coverUrl.isNotEmpty) {
          warmUrls.add(ImageUrl.feed(item.coverUrl));
        }
        if (item.authorAvatar.isNotEmpty) {
          warmUrls.add(ImageUrl.avatar(item.authorAvatar));
        }
      }
      if (warmUrls.isNotEmpty) {
        unawaited(ImageDiskCache.instance.warm(warmUrls));
      }

      if (widget.isRecommend) {
        if (page.raw.isNotEmpty) {
          unawaited(FeedSnapshot.write(FeedSnapshot.home, page.raw));
        }
        final gone = oldCovers.difference(newCovers);
        if (gone.isNotEmpty) {
          // 只删封面不删头像：同一作者的头像可能同时挂在广场。
          unawaited(
            ImageDiskCache.instance.dropUrls(gone.map(ImageUrl.feed).toList()),
          );
        }
      }

      if (jumpTop && _scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    } on ApiException catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _loading = false;
        if (_items.isEmpty) {
          _error = e.message;
        } else if (widget.isRecommend) {
          _offline = true;
        }
      });
    }
  }

  Set<String> _coversOf(List<ArticleItem> list) {
    return list.map((e) => e.coverUrl).where((u) => u.isNotEmpty).toSet();
  }

  Future<void> _loadMore() async {
    final gen = _gen;
    if (_loadingMore || _loading || !_hasMore || _cursor.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      // 与 _load 同口径：翻页也不筛形态，否则第二页会突然只剩图文。
      final page = await ArticleApi.feed(
        type: '',
        circleId: widget.circleId,
        groupKey: widget.circleId > 0 ? '' : widget.groupKey,
        cursor: _cursor,
      );
      if (!mounted || gen != _gen) return;
      setState(() {
        _items.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } on ApiException {
      if (!mounted || gen != _gen) return;
      setState(() => _loadingMore = false);
    }
  }

  /// 换圈子：清空、重拉、回顶。
  void _resetAndReload() {
    setState(() {
      _items.clear();
      _cursor = '';
      _hasMore = true;
      _error = '';
      _offline = false;
      _snapshotAt = null;
      _loadingMore = false;
      _loadedAt = null;
      _dirty = false;
      _started = false;
      _loading = true;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_bootstrap());
  }

  void _open(ArticleItem item) {
    // 点下去就先取详情：详情页 initState 时多半已命中，首帧没有加载态。
    ArticleApi.prefetch(item.id);
    // 视频直接进播放页。以前一律先进详情页、等 /article/{id} 返回才发现是视频
    // 再 pushReplacement，中间那一帧白色 Scaffold 就是「闪白」（M46 删了加载态）。
    // 卡片本身已经知道类型，没必要再问一次服务端。
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => item.isVideo
            ? VideoPage(articleId: item.id)
            : ArticleDetailPage(id: item.id),
      ),
    );
  }

  void _openAuthor(ArticleItem item) {
    if (item.authorId <= 0) return;
    Navigator.of(context).push(ProfileDetailPage.route(item.authorId));
  }

  Future<void> _compose() async {
    final published = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const PublishPage()),
    );
    if (published == true && mounted) {
      await _load(refresh: false, jumpTop: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) {
      // 骨架屏而不是居中转圈：滑动切组时看到的是"版式"而不是"白一下"，
      // 视觉上就不像"每次都在重新加载"。
      return const _FeedSkeleton();
    }
    if (_error.isNotEmpty && _items.isEmpty) {
      return _ErrorState(message: _error, onRetry: () => _load(refresh: true));
    }
    if (_items.isEmpty) {
      return _EmptyState(onCompose: _compose);
    }

    final banner = widget.banner;

    return Column(
      children: [
        if (_offline) _OfflineBar(snapshotAt: _snapshotAt),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(refresh: false),
            color: AppColors.primary,
            child: ListView(
              controller: _scroll,
              // 有横幅时它自带 10 的上边距，这里不再加；
              // 没横幅（该分组还没配图）时补 4，和以前一样。
              padding: EdgeInsets.only(top: banner == null ? 4 : 0, bottom: 10),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                if (banner != null)
                  HomeBannerCard(
                    banner: banner,
                    onTap: () => widget.onBannerTap(banner),
                  ),
                WaterfallFeed(
                  items: _items,
                  onTap: _open,
                  onAvatarTap: _openAuthor,
                ),
                if (_loadingMore)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                if (!_hasMore && _items.length > 6)
                  const Padding(
                    padding: EdgeInsets.only(top: 8, bottom: 4),
                    child: Center(
                      child: Text(
                        '已经到底了',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 首屏骨架：两列灰块，形状与瀑布流一致。
///
/// 用 ListView 而不是 Column：总高度是写死的常量，小屏会溢出；
/// ListView 自带裁剪，且这里禁掉滚动，不会让人误以为能滑。
class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                children: [
                  for (final h in const [150.0, 196.0, 168.0]) _skCard(h),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                children: [
                  for (final h in const [178.0, 158.0, 204.0]) _skCard(h),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _skCard(double coverH) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(height: coverH, color: const Color(0xFFEFEDF6)),
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 9, 9, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _skBar(1),
                const SizedBox(height: 7),
                _skBar(0.6),
                const SizedBox(height: 9),
                _skBar(0.38, height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _skBar(double factor, {double height = 10}) {
    return FractionallySizedBox(
      widthFactor: factor,
      alignment: Alignment.centerLeft,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xFFEFEDF6),
          borderRadius: BorderRadius.circular(height / 2),
        ),
      ),
    );
  }
}

/// 「当前显示的是缓存」提示条。
class _OfflineBar extends StatelessWidget {
  const _OfflineBar({required this.snapshotAt});

  final DateTime? snapshotAt;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF1EBFE),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, size: 13, color: AppColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _label(),
              style: const TextStyle(fontSize: 11.5, color: AppColors.primary),
            ),
          ),
        ],
      ),
    );
  }

  String _label() {
    final at = snapshotAt;
    if (at == null) return '当前离线，显示的是缓存内容';
    final d = DateTime.now().difference(at);
    if (d.inMinutes < 5) return '当前离线，显示的是刚才的内容';
    if (d.inHours < 1) return '当前离线，显示的是 ${d.inMinutes} 分钟前的内容';
    if (d.inHours < 24) return '当前离线，显示的是 ${d.inHours} 小时前的内容';
    return '当前离线，显示的是 ${d.inDays} 天前的内容';
  }
}

/// 首页头部：头像 + 搜索框。
///
/// 点头像：登录了进自己的主页，没登录先去登录页（主页依赖身份）。
/// 点搜索框仍是占位提示。
class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AuthStore.instance,
      builder: (context, _) {
        final user = AuthStore.instance.user;
        final avatarUrl = user?.avatarUrl ?? '';
        final nickname = user?.nickname ?? '';
        final fallback = nickname.isEmpty ? '爱' : nickname.characters.first;
        return Padding(
          // 2026-11-21 压缩顶部：10/4 → 6/0，配合头像 32、Tab 34，
          // 正文起点整体上移约 18dp（需求方要「别那么空」）。
          padding: const EdgeInsets.fromLTRB(16, 6, 12, 0),
          child: Row(
            children: [
              GestureDetector(
                onTap: () {
                  if (user == null) {
                    Navigator.of(context).push(LoginPage.route());
                  } else {
                    Navigator.of(context).push(
                      ProfileDetailPage.route(user.id),
                    );
                  }
                },
                child: UserAvatar(
                  size: 32,
                  url: avatarUrl,
                  fallbackText: fallback,
                  backgroundColor: const Color(0xFFEDE9F9),
                  textColor: AppColors.primary,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: () => Navigator.of(context).push(SearchPage.route()),
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F7),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.search_rounded,
                          size: 18,
                          color: AppColors.textTertiary,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          '搜索你感兴趣的内容',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCompose});

  final VoidCallback onCompose;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: const Color(0xFFF3EFFE),
              borderRadius: BorderRadius.circular(26),
            ),
            child: const Icon(
              Icons.auto_awesome_outlined,
              size: 34,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '这里还很安静',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '发第一条图文，让别人看见你',
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 18),
          GestureDetector(
            onTap: onCompose,
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 26),
              decoration: BoxDecoration(
                gradient: AppColors.brandGradient,
                borderRadius: BorderRadius.circular(21),
              ),
              alignment: Alignment.center,
              child: const Text(
                '去发布',
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 40,
              color: AppColors.textTertiary,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: onRetry,
              child: const Text('重试', style: TextStyle(color: AppColors.primary)),
            ),
          ],
        ),
      ),
    );
  }
}
