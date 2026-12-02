import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:video_player/video_player.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/image_disk_cache.dart';
import '../../core/image_url.dart';
import '../../core/todo.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/avatar_image.dart';
import '../../core/follow_cache.dart';
import '../../widgets/disk_image.dart';
import '../../widgets/share_icon.dart';
import '../auth/auth_store.dart';
import '../auth/login_page.dart';
import '../profile/follow_api.dart';
import '../profile/profile_api.dart';
import '../shell/shell_signals.dart';
import '../profile/profile_detail_page.dart';
import 'article_api.dart';
import 'article_models.dart';
import 'comment_api.dart';
import 'feed_signal.dart';
import 'review_edit_page.dart';
import 'widgets/content_action_sheet.dart';
import 'share_sheet.dart';
import '../../widgets/author_member_tag.dart';
import 'widgets/comment_panel.dart';

/// 单条视频页：从首页点视频卡片进来时用。
class VideoPage extends StatefulWidget {
  const VideoPage({super.key, required this.articleId});

  final int articleId;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> with RouteAware {
  ArticleDetail? _detail;
  String _error = '';

  /// 自己有没有被别的页面盖住。这一页是 push 进来的，一旦再 push 一个路由
  /// （将来的评论页、分享面板）它就看不见了，视频必须停。
  bool _routeVisible = true;

  @override
  void initState() {
    super.initState();
    appForeground.addListener(_onSignal);
    // 列表点进来时已预取，命中就直接渲染，避免先黑一下再出画面。
    final hit = ArticleApi.cached(widget.articleId);
    if (hit != null) _detail = hit;
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) appRouteObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    appForeground.removeListener(_onSignal);
    super.dispose();
  }

  void _onSignal() {
    if (mounted) setState(() {});
  }

  @override
  void didPushNext() {
    if (mounted) setState(() => _routeVisible = false);
  }

  @override
  void didPopNext() {
    if (mounted) setState(() => _routeVisible = true);
  }

  /// 只要有一项不满足就不出声：不在前台、或者被别的页面盖住。
  bool get _shouldPlay => _routeVisible && appForeground.value;

  /// 深色变体的操作面板：全屏黑底上弹白色面板太刺眼。
  Future<void> _openActions() async {
    final canEdit = _detail?.item.status == 'rejected' ||
        _detail?.item.status == 'published';
    final action = await showContentActionSheet(
      context,
      canEdit: canEdit,
      dark: true,
    );
    if (action == null || !mounted) return;
    if (action == ContentAction.edit) {
      await _editVideo();
    } else {
      await _deleteVideo();
    }
  }

  Future<void> _editVideo() async {
    final d = _detail;
    if (d == null) return;
    final changed = await Navigator.of(context).push(ReviewEditPage.route(d));
    if (changed == true && mounted) {
      ArticleApi.invalidate(d.item.id);
      await _load();
    }
  }

