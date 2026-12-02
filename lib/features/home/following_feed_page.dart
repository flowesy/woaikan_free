import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/image_disk_cache.dart';
import '../../core/image_url.dart';
import '../../core/follow_cache.dart';
import '../article/article_api.dart';
import '../article/article_detail_page.dart';
import '../article/article_models.dart';
import '../article/video_page.dart';
import '../article/widgets/waterfall_feed.dart';
import '../auth/auth_store.dart';
import '../auth/login_page.dart';

/// 首页「关注」页。
///
/// 与推荐页最大的不同是**取数时机**（用户 2026-11-23 定）：
///   · 冷启动、切 tab、从别的页面返回 —— 只读本地缓存，不发请求；
///   · 下拉刷新、重新登录后的第一次 —— 才请求服务端并回写缓存。
///
/// 唯一例外是「本地一条都没有」：这时读缓存等于空白，不请求就是一片白，
/// 所以第一次进来会主动拉一次。之后不再自动拉。
class FollowingFeedPage extends StatefulWidget {
  const FollowingFeedPage({
    super.key,
    required this.active,
    required this.onExplore,
  });

  /// 是否是当前选中的一级 tab。切回来时不重拉（只读缓存）。
  final bool active;

  /// 空态里的「去逛逛」：切到推荐页。
  final VoidCallback onExplore;

  @override
  State<FollowingFeedPage> createState() => _FollowingFeedPageState();
}

