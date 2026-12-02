import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/image_disk_cache.dart';
import '../../core/image_url.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/avatar_image.dart';
import '../../widgets/disk_image.dart';
import '../../widgets/image_viewer_page.dart';
import '../../widgets/share_icon.dart';
import '../auth/auth_store.dart';
import '../auth/login_page.dart';
import '../profile/profile_detail_page.dart';
import 'article_api.dart';
import 'review_edit_page.dart';
import 'widgets/content_action_sheet.dart';
import 'article_models.dart';
import 'comment_api.dart';
import 'share_sheet.dart';
import 'video_page.dart';
import '../../widgets/author_member_tag.dart';
import 'widgets/comment_input_bar.dart';
import 'widgets/comment_section.dart';
import 'widgets/comment_theme.dart';

/// 图文详情。
///
/// 正文按块的顺序渲染：文字块排版、图片块通栏。
/// 图片宽度撑满、高度按原图比例，所以服务端必须存宽高——
/// 否则图片加载完会有一段"页面往上跳"的过程。
class ArticleDetailPage extends StatefulWidget {
  const ArticleDetailPage({super.key, required this.id});

  final int id;

  @override
  State<ArticleDetailPage> createState() => _ArticleDetailPageState();
}

class _ArticleDetailPageState extends State<ArticleDetailPage> {
  ArticleDetail? _detail;
  bool _loading = true;
  String _error = '';

  /// 评论区。用 GlobalKey 做局部更新：发完评论只插一条，不重查整页，
  /// 否则用户刚滑到评论区就被弹回顶部。
  final _commentKey = GlobalKey<CommentSectionState>();
  final _scroll = ScrollController();

  /// 当前正在回复哪一条（一级或楼层），为空表示发一级评论。
  CommentItem? _replyTarget;

  /// 我有没有收藏这篇。null = 还没查回来（画空心星，不显示数字）。
  bool? _favorited;

  /// 这篇被收藏的总数。0 不显示，与视频页同一个规矩。
  int _favCount = 0;

  /// 收藏请求在飞，防连点。
  bool _favBusy = false;

  /// 正文里每个 @ 的点击识别器。
  ///
  /// `TextSpan` 不会替我们回收 recognizer，每次 build 新建一批、旧的必须当场
  /// dispose——漏一次就是一处泄漏，来回进出详情页会越攒越多。
  final _mentionTaps = <TapGestureRecognizer>[];

  void _clearMentionTaps() {
    for (final r in _mentionTaps) {
      r.dispose();
    }
    _mentionTaps.clear();
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // 列表点进来时已经预取过（`ArticleApi.prefetch`），这里多半直接命中：
    // 首帧就是完整内容，不出现任何加载态。没命中才走静默白屏。
    final hit = ArticleApi.cached(widget.id);
    if (hit != null) {
      _detail = hit;
      _loading = false;
    }
    _load(silent: hit != null);
    // 收藏状态与详情并发：它只影响底部那颗星，不该拖慢正文首帧。
    _loadFavoriteState();
  }

  /// 拉一次收藏状态。失败静默——星保持空心，点一下照样能知道结果。
  Future<void> _loadFavoriteState() async {
    try {
      final st = await ArticleApi.favoriteState(widget.id);
      if (!mounted) return;
      setState(() {
        _favorited = st.favorited;
        _favCount = st.count;
      });
    } catch (_) {
      // 查不到就不表态，不画假状态。
    }
  }

