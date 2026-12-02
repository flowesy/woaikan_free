import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import '../../core/todo.dart';
import '../../widgets/login_guide.dart';
import '../../widgets/avatar_image.dart';
import '../auth/auth_store.dart';
import 'chat_api.dart';
import 'chat_db.dart';
import 'chat_models.dart';
import 'chat_page.dart';
import 'chat_ws.dart';
import 'notify_api.dart';
import 'notify_center_page.dart';
import 'notify_list_page.dart';

/// 消息：互动提醒四格 + 私信会话列表。
///
/// 四格的数据源（2026-11-25 起）：
///   · 艾特 / 评论 / 关注 → `user_notifications`，各有未读数字；
///   · 通知 → `system_notifications`，**单人、有正文、单条已读**，也有数字。
/// 第四格点进去是通知中心：上段系统通知，下段平台公告（`app_notices`，
/// 广播，没已读也不带数字）。
///
/// 会话列表接本地 SQLite 秒开，网络回来再覆盖。
class MessagePage extends StatefulWidget {
  const MessagePage({super.key});

  @override
  State<MessagePage> createState() => _MessagePageState();
}

class _MessagePageState extends State<MessagePage> {
  final List<ChatConversation> _convs = [];
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  Timer? _debounce;
  bool _loading = true;

  /// 三个格子的未读数。拉不到就全 0，不阻断会话列表。
  NotifyUnread _unread = const NotifyUnread();