  Future<void> _deleteVideo() async {
    final ok = await showAppConfirm(
      context,
      title: '删除这条视频？',
      message: '删除后别人看不到，也无法恢复。图片与视频文件会保留一份，但不再展示。',
      confirmText: '删除',
      tone: DialogTone.danger,
    );
    if (ok != true || !mounted) return;
    try {
      await ArticleApi.delete(widget.articleId);
      if (!mounted) return;
      pokeFeed('video');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.toString());
    }
  }

  Future<void> _load() async {
    try {
      final d = await ArticleApi.detail(widget.articleId);
      if (!mounted) return;
      setState(() => _detail = d);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 全黑页：状态栏图标要转浅色，否则黑底黑图标等于消失。
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: _scaffold(),
    );
  }

  Widget _scaffold() {
    if (_error.isNotEmpty) {
      return Scaffold(
        backgroundColor: AppColors.videoBg,
        appBar: AppBar(
          backgroundColor: AppColors.videoBg,
          elevation: 0,
          iconTheme: const IconThemeData(color: Colors.white),
        ),
        body: Center(
          child: Text(
            _error,
            style: const TextStyle(fontSize: 13, color: Colors.white70),
          ),
        ),
      );
    }
    if (_detail == null) {
      // 不显示转圈（用户 2026-11-22 定）：纯黑，封面/画面一到就直接出。
      return const Scaffold(backgroundColor: AppColors.videoBg);
    }
    return Scaffold(
      backgroundColor: AppColors.videoBg,
      body: Stack(
        children: [
          // 顶部搜索条 2026-11-18 晚删除：搜索功能不做，这条只剩个空壳。
          // 删掉之后独立页与广场视频流完全同构，卡片上的 showSearch 参数一并作废。
          Positioned.fill(
            child: VideoPlayerCard(detail: _detail!, active: _shouldPlay),
          ),
          Positioned(
            left: 8,
            top: MediaQuery.of(context).padding.top + 2,
            child: const _FloatingBack(),
          ),
          // 作者本人的视频才有更多按钮，位置与返回键对称。
          if (AuthStore.instance.user?.id == _detail!.item.authorId)
            Positioned(
              right: 8,
              top: MediaQuery.of(context).padding.top + 2,
              child: GestureDetector(
                onTap: _openActions,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.32),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.more_horiz_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 黑底上的返回按钮：半透明黑圆 + 白箭头。
///
/// 与 11-18 上午的白底版本反着来 —— 那时页面是白的，按钮得是白圆；
/// 现在整页回到视频黑，白圆会像一块补丁，所以改回压暗 + 白色箭头。
class _FloatingBack extends StatelessWidget {
  const _FloatingBack();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.of(context).maybePop(),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.32),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.arrow_back_ios_new_rounded,
          size: 15,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// 广场 · 视频。上下滑动切换，一屏一条。
class VideoFeedPage extends StatefulWidget {
  const VideoFeedPage({super.key, this.active = true});

  /// 广场里「视频」这个子 Tab 有没有被选中。
  ///
  /// TabBarView 里的两个子页是同时存在的，切到「商城」时视频页仍然 mounted、
  /// 仍然停在原来那一屏 —— 不听这个值它就会在后台一直播。
  final bool active;

  @override
  State<VideoFeedPage> createState() => _VideoFeedPageState();
}

class _VideoFeedPageState extends State<VideoFeedPage> with RouteAware {
  final _controller = PageController();

  final List<ArticleDetail> _items = [];
  String _cursor = '';
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  String _error = '';
  int _current = 0;

  /// 在第一条继续往下拽的像素数，用于「下拉刷新」。
  /// 只有停在第一条、且已经滑到顶时才累计，不干扰正常的上下翻页。
  double _pull = 0;

  /// 有没有被别的页面盖住（比如点进视频详情）。RouteAware 回调里改它。
  bool _routeVisible = true;

  /// 到底该不该出声，四个条件缺一不可：
  ///
  ///  1. 广场里的「视频」子 Tab 选中（[widget.active]）
  ///  2. 底部 Tab 停在广场（[currentTabIndex]，IndexedStack 不销毁页面，只能这样知道）
  ///  3. 没有被别的路由盖住（[_routeVisible]）
  ///  4. App 在前台（[appForeground]）
  ///
  /// 用户的原话是「只要不在视频播放页就全部暂停」—— 这四条合起来就是那句话。
  bool get _visible =>
      widget.active &&
      _routeVisible &&
      currentTabIndex.value == kSquareTabIndex &&
      appForeground.value;

  @override
  void initState() {
    super.initState();
    // 三条外部信号都要盯：任何一条变了都可能需要暂停/恢复。
    currentTabIndex.addListener(_onSignal);
    appForeground.addListener(_onSignal);
    // 自己刚发了一条视频时也要重拉，否则发完回来还是旧列表（要杀进程才刷）。
    videoFeedTick.addListener(_onFeedSignal);
    // 滑动过程中提前切「当前屏」：手指滑过 60% 就开始播下一页，
    // 滑到位时已经在放了，不会出现「停稳了等一下才动」。
    _controller.addListener(_onPageScroll);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) appRouteObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    _controller.removeListener(_onPageScroll);
    currentTabIndex.removeListener(_onSignal);
    appForeground.removeListener(_onSignal);
    videoFeedTick.removeListener(_onFeedSignal);
    _controller.dispose();
    super.dispose();
  }

  void _onSignal() {
    if (mounted) setState(() {});
  }

  /// 滑动进度过半就切当前屏。
  ///
  /// 只切「最近的那一页」，不做跨页判断：一次手势最多越过一页，
  /// 越界的情况交给 onPageChanged 兜底。
  void _onPageScroll() {
    if (!_controller.hasClients) return;
    final page = _controller.page;
    if (page == null) return;

    final nearest = page.round();
    if (nearest == _current || nearest < 0 || nearest >= _items.length) return;

    final frac = page - page.floorToDouble();
    if (nearest > _current) {
      // 往下拨：越过 60% 就认为已经是下一页了。
      if (frac < 0.6) return;
    } else {
      // 往回拨：落回 40% 以内才算回到上一页。
      if (frac > 0.4) return;
    }
    setState(() => _current = nearest);
  }

  /// 有人发了新视频：整条流从头重拉，并回到第一屏。
  ///
  /// 不把新视频插到本地列表头：游标分页按发布时间倒序，
  /// 本地硬插一条会让 cursor 与实际顺序错位，翻页会重复或漏条。
  void _onFeedSignal() {
    if (!mounted) return;
    // 先跳回第一屏再清空：清空之后 PageView 没有 item，跳转会报越界。
    if (_controller.hasClients) _controller.jumpToPage(0);
    setState(() {
      _items.clear();
      _cursor = '';
      _hasMore = true;
      _loading = true;
      _loadingMore = false;
      _error = '';
      _current = 0;
    });
    _load();
  }

  @override
  void didPushNext() {
    if (mounted) setState(() => _routeVisible = false);
  }

  @override
  void didPopNext() {
    if (mounted) setState(() => _routeVisible = true);
  }

  Future<void> _load() async {
    try {
      final page = await ArticleApi.feed(type: 'video', limit: 8);
      if (!mounted) return;
      // 列表只给封面与标题，播放要完整详情（含视频地址），所以逐条补详情。
      // 一次 8 条、并发拉取，代价可以接受；再多就该让服务端在列表里直接带视频地址。
      final details = await Future.wait(
        page.items.map((it) => ArticleApi.detail(it.id)),
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(details.where((d) => d.videoBlock?.url.isNotEmpty ?? false));
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
      });
      // 预热封面 + 作者头像。必须和 AppImage / AvatarImage 显示时用的
      // key 完全一致（都过 ImageUrl），否则离线命中不了 —— 这正是之前
      // 「离线图不显示」的根因。
      final warmUrls = <String>[];
      for (final item in page.items) {
        if (item.coverUrl.isNotEmpty) warmUrls.add(ImageUrl.feed(item.coverUrl));
        if (item.authorAvatar.isNotEmpty) {
          warmUrls.add(ImageUrl.avatar(item.authorAvatar));
        }
      }
      unawaited(ImageDiskCache.instance.warm(warmUrls));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _cursor.isEmpty) return;
    _loadingMore = true;
    try {
      final page = await ArticleApi.feed(type: 'video', cursor: _cursor, limit: 8);
      final details = await Future.wait(
        page.items.map((it) => ArticleApi.detail(it.id)),
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(details.where((d) => d.videoBlock?.url.isNotEmpty ?? false));
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } on ApiException {
      _loadingMore = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(color: AppColors.videoBg, child: _body()),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: Colors.white70,
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _error.isEmpty ? Icons.movie_outlined : Icons.cloud_off_rounded,
              size: 40,
              color: Colors.white.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 12),
            Text(
              _error.isEmpty ? '还没有视频' : _error,
              style: const TextStyle(fontSize: 13, color: Colors.white70),
            ),
          ],
        ),
      );
    }

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          // 下拉刷新只认「第一条 + 已经到顶 + 继续往下拽」。
          // 直接套 RefreshIndicator 会和 PageView 的上下翻页抢手势，
          // 所以这里自己读 OverscrollNotification。
          onNotification: _onScrollNotification,
          child: PageView.builder(
            controller: _controller,
            scrollDirection: Axis.vertical,
            // 关键：让相邻页提前 build 并开始 initialize。
            // 不打开这个的话，滑到下一页那一刻才创建播放器，用户看到的是
            // 「停稳了、黑一下、才开始动」——这就是之前反馈的「卡一下」。
            allowImplicitScrolling: true,
            itemCount: _items.length,
            onPageChanged: (i) {
              if (i != _current) setState(() => _current = i);
              if (i >= _items.length - 2) _loadMore();
            },
            itemBuilder: (context, index) {
              return VideoPlayerCard(
                detail: _items[index],
                active: index == _current && _visible,
              );
            },
          ),
        ),

        // 顶部刷新提示：拽得越深越明显，松手过线就刷新。
        if (_pull > 0)
          Positioned(
            left: 0,
            right: 0,
            top: MediaQuery.paddingOf(context).top + 96,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    _pull >= _refreshThreshold ? '松开刷新' : '下拉刷新',
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 触发下拉刷新的拽动距离（逻辑像素）。
  static const double _refreshThreshold = 72;

  bool _onScrollNotification(ScrollNotification notification) {
    if (!_controller.hasClients || _loading) return false;

    if (notification is OverscrollNotification) {
      // overscroll < 0 表示已经滑到顶还在往下拽。
      // 只在第一条时累计，其余情况交回 PageView 正常处理。
      if (_current != 0 || notification.overscroll >= 0) return false;
      final next = (_pull - notification.overscroll).clamp(0.0, 120.0);
      if ((next - _pull).abs() > 1) setState(() => _pull = next);
      return true;
    }

    if (notification is ScrollEndNotification && _pull > 0) {
      final shouldRefresh = _pull >= _refreshThreshold;
      setState(() => _pull = 0);
      if (shouldRefresh) {
        // 和「发布完新视频」走同一条刷新路径：回第一屏、清空、重拉。
        // 不把新视频本地插头部，否则游标会和实际顺序错位。
        _onFeedSignal();
      }
    }
    return false;
  }
}

/// 一条视频的播放区 —— 抖音那种骨架。
///
/// **2026-11-18 二次评审：白底改回全黑铺满**（当天上午刚改成白，下午推翻）。
/// **当晚再一次精简**：把「不做就别占位」的东西全删了 ——
/// 全屏观看胶囊、弹幕开关、相关搜索、底部输入条、右侧音乐碟、顶部搜索条
/// 一共 6 处；静音从右上角挪进右侧列压轴。现在的结构只有三样：
///
///   左下    · @作者 · 日期 / 文案（标题 + 简介，各最多 2 行）
///   底部    · 输入胶囊 + 收藏 / 评论（2026-11-26 删掉点赞）
///   最底    · 2px 进度线
///
/// **画面怎么放（定案，别再统一 cover 或统一 contain）**：
///   · 竖屏（宽/高 &lt; 1）→ `cover` 铺满整屏，溢出的部分裁掉，这才是抖音的观感；
///   · 横屏 / 方形      → `contain` 完整居中，四周留黑。
///     抖音的横屏视频也这么显示，黑底上看不出「留白」，等于既铺满又不裁坏。
///
/// **封面层必须和画面层用同一个判定** —— 见 [_coverOverlay] 的说明，
/// 两套规则并存会导致「进页面先撑满、再缩回中间一条」的跳变。
///
/// 底部三样现在都是真的：输入胶囊点开评论浮层，收藏写 `article_favorites`，
/// 评论数是 `CommentApi.list(limit: 1)` 的 total。**没有任何数字是编的**：
/// 收藏与评论都是 0 就不显示数字，编一个「1.3万」比不显示更糟。
///
/// 点赞在 2026-11-26 被删掉：服务端从来没有点赞表和接口，那一颗从上线起
/// 就是点了弹「功能待开发」的空壳，留着只会让人以为功能坏了。
class VideoPlayerCard extends StatefulWidget {
  const VideoPlayerCard({
    super.key,
    required this.detail,
    required this.active,
  });

  final ArticleDetail detail;

  /// 在竖向流里，只有当前这屏该出声该播放。
  final bool active;

  @override
  State<VideoPlayerCard> createState() => _VideoPlayerCardState();
}

class _VideoPlayerCardState extends State<VideoPlayerCard> {
  VideoPlayerController? _video;
  ja.AudioPlayer? _audio;

  bool _ready = false;
  bool _failed = false;
  bool _playing = false;

  /// 评论总数，只用于底部 💬 右侧的数字。取不到就不显示，不影响播放。
  int? _commentTotal;

  /// 我有没有收藏这篇。null = 还没查回来（不画实心、也不显示数字）。
  bool? _favorited;

  /// 这篇被收藏的总数。0 不显示数字，与评论数同一个规矩。
  int _favCount = 0;

  /// 收藏请求在飞，防连点。点赞删了之后这是底部唯一会写服务端的图标。
  bool _favBusy = false;

  /// 评论浮层是否打开。
  ///
  /// 浮层盖住 60%，画面只剩一条，继续播没有意义还白烧流量，
  /// 所以按「有覆盖层就停」的既有口径处理：开浮层即暂停，关掉才恢复。
  bool _commentsOpen = false;

  /// 封面还在不在。
  ///
  /// 视频就绪后封面先做 260ms 淡出，再等 60ms 才真正从树上摘掉：
  /// 纹理第一帧上屏有那么几十毫秒的空档，直接摘掉会闪一帧纯黑。
  bool _coverVisible = true;

  /// 左下文案块的底部留白（不含安全区）。
  ///
  /// 2026-11-23 改小红书形态后，底部重新有了操作条（输入胶囊 + 赞/藏/评），
  /// 文案必须让到它上面，否则会被盖住。数值 = 操作条 38 + 上留白 12 + 下留白 8。
  static const double _infoBottomGap = 58;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    // 评论数与视频能不能播无关，先发出去。
    // 之前放在方法末尾，视频块缺失/初始化失败会提前 return，
    // 底部 💬 就没有数字了（2026-11-23 反馈的「评论丢失」之一）。
    unawaited(_loadCommentTotal());
    // 关注状态同样不挡播放：查到再更新按钮。
    unawaited(_loadFollowState(widget.detail.item.authorId));
    // 收藏状态：和评论数并发，不串行等——两个都要打网络，串起来首屏慢一倍。
    unawaited(_loadFavoriteState());

    final block = widget.detail.videoBlock;
    if (block == null || block.url.isEmpty) {
      setState(() => _failed = true);
      return;
    }

    final v = VideoPlayerController.networkUrl(Uri.parse(block.url));
    _video = v;
    try {
      await v.initialize();
      await v.setLooping(true);
      if (!mounted) return;
      setState(() => _ready = true);
      if (widget.active) _play();
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
      return;
    }

    // 封面淡出 260ms 之后再摘掉，避免一层透明但仍在布局的封面压着。
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 320), () {
        if (mounted) setState(() => _coverVisible = false);
      }),
    );

    final audioUrl = widget.detail.audioUrl;
    if (audioUrl.isNotEmpty) {
      final a = ja.AudioPlayer();
      _audio = a;
      try {
        await a.setUrl(audioUrl);
        await a.setLoopMode(ja.LoopMode.one);
        await a.setVolume(0.9);
      } catch (_) {
        // 音频加载失败不该让视频也播不了，静默降级成只有原声。
        _audio = null;
      }
    }
  }

  void _play() {
    _video?.play();
    _audio?.play();
    setState(() => _playing = true);
  }

  void _pause() {
    _video?.pause();
    _audio?.pause();
    setState(() => _playing = false);
  }

  void _toggle() {
    if (!_ready) return;
    _playing ? _pause() : _play();
  }

  /// 打开评论浮层（2026-11-22 从「待开发」改为真入口）。
  /// 关掉后只有当前这张卡是 active 才恢复播放——中途滑走就不该出声。
  Future<void> _openComments() async {
    setState(() => _commentsOpen = true);
    _pause();
    await CommentPanel.show(
      context,
      articleId: widget.detail.item.id,
      currentUserId: AuthStore.instance.user?.id ?? 0,
    );
    if (!mounted) return;
    setState(() => _commentsOpen = false);
    if (widget.active) _play();
  }

  @override
  void didUpdateWidget(covariant VideoPlayerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 详情被 _load 换成新对象时（id 变化），评论数要跟着重取。
    if (widget.detail.item.id != oldWidget.detail.item.id) {
      unawaited(_loadCommentTotal());
    }
    if (widget.active == oldWidget.active) return;
    if (widget.active && !_commentsOpen) {
      _play();
    } else {
      _pause();
      // 滑走的视频回到开头，下次滑回来从头看。
      _video?.seekTo(Duration.zero);
      _audio?.seek(Duration.zero);
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    _audio?.dispose();
    super.dispose();
  }

  // ---- 关注 ----

  /// null = 还没查到（按钮先按「关注」显示，点一下会去关注）。
  bool? _following;

  /// 拉一次作者的公开资料，拿到「我有没有关注他」。
  ///
  /// 失败不重试、不提示：按钮默认显示「关注」，点了照样能关注成功。
  Future<void> _loadFollowState(int authorId) async {
    final me = AuthStore.instance.user;
    if (me == null || me.id == authorId) return;
    try {
      final p = await ProfileApi.get(authorId);
      if (!mounted) return;
      setState(() => _following = p.isFollowing);
    } catch (_) {}
  }

  Future<void> _toggleFollow(int authorId) async {
    if (AuthStore.instance.user == null) {
      final ok = await Navigator.of(context).push(LoginPage.route());
      if (ok != true || !mounted) return;
    }
    try {
      final r = (_following ?? false)
          ? await FollowApi.unfollow(authorId)
          : await FollowApi.follow(authorId);
      if (!mounted) return;
      setState(() => _following = r.isFollowing);
      // 取关后首页关注流里不该再出现他的帖子：清掉那一页缓存。
      if (!r.isFollowing) {
        unawaited(FollowCache.instance.clearFeed(AuthStore.instance.user?.id ?? 0));
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      showTodo(context, e.message);
    }
  }

  /// 左下角的关注按钮。已关注时变灰、文案改「已关注」，点了取消关注。
  /// 关注按钮的显示条件：自己不发关注，其他人（含未登录）都显示。
  ///
  /// 抽成函数是因为排版要提前知道「这一行有没有关注按钮」——
  /// 有才给它留位置，没有就不该留一条空白。
  bool _showFollow(int authorId) {
    final me = AuthStore.instance.user;
    return me == null || me.id != authorId;
  }

  Widget _followChip(int authorId) {
    if (!_showFollow(authorId)) return const SizedBox.shrink();
    final on = _following == true;
    return GestureDetector(
      onTap: () => _toggleFollow(authorId),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: on ? Colors.white24 : AppColors.danger,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          on ? '已关注' : '关注',
          style: const TextStyle(
            fontSize: 11.5,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  /// 拉一次评论总数给底部 💬 用。
  ///
  /// 只取 1 条（服务端第一页才返回 total），失败静默——数字不是关键路径。
  Future<void> _loadCommentTotal() async {
    try {
      final page = await CommentApi.list(widget.detail.item.id, limit: 1);
      if (!mounted) return;
      setState(() => _commentTotal = page.total);
    } catch (_) {
      // 取不到数字就不显示，不打扰用户。
    }
  }

  /// 拉一次收藏状态。失败静默：图标保持空心，用户点一下也能知道结果。
  Future<void> _loadFavoriteState() async {
    try {
      final st = await ArticleApi.favoriteState(widget.detail.item.id);
      if (!mounted) return;
      setState(() {
        _favorited = st.favorited;
        _favCount = st.count;
      });
    } catch (_) {
      // 查不到就不表态，不画假状态。
    }
  }

  /// 收藏 / 取消收藏。
  ///
  /// 先乐观更新，失败再回滚：这一步只是写一行自己看得见的状态，
  /// 等 300ms 网络回来才变色，手感像卡住了。
  Future<void> _toggleFavorite() async {
    if (_favBusy) return;
    if (!AuthStore.instance.isLoggedIn) {
      final ok = await Navigator.of(context).push<bool>(LoginPage.route());
      if (ok != true || !mounted) return;
      // 登录回来先把服务端状态拉一次，避免本地还是匿名时的 false。
      await _loadFavoriteState();
      if (!mounted) return;
    }

    final id = widget.detail.item.id;
    final want = !(_favorited ?? false);
    setState(() {
      _favBusy = true;
      _favorited = want;
      _favCount = (_favCount + (want ? 1 : -1)).clamp(0, 1 << 30);
    });
    try {
      final st =
          want ? await ArticleApi.favorite(id) : await ArticleApi.unfavorite(id);
      if (!mounted) return;
      // 用服务端回的真实数字覆盖本地的加减，避免并发时算错。
      setState(() {
        _favorited = st.favorited;
        _favCount = st.count;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _favorited = !want;
        _favCount = (_favCount + (want ? -1 : 1)).clamp(0, 1 << 30);
      });
      AppToast.show(context, '操作失败，请重试', tone: AppToastTone.error);
    } finally {
      if (mounted) setState(() => _favBusy = false);
    }
  }

  /// 竖屏判定：宽/高 &lt; 1。
  ///
  /// 封面层与画面层**必须共用这一个口径**，否则就会重演
  /// 「封面撑满整屏 → 视频缩成中间一条」的跳变。
  static bool _portrait(double ratio) => ratio < 1.0;

  @override
  Widget build(BuildContext context) {
    final bottomSafe = MediaQuery.of(context).padding.bottom;
    final infoBottom = bottomSafe + _infoBottomGap;

    return GestureDetector(
      onTap: _toggle,
      behavior: HitTestBehavior.opaque,
      child: ColoredBox(
        color: AppColors.videoBg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 画面在下、封面在上：就绪前封面盖着，就绪后封面淡出。
            // 这样即使纹理第一帧慢半拍，用户看到的也是封面而不是黑屏。
            if (_ready) _videoLayer(),
            if (!_failed && _coverVisible) _coverOverlay(),

            _scrims(),

            // 左下：@作者 · 日期 → 标题 → 简介。
            _infoBlock(infoBottom),

            // 底部：输入胶囊 + 赞 / 藏 / 评（2026-11-23 改小红书形态，
            // 右侧竖列与静音一并删除）。
            _bottomBar(bottomSafe),

            // 中央播放键：**播放时隐藏**，暂停时才出现。
            if (_ready && !_failed)
              Center(
                child: _CenterButton(playing: _playing, onTap: _toggle),
              ),

            if (_ready) _progress(),
            if (_failed) _failView(),
          ],
        ),
      ),
    );
  }

  // ---- 画面 ----

  /// 竖屏铺满、横屏完整。判定只看视频自身的宽高比，不做设备方向判断。
  Widget _videoLayer() {
    final v = _video!;
    final size = v.value.size;
    if (size.width <= 0 || size.height <= 0) {
      // initialize 成功后几乎不可能为 0；真为 0 就先不画，
      // 封面还盖在上面，不会露出黑屏。
      return const SizedBox.shrink();
    }

    return Positioned.fill(
      child: FittedBox(
        // 竖屏 cover：铺满，裁掉溢出的那部分；横屏 contain：整条完整显示。
        fit: _portrait(size.width / size.height)
            ? BoxFit.cover
            : BoxFit.contain,
        clipBehavior: Clip.hardEdge,
        alignment: Alignment.center,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: VideoPlayer(v),
        ),
      ),
    );
  }

  /// 首帧还没出来时铺的封面。
  ///
  /// **这里的规则必须和 [_videoLayer] 完全一致**：
  ///   · 竖屏 / 拿不到比例（回落 3:4）→ `cover` 铺满；
  ///   · 横屏 → 按封面比例框住、完整居中。
  ///
  /// 2026-11-18 晚修的 bug 就在这儿：原来一律 `cover` 铺满整屏，
  /// 而视频层对横屏用 `contain`。于是一条 1280×720 的视频进页面时，
  /// 封面先被放大 1.17 倍撑成满屏（左右各裁掉约 550px），
  /// 视频一就绪又缩成中间一条 —— 用户看到的就是
  /// 「先猛地变大、再变回正常」。竖屏视频两层都是 cover，所以看不出来，
  /// 这就是「有时候」的全部来源。
  ///
  /// 比例用 `item.aspectRatio`（服务端下发的 coverWidth/coverHeight）：
  /// 封面是发布时从视频首帧截的，比例天然等于视频；而且截图已经应用过
  /// 旋转元数据，比视频块的原始宽高更可靠。
  Widget _coverOverlay() {
    final item = widget.detail.item;
    final cover = item.coverUrl;
    if (cover.isEmpty) return const SizedBox.shrink();

    final img = AppImage(
      url: ImageUrl.feed(cover),
      fit: BoxFit.cover,
      placeholderColor: AppColors.videoBg,
    );

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _ready ? 0 : 1,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
        child: _portrait(item.aspectRatio)
            ? SizedBox.expand(child: img)
            : Center(
                child: AspectRatio(aspectRatio: item.aspectRatio, child: img),
              ),
      ),
    );
  }

  /// 上下两条压暗。
  ///
  /// 上面那条给状态栏与顶栏垫底（否则白字压在亮画面上会消失），
  /// 下面那条给文案垫底。中间两段必须全透明，不然视频会被压暗成灰片。
  Widget _scrims() {
    return Positioned.fill(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [
                Color(0x80000000),
                Color(0x00000000),
                Color(0x00000000),
                Color(0xCC000000),
              ],
              stops: const [0.0, 0.16, 0.48, 1.0],
            ),
          ),
        ),
      ),
    );
  }

  Widget _failView() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.videocam_off_outlined, size: 42, color: Colors.white38),
          SizedBox(height: 10),
          Text(
            '这条视频暂时放不了',
            style: TextStyle(fontSize: 13, color: Colors.white70),
          ),
        ],
      ),
    );
  }

  // ---- 左下信息 ----

  Widget _infoBlock(double bottom) {
    final d = widget.detail;
    return Positioned(
      left: 16,
      right: 16,
      bottom: bottom,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // 作者行：头像 + 昵称 + 关注。2026-11-23 改小红书形态后，
          // 头像从右侧列挪到这里；关注仍没做，点了给提示。
          Row(
            children: [
              GestureDetector(
                onTap: () {
                  if (d.item.authorId <= 0) return;
                  Navigator.of(context).push(
                    ProfileDetailPage.route(d.item.authorId),
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.9),
                      width: 1.2,
                    ),
                  ),
                  child: AvatarImage(
                    url: d.item.authorAvatar,
                    size: 30,
                    name: d.item.authorName,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // 昵称 → 会员码 → 时间。昵称是唯一可压缩的（超长省略），
              // 会员码与时间是固定宽度——这一行右边还有关注与分享要占位。
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        d.item.authorName.isEmpty
                            ? '匿名用户'
                            : d.item.authorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (d.item.authorMemberLabel != null) ...[
                      const SizedBox(width: 6),
                      AuthorMemberTag(
                        label: d.item.authorMemberLabel!,
                        isVanity: d.item.authorIsVanity,
                        dark: true,
                      ),
                    ],
                    // 发布时间放作者名右边同一行（对应「@作者 · 日期」的版式）。
                    const SizedBox(width: 6),
                    Text(
                      formatArticleTime(d.item.publishedAt),
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.62),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // 视频页是深色蒙层：图标用白色，其余与图文页同一套面板。
              GestureDetector(
                onTap: () => ShareSheet.show(context, d.item),
                behavior: HitTestBehavior.opaque,
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: ShareIcon(color: Colors.white, size: 24),
                ),
              ),
            ],
          ),
          // 标题与「关注」同行：作者行已经有 头像 + 昵称 + 会员码 + 时间 + 分享，
          // 再塞一颗关注按钮会把昵称压到一个字——关注按钮跟标题同级更松弛。
          // 没有标题时这一行只放关注（右对齐），不会多出一条空白。
          if (d.item.title.isNotEmpty || _showFollow(d.item.authorId)) ...[
            const SizedBox(height: 7),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: d.item.title.isEmpty
                      ? const SizedBox.shrink()
                      : Text(
                          d.item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            height: 1.4,
                            color: Colors.white,
                          ),
                        ),
                ),
                if (_showFollow(d.item.authorId)) ...[
                  const SizedBox(width: 10),
                  _followChip(d.item.authorId),
                ],
              ],
            ),
          ],
          if (d.intro.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              d.intro,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: Colors.white70,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---- 底部操作条（2026-11-23 小红书形态） ----

  /// 底部：输入胶囊 + 收藏 / 评论。
  ///
  /// 2026-11-26 删掉点赞：服务端从来没有点赞表和接口，那一颗从上线起就是
  /// 点了弹「功能待开发」的空壳。收藏有真实接口，接上了；评论一直是真的。
  Widget _bottomBar(double bottomSafe) {
    return Positioned(
      left: 12,
      right: 12,
      bottom: bottomSafe + 8,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: _openComments,
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(19),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
                alignment: Alignment.centerLeft,
                child: const Text(
                  '说点什么…',
                  style: TextStyle(fontSize: 13, color: Colors.white70),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          _bottomAction(
            _favorited == true ? Icons.star_rounded : Icons.star_border_rounded,
            _toggleFavorite,
            _favCount > 0 ? _favCount : null,
            // 已收藏给金色：这是全 App 唯一表示「已收藏」的颜色，
            // 黑底上用金色比紫更清楚，和「靓号」用的是同一颗令牌。
            active: _favorited == true,
          ),
          _bottomAction(
            Icons.mode_comment_outlined,
            _openComments,
            _commentTotal,
          ),
        ],
      ),
    );
  }

  /// 底部一个图标 + 可选数字。数字未知或为 0 时不占位。
  ///
  /// [active] 为真时图标与数字换成金色（已收藏）。只有收藏用得到，
  /// 评论永远是白的——它没有「已」这个状态。
  Widget _bottomAction(
    IconData icon,
    VoidCallback onTap,
    int? count, {
    bool active = false,
  }) {
    final show = count != null && count > 0;
    final color = active ? AppColors.gold : Colors.white;
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 26,
                color: color,
                shadows: const [
                  Shadow(color: Color(0x66000000), blurRadius: 6),
                ],
              ),
              if (show) ...[
                const SizedBox(width: 3),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---- 底部 ----

  Widget _progress() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: IgnorePointer(
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: _video!,
          builder: (context, value, _) {
            final total = value.duration.inMilliseconds;
            final pos = value.position.inMilliseconds;
            final pct = total > 0 ? (pos / total).clamp(0.0, 1.0) : 0.0;
            return SizedBox(
              height: 2,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0x33FFFFFF)),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: pct,
                    child: const ColoredBox(color: AppColors.primary),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 中央的播放/暂停按钮。
///
/// 为什么不用 `Icons.pause` / `Icons.play_arrow`：Material 的图标
/// 笔画偏细、圆角偏小，压在视频上会「糊」进画面里。这里自己画，
/// 双竖条固定 7×30、间距 8、圆角 2.5，三角用描边+填充叠出圆角，
/// 在 64 的圆里既饱满又不笨重。
///
/// 播放时整颗淡出到 0 并让出点击（视觉上就是「不挡画面」），
/// 暂停时才以 95% 不透明度出现。
class _CenterButton extends StatelessWidget {
  const _CenterButton({required this.playing, required this.onTap});

  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: playing,
      child: AnimatedOpacity(
        opacity: playing ? 0 : 0.95,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              // 黑底上用半透明黑圆 + 白色图形，压在亮画面上也不会糊。
              color: Colors.black.withValues(alpha: 0.34),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: playing ? const _PauseGlyph() : const _PlayGlyph(),
          ),
        ),
      ),
    );
  }
}

/// 双竖条：宽 7、高 30、间距 8、圆角 2.5。
class _PauseGlyph extends StatelessWidget {
  const _PauseGlyph();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _bar(),
        const SizedBox(width: 8),
        _bar(),
      ],
    );
  }

  Widget _bar() {
    return Container(
      width: 7,
      height: 30,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(2.5),
      ),
    );
  }
}

/// 实心三角，右侧留一点视觉余量（几何居中会显得偏左）。
class _PlayGlyph extends StatelessWidget {
  const _PlayGlyph();

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(3, 0),
      child: CustomPaint(
        size: const Size(24, 30),
        painter: _TrianglePainter(),
      ),
    );
  }
}

class _TrianglePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, size.height / 2)
      ..lineTo(0, size.height)
      ..close();

    // 先描一圈同色粗边再填充，等于把三个尖角磨圆。
    // 比手写三次贝塞尔短得多，64 圆里放大看也不会有尖刺感。
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, stroke);
    canvas.drawPath(path, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
