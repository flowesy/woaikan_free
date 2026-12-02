import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/comment_time.dart';
import '../../widgets/avatar_image.dart';
import '../article/article_detail_page.dart';
import '../profile/profile_detail_page.dart';
import 'notify_api.dart';

/// 一个格子的提醒列表：艾特 / 评论 / 关注。
///
/// 三个格子长一样，只差标题和接口参数，所以共用这一个页面。
/// 进页面就整格标记已读并通知外壳刷新红点——用户点进来就是想看完这一批。
class NotifyListPage extends StatefulWidget {
  const NotifyListPage({super.key, required this.kind});

  /// `mention` / `comment` / `follow`。
  final String kind;

  static Route<void> route(String kind) =>
      MaterialPageRoute<void>(builder: (_) => NotifyListPage(kind: kind));

  @override
  State<NotifyListPage> createState() => _NotifyListPageState();
}

class _NotifyListPageState extends State<NotifyListPage> {
  final _scroll = ScrollController();
  final List<NotifyItem> _items = [];

  String _cursor = '';
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load(refresh: true);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  String get _title {
    switch (widget.kind) {
      case 'mention':
        return '艾特我的';
      case 'comment':
        return '评论我的';
      case 'follow':
        return '关注我的';
    }
    return '提醒';
  }

  String get _emptyText {
    switch (widget.kind) {
      case 'mention':
        return '还没有人 @ 你';
      case 'comment':
        return '还没有人评论你的帖子';
      case 'follow':
        return '还没有新粉丝';
    }
    return '还没有提醒';
  }

  Future<void> _load({required bool refresh}) async {
    if (refresh) {
      setState(() {
        _loading = _items.isEmpty;
        _error = '';
      });
    }
    try {
      final page = await NotifyApi.list(
        widget.kind,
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
      if (refresh) unawaited(_markRead());
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (_items.isEmpty) _error = e.message;
      });
    }
  }

  /// 整格已读。失败不提示：红点没清掉比弹个错更不打扰。
  Future<void> _markRead() async {
    try {
      await NotifyApi.read(widget.kind);
      notifyUnreadTick.value++;
    } catch (_) {}
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_loadingMore || !_hasMore || _loading) return;
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) {
      setState(() => _loadingMore = true);
      unawaited(_load(refresh: false));
    }
  }

  void _open(NotifyItem n) {
    // 关注类没有内容可看，直接进对方主页。
    if (n.type == 'follow_user') {
      if (n.actorId > 0) {
        Navigator.of(context).push(ProfileDetailPage.route(n.actorId));
      }
      return;
    }
    // 帖子还在就跳帖子（评论类先只跳文章，不定位到具体楼层）。
    if (n.articleId > 0) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ArticleDetailPage(id: n.articleId),
        ),
      );
      return;
    }
    // 帖子被删了就退到对方主页，总不能点了没反应。
    if (n.actorId > 0) {
      Navigator.of(context).push(ProfileDetailPage.route(n.actorId));
    }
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
        title: Text(
          _title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 1.8),
        ),
      );
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => _load(refresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.25),
            Icon(
              _error.isEmpty ? Icons.notifications_none : Icons.wifi_off_rounded,
              size: 38,
              color: AppColors.textTertiary,
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                _error.isEmpty ? _emptyText : _error,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: () => _load(refresh: true),
      child: ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: _items.length + (_loadingMore ? 1 : 0),
        separatorBuilder: (_, _) => const Divider(
          height: 1,
          indent: 66,
          color: AppColors.divider,
        ),
        itemBuilder: (context, i) {
          if (i >= _items.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 1.6),
                ),
              ),
            );
          }
          return _tile(_items[i]);
        },
      ),
    );
  }

  Widget _tile(NotifyItem n) {
    final summary = n.summary;
    return GestureDetector(
      onTap: () => _open(n),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AvatarImage(
              url: n.actorAvatar,
              size: 38,
              name: n.actorNickname,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          n.actorNickname.isEmpty ? '用户' : n.actorNickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        commentTime(n.createdAt),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    n.actionText,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F7F8),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