  /// 正在拉接口。回前台 / 切 tab / 重连 / WS 帧可能同时触发，
  /// 不挡住的话会并发发好几个一样的请求。
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    AuthStore.instance.addListener(_onAuth);
    chatCacheCleared.addListener(_onCacheCleared);
    chatResyncTick.addListener(_onResync);
    notifyUnreadTick.addListener(_onNotifyTick);
    _wsSub = ChatWs.instance.frames.listen(_onFrame);
    if (AuthStore.instance.isLoggedIn) unawaited(_load());
  }

  @override
  void dispose() {
    AuthStore.instance.removeListener(_onAuth);
    chatCacheCleared.removeListener(_onCacheCleared);
    chatResyncTick.removeListener(_onResync);
    notifyUnreadTick.removeListener(_onNotifyTick);
    _wsSub?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  /// 某个格子被读掉了（`NotifyPage` 里标记整格已读）。
  void _onNotifyTick() {
    if (mounted) unawaited(_loadUnread());
  }

  /// 外壳发来的「该同步了」（回前台 / 切到消息 tab / WS 重连成功）。
  void _onResync() {
    if (mounted) unawaited(_refresh());
  }

  void _onAuth() {
    if (AuthStore.instance.isLoggedIn) {
      unawaited(_load());
    } else {
      setState(() {
        _convs.clear();
        _loading = false;
        _unread = const NotifyUnread();
      });
      ChatWs.instance.stop();
    }
  }

  void _onCacheCleared() {
    if (mounted) unawaited(_load());
  }

  void _onFrame(Map<String, dynamic> f) {
    final type = f['type']?.toString();
    if (type != 'msg' && type != 'recall') return;
    // 多帧同时到达时合并成一次请求，不然连发三条会打三次列表接口。
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) unawaited(_refresh());
    });
  }

  Future<void> _load() async {
    final uid = AuthStore.instance.user?.id ?? 0;
    if (uid <= 0) return;

    await ChatDb.instance.open(uid);
    final local = await ChatDb.instance.loadConversations();
    if (mounted) {
      setState(() {
        _convs
          ..clear()
          ..addAll(local);
        _loading = false;
      });
    }
    await _refresh();
    ChatWs.instance.start();
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final server = await ChatApi.conversations();
      await ChatDb.instance.replaceConversations(server);
      if (!mounted) return;
      setState(() {
        _convs
          ..clear()
          ..addAll(server);
        _loading = false;
      });
      chatUnreadTick.value++;
      // 顺带刷一次三格未读：会话语义上的「刷新」也该把提醒带上。
      unawaited(_loadUnread());
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    } finally {
      _refreshing = false;
    }
  }

  /// 拉三个格子的未读数。失败当 0，不弹错——数字不重要到要打断用户。
  Future<void> _loadUnread() async {
    if (!AuthStore.instance.isLoggedIn) return;
    try {
      final u = await NotifyApi.unread();
      if (mounted) setState(() => _unread = u);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: AuthStore.instance,
        builder: (context, _) {
          final loggedIn = AuthStore.instance.isLoggedIn;
          return Column(
            children: [
              _header(loggedIn),
              Expanded(
                child: loggedIn
                    ? _body()
                    : const LoginGuide(
                        icon: Icons.chat_bubble_outline,
                        title: '登录后查看消息',
                        subtitle: '私信、评论、点赞提醒都在这里',
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _header(bool loggedIn) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          const Text(
            '消息',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const Spacer(),
          if (loggedIn)
            IconButton(
              icon: const Icon(Icons.notifications_none, size: 22),
              onPressed: () => showTodo(context, '消息通知设置'),
            ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading && _convs.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        children: [
          _entries(),
          const SizedBox(height: 12),
          if (_convs.isEmpty) _empty() else _list(),
        ],
      ),
    );
  }

  Widget _entries() {
    // 第一格是「艾特」（原「获赞」）：点赞功能没做，@ 才是这一格的内容。
    // 前三个挂真数字，第四个是系统公告（广播、无已读），所以不挂数字。
    final items = <({
      IconData icon,
      String label,
      Color color,
      int count,
      String kind
    })>[
      (
        icon: Icons.alternate_email_rounded,
        label: '艾特',
        color: const Color(0xFFF6425A),
        count: _unread.mention,
        kind: 'mention',
      ),
      (
        icon: Icons.mode_comment_outlined,
        label: '评论',
        color: const Color(0xFF4B7BEC),
        count: _unread.comment,
        kind: 'comment',
      ),
      (
        icon: Icons.person_add_alt,
        label: '关注',
        color: const Color(0xFF8A5AF6),
        count: _unread.follow,
        kind: 'follow',
      ),
      (
        icon: Icons.campaign_outlined,
        label: '通知',
        color: const Color(0xFFFF9F43),
        count: _unread.system,
        kind: 'notice',
      ),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Row(
        children: items.map((e) {
          return Expanded(
            child: InkWell(
              onTap: () => _openEntry(e.kind),
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: e.color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(e.icon, color: e.color, size: 22),
                      ),
                      if (e.count > 0)
                        Positioned(
                          right: -5,
                          top: -4,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 16),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.danger,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Text(
                              e.count > 99 ? '99+' : '${e.count}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    e.label,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Future<void> _openEntry(String kind) async {
    if (kind == 'notice') {
      await Navigator.of(context).push(NotifyCenterPage.route());
      // 通知中心里可能点了「全部已读」或展开了某条，回来把数字对齐。
      if (mounted) unawaited(_loadUnread());
      return;
    }
    await Navigator.of(context).push(NotifyListPage.route(kind));
    // 回来重拉一次：那一格大概率刚被读掉。
    if (mounted) unawaited(_loadUnread());
  }

  Widget _empty() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 44),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        children: [
          const Icon(Icons.forum_outlined, size: 34, color: AppColors.textTertiary),
          const SizedBox(height: 10),
          Text(
            '还没有私信',
            style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            '去别人的主页点「私信」打个招呼',
            style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _list() {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < _convs.length; i++) ...[
            if (i > 0)
              const Divider(height: 1, indent: 68, color: AppColors.divider),
            _tile(_convs[i]),
          ],
        ],
      ),
    );
  }

  Widget _tile(ChatConversation c) {
    return InkWell(
      onTap: () async {
        await Navigator.of(context).push(ChatPage.route(c));
        if (mounted) unawaited(_refresh());
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            AvatarImage(
              url: c.peer.avatarUrl,
              size: 44,
              name: c.peer.nickname,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.peer.nickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        _fmtTime(c.lastMsgAt),
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.preview.isEmpty ? '开始聊天吧' : c.preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      if (c.unread > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.danger,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            c.unread > 99 ? '99+' : '${c.unread}',
                            style: const TextStyle(color: Colors.white, fontSize: 10),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _fmtTime(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    final now = DateTime.now();
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }
    final y = now.subtract(const Duration(days: 1));
    if (t.year == y.year && t.month == y.month && t.day == y.day) return '昨天';
    if (t.year == now.year) return '${t.month}月${t.day}日';
    return '${t.year}/${t.month}/${t.day}';
  }
}
