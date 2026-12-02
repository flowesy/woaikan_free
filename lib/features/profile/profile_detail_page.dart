import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/profile_cover_cache.dart';
import '../../core/todo.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/avatar_image.dart';
import '../article/article_api.dart';
import '../article/article_detail_page.dart';
import '../article/article_models.dart';
import '../article/video_page.dart';
import '../article/widgets/waterfall_feed.dart';
import '../auth/auth_store.dart';
import '../auth/login_page.dart';
import '../message/chat_api.dart';
import '../message/chat_page.dart';
import '../point/point_level.dart';
import '../settings/edit_profile_page.dart';
import '../../core/follow_cache.dart';
import 'follow_api.dart';
import 'follow_list_page.dart';
import 'profile_api.dart';

/// 个人主页。自己点头像、或点别人的头像都进这里。
///
/// 布局：16:9 背景图做横幅（不裁比例），头像 72 与昵称/标签/简介**全部压在图上**
/// 靠左排，不再有「压边一半」——那是上一版偏高的原因（298 → 255）。
/// 统计在图外的白区，tab 吸顶，内容区可左右滑。
///
/// 头部随滚动收起：`NestedScrollView` + `SliverOverlapAbsorber`。
/// 折叠后的顶栏用深色，白字胶囊在图上和白条上都看得清。
class ProfileDetailPage extends StatefulWidget {
  const ProfileDetailPage({
    super.key,
    required this.userId,
    this.initialTab = 0,
  });

  final int userId;

  /// 进来落在第几个 tab。0 帖子 / 1 视频 / 2 收藏 / 3 评论。
  /// 越界或对别人（只有 2 个 tab）时会被夹到合法范围，不会崩。
  final int initialTab;

  /// [initialTab] 指定进来落在第几个 tab。0 帖子 / 1 视频 / 2 收藏 / 3 评论，
  /// 只对本人（4 个 tab）有意义；「我的」页点「收藏」那一格就是靠它直接落到收藏。
  static Route<void> route(int userId, {int initialTab = 0}) =>
      MaterialPageRoute<void>(
        builder: (_) =>
            ProfileDetailPage(userId: userId, initialTab: initialTab),
      );

  @override
  State<ProfileDetailPage> createState() => _ProfileDetailPageState();
}

/// 页面内部统一的资料视图：自己与别人走同一套渲染。
class _View {
  const _View({
    required this.id,
    required this.nickname,
    required this.avatarUrl,
    required this.coverUrl,
    required this.bio,
    required this.isMe,
    this.memberCode,
    this.isVanity = false,
    this.earnedAuto,
    this.followingCount = 0,
    this.followerCount = 0,
    this.isFollowing = false,
    this.followsMe = false,
  });

  final int id;
  final String nickname;
  final String avatarUrl;
  final String coverUrl;
  final String bio;
  final bool isMe;

  /// 昵称右侧的会员码；null 不画胶囊。
  final int? memberCode;

  /// 靓号：会员码胶囊换金色。
  final bool isVanity;

  /// 任务累计获得。null = 从未得分，此时不画等级（不画假的 Lv.1）。
  final int? earnedAuto;

  /// 关注数 / 粉丝数：服务端读计数列，不现算。
  final int followingCount;
  final int followerCount;

  /// 我和他的关系，决定按钮显示「关注 / 已关注 / 互相关注」。
  final bool isFollowing;
  final bool followsMe;

  _View copyWith({
    int? earnedAuto,
    int? followingCount,
    int? followerCount,
    bool? isFollowing,
    bool? followsMe,
  }) =>
      _View(
        id: id,
        nickname: nickname,
        avatarUrl: avatarUrl,
        coverUrl: coverUrl,
        bio: bio,
        isMe: isMe,
        memberCode: memberCode,
        isVanity: isVanity,
        earnedAuto: earnedAuto ?? this.earnedAuto,
        followingCount: followingCount ?? this.followingCount,
        followerCount: followerCount ?? this.followerCount,
        isFollowing: isFollowing ?? this.isFollowing,
        followsMe: followsMe ?? this.followsMe,
      );
}