class _FollowingFeedPageState extends State<FollowingFeedPage>
    with AutomaticKeepAliveClientMixin {
  final _scroll = ScrollController();

  final List<ArticleItem> _items = [];
  String _cursor = '';
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String _error = '';

  /// 有没有为这个账号读过一次缓存。切账号时重置。
  int _readForUid = 0;

  /// 右下角那个「刷新」小按钮要等 10 秒才淡入。
  ///
  /// 为什么要有它：关注流平时只读本地缓存，长时间不刷新就可能还挂着
  /// 别人已经删掉的帖子。给一个不打扰的手动刷新入口，比自动轮询干净。
  Timer? _refreshHintTimer;
  bool _showRefreshBtn = false;

  static const _refreshHintDelay = Duration(seconds: 10);

  @override
  bool get wantKeepAlive => true;

  int get _uid => AuthStore.instance.user?.id ?? 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    if (widget.active) _bootstrap();
  }

  @override
  void dispose() {
    _refreshHintTimer?.cancel();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// 重新开始 10 秒计时，并把按钮先藏起来。
  ///
  /// 计时起点是「首屏已经有内容」而不是「用户手动下拉过」：如果只认下拉，
  /// 那些从不下拉的人永远看不到这个入口，等于没做。
  void _armRefreshHint() {
    _refreshHintTimer?.cancel();
    if (!mounted) return;
    if (_showRefreshBtn) setState(() => _showRefreshBtn = false);
    _refreshHintTimer = Timer(_refreshHintDelay, () {
      if (!mounted || !widget.active) return;
      setState(() => _showRefreshBtn = true);
    });
  }

  void _hideRefreshHint() {
    _refreshHintTimer?.cancel();
    _refreshHintTimer = null;
    if (_showRefreshBtn && mounted) {
      setState(() => _showRefreshBtn = false);
    }
  }

  Future<void> _tapRefresh() async {
    _hideRefreshHint();
    await _load(refresh: true);
  }

  @override
  void didUpdateWidget(covariant FollowingFeedPage old) {
    super.didUpdateWidget(old);
    if (old.active && !widget.active) {
      // 切走：计时作废。不然切回来第一眼就是个小按钮，像「有新内容」。
      _hideRefreshHint();
    }
    if (!old.active && widget.active) {
      // 切回来：只读缓存，不请求。账号变了才重新来一遍。
      if (_readForUid != _uid) {
        _bootstrap();
      } else {
        _reloadFromCache();
      }
      _armRefreshHint();
    }
  }

  Future<void> _bootstrap() async {
    _readForUid = _uid;
    if (_uid <= 0) {
      setState(() => _loading = false);
      return;
    }
    final cached = await FollowCache.instance.readFeed(_uid);
    if (cached != null && cached.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(cached);
        _loading = false;
        // 缓存只有第一页，往下滑时再向服务端要下一页。
        _hasMore = true;
      });
      _warm(cached);
      // 首屏已经有内容了，开始计 10 秒：下拉不是唯一入口。
      _armRefreshHint();
      return;
    }
    // 本地一条都没有：这是唯一会自动请求的时机。
    await _load(refresh: true);
  }

  Future<void> _reloadFromCache() async {
    if (_uid <= 0) return;
    final cached = await FollowCache.instance.readFeed(_uid);
    if (cached == null || !mounted) return;
    setState(() {
      _items
        ..clear()
        ..addAll(cached);
    });
  }

  Future<void> _load({required bool refresh}) async {
    if (_uid <= 0) return;
    if (refresh) {
      setState(() {
        _loading = _items.isEmpty;
        _error = '';
      });
    }
    try {
      final page = await ArticleApi.feed(
        type: '',
        scope: 'following',
        cursor: refresh ? '' : _cursor,
      );
      if (!mounted) return;
      setState(() {
        if (refresh) _items.clear();
        _items.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loading = false;
        _loadingMore = false;
        _error = '';
      });
      if (refresh && page.raw.isNotEmpty) {
        unawaited(FollowCache.instance.writeFeed(_uid, page.raw));
      }
      _warm(page.items);
      // 刚拉过一次，重新计 10 秒再露按钮：刚刷完就挂个「刷新」很蠢。
      if (refresh) _armRefreshHint();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (_items.isEmpty) _error = e.message;
      });
    }
  }

  /// 封面与头像预热，和推荐页同一套。
  void _warm(List<ArticleItem> items) {
    final urls = <String>[];
    for (final item in items) {
      if (item.coverUrl.isNotEmpty) urls.add(ImageUrl.feed(item.coverUrl));
      if (item.authorAvatar.isNotEmpty) urls.add(ImageUrl.avatar(item.authorAvatar));
    }
    if (urls.isNotEmpty) unawaited(ImageDiskCache.instance.warm(urls));
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_loadingMore || !_hasMore || _loading) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 400) {
      setState(() => _loadingMore = true);
      unawaited(_load(refresh: false));
    }
  }

  /// 点卡片：视频直达播放页，图文进详情。
  ///
  /// 不许经 ArticleDetailPage 中转——中转那一下的白色 Scaffold
  /// 就是「点视频先闪白」。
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
    super.build(context);

    if (_uid <= 0) {
      return _hint(
        icon: Icons.lock_outline_rounded,
        title: '登录后查看你关注的博主',
        action: '去登录',
        onTap: () async {
          final ok = await Navigator.of(context).push(LoginPage.route());
          if (ok == true && mounted) _bootstrap();
        },
      );
    }
    if (_loading && _items.isEmpty) {
      return const SizedBox.shrink(); // 与全 App 一致：不显示加载态
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => _load(refresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.22),
            _hintBody(
              icon: _error.isEmpty
                  ? Icons.person_add_alt_1_outlined
                  : Icons.wifi_off_rounded,
              title: _error.isEmpty ? '还没有关注的人发帖' : _error,
              action: _error.isEmpty ? '去推荐看看' : '重试',
              onTap: _error.isEmpty
                  ? widget.onExplore
                  : () => _load(refresh: true),
            ),
          ],
        ),
      );
    }

    return Stack(
      children: [
        RefreshIndicator(
          color: AppColors.primary,
          onRefresh: () => _load(refresh: true),
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              WaterfallFeed(items: _items, onTap: _open),
              if (_loadingMore)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    ),
                  ),
                ),
            ],
          ),
        ),
        // 右下角悬浮刷新。不用 Positioned 包 AnimatedSlide：
        // 淡入淡出已经够了，滑动反而像「有个东西弹出来」。
        Positioned(
          right: 12,
          bottom: 12,
          child: _refreshHintButton(),
        ),
      ],
    );
  }

  /// 10 秒后才淡入的「刷新」小胶囊。
  ///
  /// 用 `AnimatedOpacity + IgnorePointer` 而不是条件渲染：藏起来的时候
  /// 组件还在树上，出现时不会触发一次布局跳动。
  Widget _refreshHintButton() {
    return IgnorePointer(
      ignoring: !_showRefreshBtn,
      child: AnimatedOpacity(
        opacity: _showRefreshBtn ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        child: GestureDetector(
          onTap: _tapRefresh,
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0x0F000000), width: 0.5),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1A000000),
                  blurRadius: 10,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.refresh_rounded, size: 16, color: AppColors.primary),
                SizedBox(width: 5),
                Text(
                  '刷新',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _hint({
    required IconData icon,
    required String title,
    required String action,
    required VoidCallback onTap,
  }) {
    return Center(child: _hintBody(icon: icon, title: title, action: action, onTap: onTap));
  }

  Widget _hintBody({
    required IconData icon,
    required String title,
    required String action,
    required VoidCallback onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 40, color: AppColors.textTertiary),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 14),
        TextButton(
          onPressed: onTap,
          child: Text(action, style: const TextStyle(color: AppColors.primary)),
        ),
      ],
    );
  }
}