  /// 收藏 / 取消收藏。乐观更新 + 失败回滚，与视频页同一套。
  Future<void> _toggleFavorite() async {
    if (_favBusy) return;
    if (!AuthStore.instance.isLoggedIn) {
      final ok = await Navigator.of(context).push<bool>(LoginPage.route());
      if (ok != true || !mounted) return;
      await _loadFavoriteState();
      if (!mounted) return;
    }

    final want = !(_favorited ?? false);
    setState(() {
      _favBusy = true;
      _favorited = want;
      _favCount = (_favCount + (want ? 1 : -1)).clamp(0, 1 << 30);
    });
    try {
      final st =
          want ? await ArticleApi.favorite(widget.id) : await ArticleApi.unfavorite(widget.id);
      if (!mounted) return;
      // 用服务端回的真实数字覆盖本地加减，并发时不会算歪。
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

  @override
  void dispose() {
    _clearMentionTaps();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// 滚到接近底部时让评论区加载下一页。评论是页面的一部分，
  /// 没有自己的滚动条，只能靠页面的滚动位置来触发。
  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 900) {
      _commentKey.currentState?.loadMore();
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = '';
      });
    }
    try {
      final d = await ArticleApi.detail(widget.id);
      if (!mounted) return;

      // 视频帖点进来应该直接是全屏播放，而不是图文版式。
      if (d.item.isVideo) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => VideoPage(articleId: widget.id)),
        );
        return;
      }
      setState(() {
        _detail = d;
        _loading = false;
      });
      // 正文图也预热：用户点进一篇文章时是联网的，顺手把图存下来，
      // 之后再进（或断网）就能直接读盘。key 必须和 AppImage 显示时一致，
      // 都过 ImageUrl.detail，存原图地址是命中不了的。
      unawaited(ImageDiskCache.instance.warm(
        d.blocks
            .where((b) => b.isImage && b.url.isNotEmpty)
            .map((b) => ImageUrl.detail(b.url)),
      ));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  /// 底部操作面板：修改 / 删除。审核中只有「删除」。
  Future<void> _openActions() async {
    final st = _detail?.item.status;
    final canEdit = st == 'rejected' || st == 'published';
    final action = await showContentActionSheet(context, canEdit: canEdit);
    if (action == null || !mounted) return;
    if (action == ContentAction.edit) {
      await _edit();
    } else {
      await _delete();
    }
  }

  /// 被驳回的稿子从详情页直接进编辑。通过后再回来时清掉详情缓存，
  /// 否则会拿旧对象（状态还是 rejected）重画。
  Future<void> _edit() async {
    final d = _detail;
    if (d == null) return;
    final changed = await Navigator.of(context).push(ReviewEditPage.route(d));
    if (changed == true && mounted) {
      ArticleApi.invalidate(widget.id);
      await _load(silent: true);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条图文'),
        content: const Text('删除后别人看不到，也无法恢复。图片文件会保留一份，但不再展示。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ArticleApi.delete(widget.id);
      ArticleApi.invalidate(widget.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  bool get _isMine {
    final me = AuthStore.instance.user?.id;
    return me != null && me == _detail?.item.authorId;
  }

  @override
  Widget build(BuildContext context) {
    // 键盘高度。输入条自己跟着它上移，而不是交给 Scaffold 的 bottomNavigationBar——
    // 后者在部分机型/edge-to-edge 下不会上移，输入框会被键盘盖住（2026-11-22 修的 bug）。
    final kb = MediaQuery.of(context).viewInsets.bottom;

    return Scaffold(
      backgroundColor: Colors.white,
      // 必须关掉：键盘弹起时既让 Scaffold 收缩 body、又让输入条自己上移，
      // 会双份挤压，列表会跳。
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (_isMine)
            IconButton(
              icon: const Icon(Icons.more_horiz_rounded),
              tooltip: '更多',
              onPressed: _openActions,
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          _body(kb),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedPadding(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.only(bottom: kb),
              child: Padding(
                // 底部只让开系统手势条，且用 viewPadding（固定值）。
                // 用 padding 的话键盘弹起时它会变成 0，底部间距忽大忽小，
                // 看起来就像「没贴住底」。
                padding: EdgeInsets.only(
                  bottom: kb > 0 ? 0 : MediaQuery.of(context).viewPadding.bottom,
                ),
                child: AnimatedBuilder(
                  animation: AuthStore.instance,
                  builder: (context, _) {
                    final me = AuthStore.instance.user;
                    return CommentInputBar(
                      theme: CommentTheme.light,
                      replyTarget: _replyTarget,
                      onCancelReply: () => setState(() => _replyTarget = null),
                      canComment: me != null,
                      onBlockedTap: _needLogin,
                      onSend: _sendComment,
                      // 底部右边多两颗：收藏 + 评论。只加这两颗，
                      // 正文、图片、作者行、评论区的版式一个像素不动。
                      favoriteAction: _favoriteAction(),
                      showCommentAction: true,
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _needLogin() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('登录后才能评论'),
        duration: Duration(milliseconds: 1600),
      ),
    );
  }

  /// 发评论 / 楼层回复。返回 true 时输入框自己清空。
  /// 底部那颗收藏星。
  ///
  /// 选中色用**深金** `goldOnSoftSub` 而不是 `AppColors.gold`：纯金在白底上
  /// 只有 1.9:1，星会糊成一团浅黄。视频页用浅金是因为那边是黑底，
  /// 两处是同一个色系的两个明度，语义一致、各自可读。
  Widget _favoriteAction() {
    final on = _favorited == true;
    final color = on ? AppColors.goldOnSoftSub : AppColors.textSecondary;
    return GestureDetector(
      onTap: _toggleFavorite,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        button: true,
        label: on ? '取消收藏' : '收藏',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                on ? Icons.star_rounded : Icons.star_border_rounded,
                size: 24,
                color: color,
              ),
              // 0 不显示数字：编一个比不显示更糟，与评论数同一个规矩。
              if (_favCount > 0) ...[
                const SizedBox(width: 2),
                Text(
                  '$_favCount',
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

  Future<bool> _sendComment(String text) async {
    final me = AuthStore.instance.user;
    if (me == null) {
      // 点发送时可能令牌刚好过期，这里再兜一次。
      final ok = await Navigator.of(context).push(LoginPage.route());
      if (ok == true) _needLoginRetry();
      return false;
    }
    final target = _replyTarget;
    try {
      final c = await sendComment(
        articleId: widget.id,
        text: text,
        target: target,
      );
      if (!mounted) return false;
      if (target == null) {
        _commentKey.currentState?.prepend(c);
        // 收键盘 → 等布局稳定 → 把自己那条滚到屏幕正中。
        // 不收键盘就先滚，键盘收起会在 180ms 内改一次高度，滚动会被拽回去。
        FocusScope.of(context).unfocus();
        Future<void>.delayed(const Duration(milliseconds: 200), () {
          if (!mounted) return;
          _commentKey.currentState?.focusItem(c.id);
        });
      } else {
        _commentKey.currentState?.bumpReplies(
          target.parentId > 0 ? target.parentId : target.id,
        );
      }
      setState(() => _replyTarget = null);
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
      return false;
    }
  }

  /// 登录回来后只提示一句「再点一次发送」，不自动重发——
  /// 自动重发会让用户不知道刚才那条到底发没发。
  void _needLoginRetry() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已登录，请再次点击发送'),
        duration: Duration(milliseconds: 1800),
      ),
    );
  }

  Future<void> _deleteComment(CommentItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        content: const Text('删除这条评论？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消', style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await CommentApi.remove(item.id);
      if (!mounted) return;
      _commentKey.currentState?.removeLocal(item.id);
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  Widget _body(double kb) {
    if (_loading) {
      // 完全不显示加载态（用户 2026-11-22 定：不要转圈、不要骨架）。
      // 正常情况下预取已命中，走不到这里；网络慢时是纯白，宁可空也不给"假组件"。
      return const SizedBox.shrink();
    }
    if (_error.isNotEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.visibility_off_outlined,
              size: 40,
              color: AppColors.textTertiary,
            ),
            const SizedBox(height: 12),
            Text(
              _error,
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('返回', style: TextStyle(color: AppColors.primary)),
            ),
          ],
        ),
      );
    }

    final d = _detail!;
    final mentionMap = {
      for (final m in d.mentions) m.userId: m.nickname,
    };
    // 上一帧的 @ 点击器用完就扔，紧跟着的 _blockView 会重建一批。
    _clearMentionTaps();

    // 顶部轮播用的图，按原顺序取；空图块直接跳过。
    // 高度是固定值（屏高 60%），所以这里只需要地址，不需要各自的宽高比。
    final images = [
      for (final b in d.blocks)
        if (b.isImage && b.url.isNotEmpty) b.url,
    ];

    // 2026-11-23：图片要通栏到屏幕两边，所以 ListView 不再带左右边距，
    // 由这里给「除图片以外」的每个块单独补 18。评论区自己管边距（hPadding: 18）。
    Widget pad(Widget w) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: w,
        );

    return ListView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(
        0,
        4,
        0,
        // 输入条高度 + 安全区 + 键盘高度：最后一条评论不能被压住。
        70 + (kb > 0 ? 0 : MediaQuery.of(context).viewPadding.bottom) + kb,
      ),
      children: [
        // 审核态只有作者本人能进到这里（别人 404），所以直接展示。
        if (d.item.status != 'published') ...[
          _ReviewBanner(status: d.item.status, note: d.item.reviewNote),
          const SizedBox(height: 6),
        ],
        pad(
          Text(
            d.item.title,
            style: const TextStyle(
              fontSize: 21,
              height: 1.42,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 12),
        pad(_AuthorRow(item: d.item)),
        const SizedBox(height: 12),
        // 图片全部提到顶部做轮播（2026-11-23）：默认只占一张的位置，
        // 左右滑看其余，点击进大图。正文里不再逐张竖排。
        // 宽度撑满屏幕（通栏），高度由每张图自己的比例决定。
        _GalleryHeader(
          images: images,
          onTap: _openImage,
        ),
        if (images.isNotEmpty) const SizedBox(height: 16),
        // 正文只渲染文字块，图片已在上面。
        for (final b in d.blocks)
          if (!b.isImage) pad(_blockView(b, mentionMap)),
        if (d.topics.isNotEmpty) ...[
          const SizedBox(height: 18),
          pad(
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in d.topics)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3EFFE),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '#$t',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (d.item.isPrivate) ...[
          const SizedBox(height: 18),
          pad(
            Row(
              children: const [
                Icon(Icons.lock_outline_rounded,
                    size: 14, color: AppColors.textTertiary),
                SizedBox(width: 5),
                Text(
                  '仅自己可见',
                  style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        const Divider(height: 1, color: AppColors.divider),
        const SizedBox(height: 6),
        // 评论区是页面的一部分：用户往下滑就到，不弹浮层。
        CommentSection(
          key: _commentKey,
          articleId: widget.id,
          theme: CommentTheme.light,
          hPadding: 18,
          currentUserId: AuthStore.instance.user?.id ?? 0,
          onReply: (target) {
            if (AuthStore.instance.user == null) {
              _needLogin();
              return;
            }
            setState(() => _replyTarget = target);
          },
          onDelete: _deleteComment,
        ),
      ],
    );
  }

  /// 点正文图看大图：全文的图按顺序带进去，可左右翻。
  /// 看图用原图地址（去掉 imageMogr2 的缩略参数），否则放大后是一张糊图。
  void _openImage(String url) {
    final d = _detail;
    if (d == null) return;
    final urls = d.blocks
        .where((b) => b.isImage && b.url.isNotEmpty)
        .map((b) => ImageUrl.original(b.url))
        .toList();
    if (urls.isEmpty) return;
    final i = urls.indexOf(ImageUrl.original(url));
    Navigator.of(context).push(
      ImageViewerPage.route(
        items: [for (final u in urls) ViewerItem(url: u)],
        index: i < 0 ? 0 : i,
      ),
    );
  }

  Widget _blockView(ArticleBlock b, Map<int, String> mentionMap) {
    if (b.isText) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SelectableText.rich(
          TextSpan(
            children: _mentionSpans(
              b.text,
              mentionMap,
              const TextStyle(
                fontSize: 15.5,
                height: 1.75,
                color: AppColors.textPrimary,
              ),
              sink: _mentionTaps,
              onTap: (uid) =>
                  Navigator.of(context).push(ProfileDetailPage.route(uid)),
            ),
          ),
        ),
      );
    }

    if (b.isImage) {
      if (b.url.isEmpty) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: GestureDetector(
          onTap: () => _openImage(b.url),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AspectRatio(
              aspectRatio: b.aspectRatio,
              // 详情图也走缩略（1440 宽），但比列表大一档：
              // 正文里的图是「看内容」，给原图会白烧几兆流量。
              child: AppImage(
                url: ImageUrl.detail(b.url),
                fit: BoxFit.cover,
                placeholderColor: const Color(0xFFF3F1F9),
              ),
            ),
          ),
        ),
      );
    }

    // 视频块理论上不出现在图文里（服务端会拒绝），这里只做兜底入口。
    if (b.isVideo && b.url.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => VideoPage(articleId: widget.id)),
          ),
          child: Container(
            height: 180,
            decoration: BoxDecoration(
              color: AppColors.videoBg,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: const Icon(
              Icons.play_circle_fill_rounded,
              size: 46,
              color: Colors.white70,
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// 把正文里的 `@[用户ID]` 换成人能看的高亮昵称，并挂上点击。
///
/// 存 ID 而不是昵称，是因为昵称会改、会重名；显示时再换回最新昵称，
/// 这样用户改了名字，老文章里的 @ 也能跟着对上人。
///
/// [sink] 是调用方持有的 recognizer 池：这里只负责创建，释放由 State 统一做
/// （`TextSpan` 不会自动回收）。
List<TextSpan> _mentionSpans(
  String text,
  Map<int, String> mentionMap,
  TextStyle base, {
  required List<TapGestureRecognizer> sink,
  required void Function(int uid) onTap,
}) {
  final spans = <TextSpan>[];
  final re = RegExp(r'@\[(\d{1,19})\]');
  var last = 0;

  for (final m in re.allMatches(text)) {
    if (m.start > last) {
      spans.add(TextSpan(text: text.substring(last, m.start)));
    }
    final uid = int.tryParse(m.group(1) ?? '');
    final name = uid == null ? null : mentionMap[uid];
    final style = base.copyWith(
      color: AppColors.primary,
      fontWeight: FontWeight.w600,
    );
    if (uid == null || name == null || name.isEmpty) {
      // 服务端没认这个 @（没关注 / 人已注销）：当普通文字，不装作能点。
      spans.add(TextSpan(text: '@用户', style: style));
    } else {
      final r = TapGestureRecognizer()..onTap = () => onTap(uid);
      sink.add(r);
      spans.add(TextSpan(text: '@$name', style: style, recognizer: r));
    }
    last = m.end;
  }
  if (last < text.length) {
    spans.add(TextSpan(text: text.substring(last)));
  }
  return spans;
}

class _AuthorRow extends StatelessWidget {
  const _AuthorRow({required this.item});

  final ArticleItem item;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        GestureDetector(
          onTap: () {
            if (item.authorId <= 0) return;
            Navigator.of(context).push(
              ProfileDetailPage.route(item.authorId),
            );
          },
          child: AvatarImage(
            url: item.authorAvatar,
            size: 30,
            name: item.authorName,
          ),
        ),
        const SizedBox(width: 8),
        // 昵称 + 会员码 + 时间放一个 Expanded 里：昵称是唯一可压缩的，
        // 会员码与时间固定——昵称再长也不会把这两样挤出屏幕。
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  item.authorName.isEmpty ? '匿名用户' : item.authorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (item.authorMemberLabel != null) ...[
                const SizedBox(width: 6),
                AuthorMemberTag(
                  label: item.authorMemberLabel!,
                  isVanity: item.authorIsVanity,
                ),
              ],
              const SizedBox(width: 10),
              Text(
                formatArticleTime(item.publishedAt),
                style:
                    const TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
              ),
            ],
          ),
        ),
        // 分享：图文和视频都走同一套面板，私有帖会提示无法分享。
        GestureDetector(
          onTap: () => ShareSheet.show(context, item),
          behavior: HitTestBehavior.opaque,
          child: const Padding(
            padding: EdgeInsets.all(4),
            child: ShareIcon(color: Color(0xFF333333), size: 24),
          ),
        ),
      ],
    );
  }

}

/// 顶部图片轮播：固定高度画框，默认显示一张，左右滑看其余。
///
/// 2026-11-23 第四次定稿（前三版都被否，原因写在这里免得再犯）：
///   · 一版：固定比例框 + `cover` → 裁切，用户说「显示不全」；
///   · 二版：统一高度 + `contain`，高度只有 40%~62% → 横图缩得太小；
///   · 三版：通栏 + 各自比例 + 92% 屏高上限 → 长竖图能占到 90% 屏高，太高。
/// 现在（高度是用户按截图量出来定的）：
///   · 高度**恒等于屏高 60%**，图片 `contain` 居中，**不放大、不裁切**；
///   · 图比框矮（横图）→ 上下留白；
///   · 图比框高（长竖图）→ 整体缩小，左右留白；
///   · 3:4 竖图 → 严丝合缝（截图里就是这种：1080×1440，正好 60%）。
/// 因为高度是常量，翻页不跳，也就不需要 AnimatedSize 与 ClipRect 了。
/// 单图不显示页码。
class _GalleryHeader extends StatefulWidget {
  const _GalleryHeader({required this.images, required this.onTap});

  final List<String> images;
  final void Function(String url) onTap;

  @override
  State<_GalleryHeader> createState() => _GalleryHeaderState();
}

class _GalleryHeaderState extends State<_GalleryHeader> {
  /// 图片区高度 = 屏高 × 60%。2026-11-23 按用户截图实测（1080×1440 / 屏高 2400）。
  ///
  /// 用「屏高比例」而不是固定 dp：换机型时图片与屏幕的相对占比一致，
  /// 小屏不会被一个写死的 480dp 撑掉大半屏。
  static const double _heightFactor = 0.60;

  int _page = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.images.isEmpty) return const SizedBox.shrink();

    final h = MediaQuery.sizeOf(context).height * _heightFactor;

    return SizedBox(
      height: h,
      width: double.infinity,
      child: Stack(
        children: [
          PageView.builder(
            itemCount: widget.images.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) {
              final url = widget.images[i];
              return GestureDetector(
                onTap: () => widget.onTap(url),
                behavior: HitTestBehavior.opaque,
                // contain：整图可见。宽图上下留白、长图左右留白，都不裁也不放大。
                child: SizedBox.expand(
                  child: AppImage(
                    url: ImageUrl.detail(url),
                    fit: BoxFit.contain,
                    alignment: Alignment.center,
                  ),
                ),
              );
            },
          ),
          if (widget.images.length > 1)
            Positioned(
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.42),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${_page + 1}/${widget.images.length}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}


/// 详情页顶部的审核状态条。审核中=琥珀，已驳回=红。
class _ReviewBanner extends StatelessWidget {
  const _ReviewBanner({required this.status, required this.note});

  final String status;
  final String note;

  @override
  Widget build(BuildContext context) {
    final rejected = status == 'rejected';
    return Container(
      margin: const EdgeInsets.fromLTRB(18, 4, 18, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: rejected ? const Color(0xFFFFF1F2) : const Color(0xFFFFF7EC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            rejected ? Icons.error_outline_rounded : Icons.hourglass_top_rounded,
            size: 17,
            color: rejected ? const Color(0xFFB4283C) : const Color(0xFFB26A00),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              rejected
                  ? '未通过审核${note.isEmpty ? '' : '：$note'}'
                  : '审核中，通过后其他人才能看到',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: rejected
                    ? const Color(0xFFB4283C)
                    : const Color(0xFFB26A00),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