class _ProfileDetailPageState extends State<ProfileDetailPage>
    with TickerProviderStateMixin {
  _View? _view;
  bool _loading = true;
  String _error = '';

  /// 已注销账号的墓碑资料。非空时直接画说明页，不再走正常主页结构。
  PublicProfile? _gone;

  /// 背景图的宽高比（宽 ÷ 高）。null 表示还没量出来，用默认 2.35:1 兜底。
  double? _coverAspect;

  TabController? _tab;

  /// 头部折叠进度：0 = 完全展开，1 = 只剩 toolbar。
  ///
  /// `SliverAppBar` 不对外暴露折叠比例，只能在 flexibleSpace 的
  /// `LayoutBuilder` 里用 `constraints.maxHeight` 反算；那里不能 setState，
  /// 所以算完用 postFrame 写回这个 notifier，再让按钮颜色跟着插值。
  final ValueNotifier<double> _collapse = ValueNotifier<double>(0);

  /// 自己 4 个 tab，别人 2 个（收藏 / 评论是隐私，不给别人看）。
  List<String> _labels = const [];

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _tab?.dispose();
    _collapse.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    final me = AuthStore.instance.user;
    // 自己：直接用本地资料，不请求接口（改完资料立刻能看到）。
    if (me != null && me.id == widget.userId) {
      _apply(
        _View(
          id: me.id,
          nickname: me.nickname,
          avatarUrl: me.avatarUrl,
          coverUrl: me.coverUrl,
          bio: me.bio,
          isMe: true,
          // 会员码本地就有，不用等接口；等级要等下面那次公开资料回来。
          memberCode: me.memberCode,
          isVanity: me.isVanity,
        ),
      );
      _cacheCover(me.coverUrl);
      // 自己的关注数/粉丝数不在本地资料里，补一次公开资料接口。
      // 失败就算了——少了两个数字与等级不影响主页内容。
      ProfileApi.get(me.id).then((p) {
        if (!mounted) return;
        setState(() {
          _view = _view?.copyWith(
            followingCount: p.followingCount,
            followerCount: p.followerCount,
            earnedAuto: p.earnedAuto,
          );
        });
      }).catchError((_) {});
      return;
    }

    try {
      final p = await ProfileApi.get(widget.userId);
      if (!mounted) return;
      // 已注销：帖子还留在站内，看帖的人点作者头像会到这里。
      // 给一个说明页，而不是把「加载失败」甩给用户——那看起来像 bug。
      if (p.deleted) {
        setState(() {
          _loading = false;
          _gone = p;
        });
        return;
      }
      _apply(
        _View(
          id: p.id,
          nickname: p.nickname,
          avatarUrl: p.avatarUrl,
          coverUrl: p.coverUrl,
          bio: p.bio,
          isMe: false,
          memberCode: p.memberCode,
          isVanity: p.isVanity,
          earnedAuto: p.earnedAuto,
          followingCount: p.followingCount,
          followerCount: p.followerCount,
          isFollowing: p.isFollowing,
          followsMe: p.followsMe,
        ),
      );
      _cacheCover(p.coverUrl);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        // 404 与断网必须分开说：404 再怎么重试也没用，网络失败才值得重试。
        _error = e.status == 404 ? '用户不存在或主页已关闭' : '用户资料加载失败，请返回重试';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '用户资料加载失败，请返回重试';
      });
    }
  }

  void _apply(_View v) {
    final labels = v.isMe
        ? const ['我的帖子', '我的视频', '我的收藏', '我的评论']
        : const ['TA的帖子', 'TA的视频'];
    // 进来落在哪个 tab：只在本人主页生效，且夹到合法范围。
    // 别人的主页只有 2 个 tab，传 2 会越界，这里必须夹。
    final start = v.isMe ? widget.initialTab.clamp(0, labels.length - 1) : 0;
    final tab = TabController(length: labels.length, vsync: this, initialIndex: start);
    setState(() {
      // 缓存里已有比例的先量出来，避免"骨架 → 内容"再跳一次高度。
      _coverAspect = ProfileCoverCache.instance.aspectSync(v.coverUrl);
      _view = v;
      _labels = labels;
      _tab = tab;
      _loading = false;
      _error = '';
    });
  }

  Future<void> _cacheCover(String url) async {
    if (url.isEmpty) return;
    await ProfileCoverCache.instance.prepare();
    // 磁盘里已经有比例的直接用，首帧就是正确高度。
    if (mounted && _readAspect(url)) setState(() {});
    await ProfileCoverCache.instance.sync(url);
    if (!mounted) return;
    // 图可能刚从网络落到磁盘；比例也可能刚补出来，两种情况都重画一次。
    _readAspect(url);
    setState(() {});
  }

  /// 把磁盘上的宽高比读进内存。返回是否发生变化。
  bool _readAspect(String url) {
    final a = ProfileCoverCache.instance.aspectSync(url);
    if (a == null || a == _coverAspect) return false;
    _coverAspect = a;
    return true;
  }

  /// 收藏 tab 的刷新计数。从详情返回时 +1，收藏列表据此重拉。
  /// 另外两个 tab 收到变化也不会重拉（`_ProfileFeed` 里判了 `favorites`）。
  int _favTick = 0;

  Future<void> _open(ArticleItem item) async {
    ArticleApi.prefetch(item.id);
    // 视频直达播放页，避免经详情页中转时先闪一帧白底。
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => item.isVideo
            ? VideoPage(articleId: item.id)
            : ArticleDetailPage(id: item.id),
      ),
    );
    if (!mounted) return;
    // 详情里可能刚点了取消收藏。收藏列表必须重拉，否则返回后那张卡还在，
    // 点进去才发现已经不是收藏状态。只戳一下 tick，不重建整页。
    setState(() => _favTick++);
  }

  @override
  Widget build(BuildContext context) {
    final v = _view;
    if (_loading) {
      // 骨架屏而不是整页转圈：转圈会让"点进别人主页"看起来顿一下，
      // 骨架直接把版式占住，资料回来只换内容，不换结构。
      return _skeleton();
    }
    final gone = _gone;
    if (gone != null) return _tombstone(gone);
    if (v == null || _error.isNotEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('个人主页')),
        body: Center(
          child: Text(
            _error.isEmpty ? '用户资料加载失败，请返回重试' : _error,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
      );
    }
    final tab = _tab!;
    // 背景高度按原图比例走，夹在 1.6:1 ~ 3:1 之间：
    // 竖图不夹会吃掉一整屏，超宽图不夹会变成一条线。
    final ratio = (_coverAspect ?? 2.35).clamp(1.6, 3.0);
    final topInset = MediaQuery.paddingOf(context).top;
    final bannerH = MediaQuery.sizeOf(context).width / ratio;
    // SliverAppBar 的 expandedHeight 是**含状态栏**的整块高度。
    // 之前只给了 bannerH，比 flexibleSpace 里的 topInset + bannerH 少一截，
    // 图片顶部被裁掉一条。
    final expandedH = topInset + bannerH;

    return Scaffold(
      backgroundColor: Colors.white,
      body: NestedScrollView(
        headerSliverBuilder: (context, inner) => [
          SliverOverlapAbsorber(
            handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
            // 折叠后底色要跟着换，所以整条 AppBar 跟着折叠比例重建。
            sliver: ValueListenableBuilder<double>(
              valueListenable: _collapse,
              builder: (context, t, _) {
                // 过半就把前景元素切成「浅底深色」，避免白底上看不见。
                final onLight = t > 0.55;
                return SliverAppBar(
                  expandedHeight: expandedH,
                  pinned: true,
                  elevation: 0,
                  // 折叠后露出的底色 = 白色，与页面一致。
                  // 原来这里写的是 0xFF17171A（近黑），而 FlexibleSpaceBar
                  // 收缩到 toolbar 高度时会把背景图 opacity 降到 0，
                  // 露出来的就是那一整块黑——「滑过背景图就变黑」的根因。
                  backgroundColor: Colors.white,
                  surfaceTintColor: Colors.transparent,
                  systemOverlayStyle: onLight
                      ? SystemUiOverlayStyle.dark
                      : SystemUiOverlayStyle.light,
                  automaticallyImplyLeading: false,
                  leadingWidth: 56,
                  leading: _navButton(
                    icon: Icons.arrow_back_ios_new,
                    onLight: onLight,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  actions: [
                    // 这里原有一颗「❤ 0」点赞胶囊：全站不做点赞，数字永远是 0、
                    // 点了弹「开发中」。2026-11-26 一起删掉——空壳比没有更糟。
                    if (!v.isMe) ...[
                      _pill(
                        text: '私信',
                        onLight: onLight,
                        onTap: _openChat,
                      ),
                      const SizedBox(width: 8),
                    ],
                    _pill(
                      text: v.isMe ? '编辑资料' : _followLabel(v),
                      // 已关注时不高亮，改成描边样式更像「已操作」
                      highlight: v.isMe || !v.isFollowing,
                      onLight: onLight,
                      onTap: () {
                        if (v.isMe) {
                          Navigator.of(context).push(EditProfilePage.route());
                        } else {
                          _toggleFollow(v);
                        }
                      },
                    ),
                    const SizedBox(width: 12),
                  ],
                  flexibleSpace: LayoutBuilder(
                    builder: (ctx, c) {
                      final minH = kToolbarHeight + topInset;
                      final progress = expandedH <= minH
                          ? 1.0
                          : ((expandedH - c.maxHeight) / (expandedH - minH))
                              .clamp(0.0, 1.0);
                      // build 里不能 setState，帧后写回。
                      if ((_collapse.value - progress).abs() > 0.01) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _collapse.value = progress;
                        });
                      }
                      return FlexibleSpaceBar(
                        collapseMode: CollapseMode.pin,
                        background: _banner(v, bannerH),
                      );
                    },
                  ),
                );
              },
            ),
          ),
          SliverToBoxAdapter(child: _stats()),
          SliverPersistentHeader(
            pinned: true,
            delegate: _TabHeader(tab: _segmented(tab)),
          ),
        ],
        body: TabBarView(
          controller: tab,
          physics: const PageScrollPhysics().applyTo(
            const BouncingScrollPhysics(),
          ),
          children: [
            for (var i = 0; i < _labels.length; i++)
              _ProfileFeed(
                key: PageStorageKey('pf-${v.id}-$i'),
                userId: v.id,
                type: i == 0 ? 'image_text' : (i == 1 ? 'video' : ''),
                // 第 3 个 tab（本人）是收藏：走 /usr/favorites，
                // 返回的是同一套 ArticleItem，卡片与帖子页一模一样。
                favorites: v.isMe && i == 2,
                refreshTick: _favTick,
                emptyText: i == 0
                    ? '还没有发布内容'
                    : i == 1
                        ? '还没有发布视频'
                        : i == 2
                            ? '还没有收藏任何内容'
                            : '还没有发表过评论',
                onTap: _open,
              ),
          ],
        ),
      ),
    );
  }

  // ---------------- 头部 ----------------

  Widget _banner(_View v, double bannerH) {
    final topInset = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: topInset + bannerH,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _cover(v.coverUrl),
          // 双层压暗：顶部保导航、底部保头像与白字。
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x66000000),
                  Color(0x14000000),
                  Color(0x73000000),
                ],
                stops: [0.0, 0.38, 1.0],
              ),
            ),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: 14,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // 别人的头像必须走 AvatarImage（按 URL 的通用磁盘缓存）。
                // 不能用 UserAvatar：那个读的是「自己头像」的单例缓存，
                // 拿别人的 URL 去 warm 会把自己那张覆盖掉，全站头像跟着乱。
                //
                // 白圈画在外层 Container 上：AvatarImage 的 border 在
                // decoration 里，会被子级图片盖掉（和 UserAvatar 当初同一个坑）。
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF6C40D4),
                    border: Border.all(color: Colors.white, width: 2.5),
                  ),
                  child: ClipOval(
                    child: AvatarImage(
                      size: 67,
                      url: v.avatarUrl,
                      name: v.nickname,
                      backgroundColor: const Color(0xFF6C40D4),
                      textColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                v.nickname,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            // 昵称右侧只放长期不变的身份信息：真等级 → 会员码。
                            // 这里原来还有一颗写死的「在线」——人人都是在线，
                            // 等于什么都没说；在线状态由消息页承担。
                            if (v.earnedAuto != null) ...[
                              const SizedBox(width: 5),
                              _Tag('Lv.${levelOf(v.earnedAuto!)}'),
                            ],
                            if (v.memberCode != null) ...[
                              const SizedBox(width: 4),
                              _Tag('会员码 ${v.memberCode}', gold: v.isVanity),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          v.bio.isEmpty ? '这个人很懒，什么都没写…' : v.bio,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xCCFFFFFF),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cover(String url) {
    if (url.isEmpty) {
      return const DecoratedBox(
        decoration: BoxDecoration(gradient: AppColors.brandGradient),
      );
    }
    final f = ProfileCoverCache.instance.fileSync(url);
    if (f != null) {
      return Image.file(
        f,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const DecoratedBox(
          decoration: BoxDecoration(gradient: AppColors.brandGradient),
        ),
      );
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const DecoratedBox(
        decoration: BoxDecoration(gradient: AppColors.brandGradient),
      ),
    );
  }

  /// [onLight] 为 true 表示头部已折叠、底下是白底：
  /// 白图标在白底上看不见，必须换成深色。
  Future<void> _openChat() async {
    try {
      final conv = await ChatApi.open(widget.userId);
      if (!mounted) return;
      await Navigator.of(context).push(ChatPage.route(conv));
    } catch (_) {
      if (mounted) AppToast.show(context, '打开私信失败，请重试');
    }
  }

  Widget _navButton({
    required IconData icon,
    bool onLight = false,
    required VoidCallback onTap,
  }) {
    return Center(
      child: Material(
        color: onLight
            ? const Color(0xFFF2F2F5)
            : Colors.black.withValues(alpha: 0.32),
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              icon,
              size: 17,
              color: onLight ? AppColors.textPrimary : Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill({
    IconData? icon,
    required String text,
    Color? iconColor,
    bool highlight = false,
    bool onLight = false,
    required VoidCallback onTap,
  }) {
    // 压在图上时用白系，叠在白底上时反过来，否则整个胶囊会消失。
    final Color bg = highlight
        ? (onLight ? AppColors.primary : Colors.white.withValues(alpha: 0.94))
        : (onLight ? const Color(0xFFF2F2F5) : Colors.white24);
    final Color fg = highlight
        ? (onLight ? Colors.white : AppColors.textPrimary)
        : (onLight ? AppColors.textPrimary : Colors.white);
    return Center(
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 13, color: iconColor ?? fg),
                  const SizedBox(width: 4),
                ],
                Text(
                  text,
                  style: TextStyle(fontSize: 11.5, color: fg),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------- 关注 ----------------

  String _followLabel(_View v) {
    if (v.isFollowing && v.followsMe) return '互相关注';
    if (v.isFollowing) return '已关注';
    return '关注';
  }

  /// 关注 / 取关。
  ///
  /// 取关后清掉关注流缓存：否则首页那一页还能刷到他的帖子。
  /// 只清流不清列表——列表会把那一行改成「关注」按钮。
  Future<void> _toggleFollow(_View v) async {
    if (AuthStore.instance.user == null) {
      final ok = await Navigator.of(context).push(LoginPage.route());
      if (ok != true || !mounted) return;
      _boot();
      return;
    }
    try {
      final r = v.isFollowing
          ? await FollowApi.unfollow(v.id)
          : await FollowApi.follow(v.id);
      if (!mounted) return;
      setState(() {
        _view = v.copyWith(
          isFollowing: r.isFollowing,
          followerCount: r.followerCount,
        );
      });
      if (!r.isFollowing) {
        unawaited(FollowCache.instance.clearFeed(AuthStore.instance.user?.id ?? 0));
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message);
    }
  }

  void _openFollowList(int tab) {
    final v = _view;
    if (v == null) return;
    Navigator.of(context).push(
      FollowListPage.route(userId: v.id, initialTab: tab),
    );
  }

  // ---------------- 统计与 tab ----------------

  Widget _stats() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
      child: Row(
        children: [
          _stat('关注', _view?.followingCount ?? 0,
              onTap: () => _openFollowList(0)),
          _stat('粉丝', _view?.followerCount ?? 0,
              onTap: () => _openFollowList(1)),
          // 帖子/曝光/获赞仍然没有数据源，保持原来的「0 + 点击提示」。
          _stat('帖子', 0),
          _stat('曝光', 0),
          _stat('获赞', 0),
        ],
      ),
    );
  }

  /// 统计项。[onTap] 为空表示还没有数据源，点了就提示「开发中」。
  Widget _stat(String label, int value, {VoidCallback? onTap}) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap ?? () => showTodo(context, label),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$value',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 分段胶囊。
  ///
  /// 原先用下划线 TabBar：13px 文字 + 2.5px 下划线 + 一条整宽灰线，
  /// 在个人主页这种"信息卡"语境里显得旧。分段控件更轻，也和首页的
  /// 小圈子 chip 是同一套语言（浅色胶囊 + 主色选中）。
  /// 滑块跟着 TabController 的动画值走，手指拖到哪滑到哪，不做二次动画。
  Widget _segmented(TabController tab) {
    final n = _labels.length;
    final anim = tab.animation ?? kAlwaysCompleteAnimation;

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Container(
        height: 36,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: const Color(0xFFF3F1FA),
          borderRadius: BorderRadius.circular(10),
        ),
        child: LayoutBuilder(
          builder: (context, c) {
            return Stack(
              children: [
                AnimatedBuilder(
                  animation: anim,
                  builder: (context, _) {
                    final v = tab.animation?.value ?? tab.index.toDouble();
                    final t = n <= 1 ? 0.0 : (v / (n - 1)).clamp(0.0, 1.0);
                    return Align(
                      alignment: Alignment(n <= 1 ? 0 : -1 + 2 * t, 0),
                      child: FractionallySizedBox(
                        widthFactor: n <= 1 ? 1 : 1 / n,
                        heightFactor: 1,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x14000000),
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                Row(
                  children: [
                    for (var i = 0; i < n; i++)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => tab.animateTo(i),
                          child: AnimatedBuilder(
                            animation: anim,
                            builder: (context, _) {
                              final v =
                                  tab.animation?.value ?? tab.index.toDouble();
                              final on = (v - i).abs() < 0.5;
                              return Center(
                                child: Text(
                                  _labels[i],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: on
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: on
                                        ? AppColors.primary
                                        : AppColors.textSecondary,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// 已注销账号的说明页（墓碑页）。
  ///
  /// 为什么不是 404 也不是「加载失败」：注销是软注销，**帖子还留在站内**，
  /// 看帖的人点作者头像会走到这里。甩一句「加载失败」会被当成 bug，
  /// 反复返回重试。
  ///
  /// 不画横幅 / 统计 / tab / 关注按钮：服务端对墓碑资料根本不下发这些字段，
  /// 画出来只能是假的。保留头像、昵称与会员码，是因为帖子上还显示着它们，
  /// 访客要能确认「就是这个人」。
  Widget _tombstone(PublicProfile p) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        title: const Text(
          '个人主页',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 去饱和 + 降透明度：一眼看出这个人已经不在了，但认得出是谁。
              // 不做成纯灰块，是因为「谁」比「不在了」更重要。
              Opacity(
                opacity: 0.5,
                child: ColorFiltered(
                  colorFilter: const ColorFilter.matrix(<double>[
                    0.2126, 0.7152, 0.0722, 0, 0, //
                    0.2126, 0.7152, 0.0722, 0, 0,
                    0.2126, 0.7152, 0.0722, 0, 0,
                    0, 0, 0, 1, 0,
                  ]),
                  child: AvatarImage(
                    url: p.avatarUrl,
                    size: 72,
                    name: p.nickname,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                p.nickname.isEmpty ? '已注销用户' : p.nickname,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              if (p.memberCode != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: p.isVanity ? AppColors.goldSoft : const Color(0xFFF1F1F1),
                    borderRadius: BorderRadius.circular(9),
                    border: p.isVanity
                        ? Border.all(color: AppColors.goldLine, width: 0.8)
                        : null,
                  ),
                  child: Text(
                    '会员码 ${p.memberCode}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: p.isVanity ? FontWeight.w600 : FontWeight.w400,
                      color: p.isVanity
                          ? AppColors.goldOnSoft
                          : AppColors.textTertiary,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              const Text(
                '该用户已注销',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textTertiary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '主页内容不再展示，曾发布的帖子仍保留在站内',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
              ),
              const SizedBox(height: 24),
              SizedBox(
                height: 36,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.divider),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                  ),
                  child: const Text(
                    '返回',
                    style:
                        TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 资料未回来时的骨架。版式与真实内容一致，回来时只换内容不换结构。
  Widget _skeleton() {
    final width = MediaQuery.sizeOf(context).width;
    final bannerH = width / 2.35;

    Widget bar(double w, double h, {double r = 7}) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: const Color(0xFFEFEDF6),
            borderRadius: BorderRadius.circular(r),
          ),
        );

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          Stack(
            children: [
              Container(
                height: bannerH,
                width: double.infinity,
                color: const Color(0xFFE7E4F1),
              ),
              Positioned(
                left: 18,
                right: 18,
                bottom: 14,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: const BoxDecoration(
                        color: Color(0xFFDCD7EC),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          bar(96, 14),
                          const SizedBox(height: 8),
                          bar(148, 10),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [for (var i = 0; i < 5; i++) bar(36, 11)],
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFF3F1FA),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

/// tab 吸顶头。
class _TabHeader extends SliverPersistentHeaderDelegate {
  _TabHeader({required this.tab});

  final Widget tab;

  /// 50 = 上下留白 8+6 + 分段控件 36，与 [_segmented] 的实际高度一致。
  @override
  double get minExtent => 50;
  @override
  double get maxExtent => 50;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    return Material(color: Colors.white, child: tab);
  }

  @override
  bool shouldRebuild(covariant _TabHeader old) => old.tab != tab;
}

/// 个人主页里的一个内容页。
///
/// [type] 为空表示这一页本期不取数据（评论），直接空态。
/// [favorites] 为真时走收藏接口，其余与帖子/视频页完全同构——同一套卡片、
/// 同一套点击分流，因为服务端返回的就是同一套 ArticleItem。
class _ProfileFeed extends StatefulWidget {
  const _ProfileFeed({
    super.key,
    required this.userId,
    required this.type,
    required this.emptyText,
    required this.onTap,
    this.favorites = false,
    this.refreshTick = 0,
  });

  final int userId;
  final String type;
  final String emptyText;
  final void Function(ArticleItem item) onTap;

  /// 收藏列表。只有本人主页的第 3 个 tab 会传 true。
  final bool favorites;

  /// 变化时重拉一次。收藏页专用：从详情返回时用户可能刚取消收藏，
  /// 不重拉的话那张卡还留在列表里，点进去才发现已经没了。
  final int refreshTick;

  @override
  State<_ProfileFeed> createState() => _ProfileFeedState();
}

class _ProfileFeedState extends State<_ProfileFeed>
    with AutomaticKeepAliveClientMixin {
  final List<ArticleItem> _items = [];
  bool _loading = true;
  String _error = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _ProfileFeed old) {
    super.didUpdateWidget(old);
    if (widget.favorites && old.refreshTick != widget.refreshTick) {
      // 静默重拉：不先清空列表，否则返回瞬间会闪一下空态。
      _reload();
    }
  }

  Future<void> _reload() async {
    try {
      final feed = await ArticleApi.favorites(limit: 30);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(feed.items);
        _error = '';
      });
    } catch (_) {
      // 重拉失败保留旧列表：用户刚看过的内容不该因为一次网络抖动消失。
    }
  }

  Future<void> _load() async {
    if (widget.type.isEmpty && !widget.favorites) {
      setState(() => _loading = false);
      return;
    }
    try {
      final feed = widget.favorites
          ? await ArticleApi.favorites(limit: 30)
          : await ArticleApi.feed(
              type: widget.type,
              authorId: widget.userId,
              limit: 30,
              // 看自己主页时把待审/驳回的稿子一起带回来：
              // 它们也算「我最新发布的」，只是别人看不见。
              includeOwnPending: widget.userId ==
                  (AuthStore.instance.user?.id ?? 0),
            );
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(feed.items);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return CustomScrollView(
      slivers: [
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        if (_loading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          )
        else if (_error.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 50),
              child: Center(
                child: Text(
                  _error,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            ),
          )
        else if (_items.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 56),
              child: Center(
                child: Text(
                  widget.emptyText,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textTertiary,
                  ),
                ),
              ),
            ),
          )
        else
          SliverToBoxAdapter(
            child: Padding(
              // 顶部不再留 10：WaterfallFeed 自己还有 6 的 padding，
              // 两段叠在一起会变成 22，内容离 tab 太远。
              padding: const EdgeInsets.only(bottom: 20),
              child: WaterfallFeed(
                items: _items,
                onTap: widget.onTap,
                padding: 6,
              ),
            ),
          ),
      ],
    );
  }
}

/// 身份信息里的小胶囊。
class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.gold = false});

  final String text;

  /// 靓号的会员码用金底深字，其余身份胶囊用中性半透明深灰。
  /// 底色都带 alpha：胶囊压在背景图上，不透明块会像贴纸。
  final bool gold;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: gold ? AppColors.gold : const Color(0xCC3A3A3A),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: gold ? FontWeight.w600 : FontWeight.w400,
          color: gold ? AppColors.goldInk : Colors.white,
        ),
      ),
    );
  }
}
