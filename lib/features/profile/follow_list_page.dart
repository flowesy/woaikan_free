import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/follow_cache.dart';
import '../../widgets/avatar_image.dart';
import '../auth/auth_store.dart';
import 'follow_api.dart';
import 'profile_detail_page.dart';

/// 关注 / 粉丝列表。
///
/// 用户 2026-11-23 定：两个 tab，每行只显示头像、昵称、关注按钮，
/// 不显示粉丝数（列表里比粉丝数只会让人分心）。
///
/// 取数：打开时**先用本地缓存铺满**，同时请求一次覆盖。点开列表本来就是
/// 用户的主动动作，这一次请求是应该的。
class FollowListPage extends StatefulWidget {
  const FollowListPage({
    super.key,
    required this.userId,
    this.initialTab = 0,
  });

  final int userId;

  /// 0 = 关注，1 = 粉丝。
  final int initialTab;

  static Route<void> route({required int userId, int initialTab = 0}) =>
      MaterialPageRoute<void>(
        builder: (_) => FollowListPage(userId: userId, initialTab: initialTab),
      );

  @override
  State<FollowListPage> createState() => _FollowListPageState();
}

class _FollowListPageState extends State<FollowListPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tab =
      TabController(length: 2, vsync: this, initialIndex: widget.initialTab);

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: TabBar(
          controller: _tab,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorSize: TabBarIndicatorSize.label,
          indicator: const UnderlineTabIndicator(
            borderSide: BorderSide(color: AppColors.primary, width: 2.5),
            insets: EdgeInsets.symmetric(horizontal: 1),
          ),
          dividerColor: Colors.transparent,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          unselectedLabelStyle: const TextStyle(fontSize: 14),
          tabs: const [Tab(height: 40, text: '关注'), Tab(height: 40, text: '粉丝')],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: [
          _List(userId: widget.userId, followers: false),
          _List(userId: widget.userId, followers: true),
        ],
      ),
    );
  }
}

class _List extends StatefulWidget {
  const _List({required this.userId, required this.followers});

  final int userId;
  final bool followers;

  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> with AutomaticKeepAliveClientMixin {
  final List<FollowUser> _items = [];
  String _cursor = '';
  bool _hasMore = true;
  bool _first = true;
  bool _loadingMore = false;
  String _error = '';

  int get _me => AuthStore.instance.user?.id ?? 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    // 先铺缓存，再请求。缓存按账号分键，换账号不会串。
    if (_me > 0) {
      final cached = await FollowCache.instance.readList(_me, widget.followers);
      if (cached != null && cached.isNotEmpty && mounted) {
        setState(() {
          _items
            ..clear()
            ..addAll(cached);
          _first = false;
        });
      }
    }
    await _load(refresh: true);
  }

  Future<void> _load({required bool refresh}) async {
    try {
      final page = await FollowApi.list(
        widget.userId,
        followers: widget.followers,
        cursor: refresh ? '' : _cursor,
      );
      if (!mounted) return;
      setState(() {
        if (refresh) _items.clear();
        _items.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _first = false;
        _loadingMore = false;
        _error = '';
      });
      if (refresh && _me > 0) {
        unawaited(FollowCache.instance.writeList(_me, widget.followers, page.items));
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _first = false;
        _loadingMore = false;
        if (_items.isEmpty) _error = e.message;
      });
    }
  }

  void _onScroll(ScrollController c) {
    if (!c.hasClients || _loadingMore || !_hasMore) return;
    if (c.position.pixels >= c.position.maxScrollExtent - 300) {
      setState(() => _loadingMore = true);
      unawaited(_load(refresh: false));
    }
  }

  /// 关注 / 取关。改完只动本地那一行，不重拉整页。
  Future<void> _toggle(FollowUser u) async {
    if (_me <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('登录后才能关注')),
      );
      return;
    }
    try {
      if (u.isFollowing) {
        await FollowApi.unfollow(u.id);
      } else {
        await FollowApi.follow(u.id);
      }
      if (!mounted) return;
      final i = _items.indexWhere((e) => e.id == u.id);
      if (i >= 0) {
        setState(() => _items[i] = _items[i].copyWith(isFollowing: !u.isFollowing));
      }
      if (_me > 0) {
        unawaited(FollowCache.instance.writeList(_me, widget.followers, _items));
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (_first) return const SizedBox.shrink();
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 60),
          child: Text(
            _error.isEmpty
                ? (widget.followers ? '还没有粉丝' : '还没有关注任何人')
                : _error,
            style: const TextStyle(fontSize: 13, color: AppColors.textTertiary),
          ),
        ),
      );
    }

    final ctrl = ScrollController();
    ctrl.addListener(() => _onScroll(ctrl));
    return ListView.separated(
      controller: ctrl,
      padding: const EdgeInsets.only(bottom: 20),
      itemCount: _items.length + (_loadingMore ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(
        height: 1,
        indent: 74,
        color: AppColors.divider,
      ),
      itemBuilder: (context, i) {
        if (i >= _items.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 1.6),
              ),
            ),
          );
        }
        final u = _items[i];
        return InkWell(
          // 点一行进他的主页。两个页面互相 import 是允许的（Dart 没有
          // 循环依赖问题），比绕一层回调清楚。
          onTap: () => Navigator.of(context).push(ProfileDetailPage.route(u.id)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Row(
              children: [
                AvatarImage(url: u.avatarUrl, size: 44, name: u.nickname),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        u.nickname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (u.bio.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          u.bio,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _followButton(u),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _followButton(FollowUser u) {
    final mine = u.id == _me;
    if (mine) return const SizedBox.shrink();
    return SizedBox(
      height: 30,
      child: u.isFollowing
          ? OutlinedButton(
              onPressed: () => _toggle(u),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
                side: const BorderSide(color: AppColors.divider),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              child: const Text('已关注', style: TextStyle(fontSize: 12)),
            )
          : FilledButton(
              onPressed: () => _toggle(u),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              child: const Text('关注', style: TextStyle(fontSize: 12)),
            ),
    );
  }
}
