import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/comment_time.dart';
import '../article/article_detail_page.dart';
import '../auth/auth_store.dart';
import '../market/order_detail_page.dart';
import '../market/product_detail_page.dart';
import '../market/withdraw_page.dart';
import '../point/point_detail_page.dart';
import '../profile/profile_detail_page.dart';
import '../settings/security_page.dart';
import 'notify_api.dart';

/// 通知中心：上段系统通知，下段平台公告。
///
/// 为什么两段放在同一页，而不是把公告挤成消息页的第五格：
///   · 四格改成五格，每格宽度从 1/4 压到 1/5，图标和文字都要缩；
///   · 公告会失去入口（它本来没有独立的列表页）。
/// 合并之后四格的语义终于对齐——前三格和第四格都是「你有几条没看」。
///
/// 两段的数据源完全不同，别混：
///   · 系统通知 → `system_notifications`（有收件人、有单条已读、有正文）
///   · 平台公告 → `app_notices`（广播，所有人一样，没有已读）
///
/// 系统通知是**单条已读**：点开哪条标哪条。一进页面就全清掉的话，
/// 「账号被限制」这种要用户读很久的消息，会在还没看清时就没了红点。
class NotifyCenterPage extends StatefulWidget {
  const NotifyCenterPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const NotifyCenterPage());

  @override
  State<NotifyCenterPage> createState() => _NotifyCenterPageState();
}

class _NotifyCenterPageState extends State<NotifyCenterPage> {
  final List<SysNotifyItem> _sys = [];
  List<({String title, String content})> _notices = const [];

  /// 展开着的系统通知 id。正文默认收起——列表要能一眼扫完标题。
  final Set<int> _expanded = {};

  String _cursor = '';
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _sys.isEmpty && _notices.isEmpty;
      _error = '';
    });
    _lastError = '';

    // 两段互不依赖，并行发；一段失败不影响另一段能不能画。
    await Future.wait([_loadSystem(refresh: true), _loadNotices()]);
    if (!mounted) return;
    setState(() {
      _loading = false;
      // 两段都空时才有必要报错，否则各自的空态已经说明问题。
      if (_sys.isEmpty && _notices.isEmpty) _error = _lastError;
    });
  }

  String _lastError = '';

  Future<String?> _loadSystem({required bool refresh}) async {
    try {
      final page = await NotifyApi.systemList(cursor: refresh ? '' : _cursor);
      if (!mounted) return null;
      setState(() {
        if (refresh) _sys.clear();
        _sys.addAll(page.items);
        _cursor = page.nextCursor;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
      return null;
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadingMore = false);
      _lastError = e.message;
      return e.message;
    }
  }

  Future<String?> _loadNotices() async {
    try {
      final data = await ApiClient.get('/notice/active');
      final raw = data?['notices'];
      final list = <({String title, String content})>[];
      if (raw is List) {
        for (final e in raw) {
          if (e is! Map) continue;
          list.add((
            title: e['title']?.toString() ?? '公告',
            content: e['content']?.toString() ?? '',
          ));
        }
      }
      if (!mounted) return null;
      setState(() => _notices = list);
      return null;
    } on ApiException catch (e) {
      _lastError = e.message;
      return e.message;
    }
  }

  /// 点一行：展开/收起正文；展开时若是未读，立刻标已读。
  void _toggle(SysNotifyItem n) {
    final open = _expanded.contains(n.id);
    setState(() {
      if (open) {
        _expanded.remove(n.id);
        return;
      }
      _expanded.add(n.id);
      if (n.isRead) return;
      final i = _sys.indexWhere((e) => e.id == n.id);
      if (i >= 0) _sys[i] = n.copyWith(isRead: true);
    });
    if (!open && !n.isRead) unawaited(_markRead(n.id));
  }

  /// 标已读。失败不提示也不回滚本地状态：下一次刷新会拿到真实值，
  /// 而弹一个「标记已读失败」纯粹是在打扰用户。
  Future<void> _markRead(int id) async {
    try {
      await NotifyApi.systemRead(id);
      notifyUnreadTick.value++;
    } catch (_) {}
  }

  Future<void> _readAll() async {    setState(() {
      for (var i = 0; i < _sys.length; i++) {
        _sys[i] = _sys[i].copyWith(isRead: true);
      }
    });
    try {
      await NotifyApi.systemReadAll();
      notifyUnreadTick.value++;
    } catch (_) {}
  }

  bool get _hasUnread => _sys.any((e) => !e.isRead);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        title: const Text(
          '通知',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        actions: [
          // 只在真有未读时出现：一直挂着会变成一个永远点不动的按钮。
          if (_hasUnread)
            TextButton(
              onPressed: _readAll,
              child: const Text(
                '全部已读',
                style: TextStyle(fontSize: 13, color: AppColors.primary),
              ),
            ),
        ],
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
    if (_sys.isEmpty && _notices.isEmpty) {
      return RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.25),
            Icon(
              _error.isEmpty
                  ? Icons.campaign_outlined
                  : Icons.wifi_off_rounded,
              size: 38,
              color: AppColors.textTertiary,
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                _error.isEmpty ? '还没有通知' : _error,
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
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          // 系统通知为空时整段不画：不摆一张「暂无系统通知」的空卡，
          // 那样公告会被压到屏幕外，看起来像没有公告。
          if (_sys.isNotEmpty) ...[
            _sectionTitle('系统通知'),
            for (var i = 0; i < _sys.length; i++) ...[
              if (i > 0) _divider(indent: 16),
              _sysRow(_sys[i]),
            ],
            if (_hasMore) _moreButton(),
          ],
          if (_notices.isNotEmpty) ...[
            if (_sys.isNotEmpty) const SizedBox(height: 10),
            Container(height: 8, color: AppColors.page),
            _sectionTitle('平台公告'),
            for (var i = 0; i < _notices.length; i++) ...[
              if (i > 0) _divider(indent: 16),
              _noticeRow(_notices[i]),
            ],
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppColors.textTertiary,
        ),
      ),
    );
  }

  Widget _divider({double indent = 0}) => Divider(
        height: 1,
        indent: indent,
        color: AppColors.divider,
      );

  /// 「加载更早的通知」。
  ///
  /// 不自动翻页：公告排在这一段的下面，往列表尾部追加历史通知会把公告
  /// 一路往下顶，用户正看着的公告会突然跑走。给一个显式按钮，位置就稳了。
  Widget _moreButton() {
    return Center(
      child: TextButton(
        onPressed: _loadingMore
            ? null
            : () {
                setState(() => _loadingMore = true);
                unawaited(_loadSystem(refresh: false));
              },
        child: _loadingMore
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 1.6),
              )
            : const Text(
                '加载更早的通知',
                style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary),
              ),
      ),
    );
  }

  Widget _sysRow(SysNotifyItem n) {
    final open = _expanded.contains(n.id);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _toggle(n),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // 圆点位置固定占 10px：未读变已读时标题不左右跳。
                SizedBox(
                  width: 10,
                  child: n.isRead
                      ? null
                      : Center(
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: AppColors.danger,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    n.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: n.isRead ? FontWeight.w500 : FontWeight.w600,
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
                Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  size: 17,
                  color: AppColors.textTertiary,
                ),
              ],
            ),
            if (open && n.body.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 16, top: 8, right: 4),
                child: Text(
                  n.body,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.7,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            // 跳转只放在展开区：点行仍然是「展开读全文」，
            // 直接跳会把订单号、金额这些正文跳过。
            if (open && _jumpLabel(n) != null)
              Padding(
                padding: const EdgeInsets.only(left: 16, top: 8),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (!n.isRead) unawaited(_markRead(n.id));
                    final route = _jumpRoute(n);
                    if (route != null) unawaited(Navigator.of(context).push(route));
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _jumpLabel(n)!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.primary,
                        ),
                      ),
                      const Icon(Icons.chevron_right,
                          size: 13, color: AppColors.primary),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 能跳的系统通知才给按钮。白名单放在客户端：通知文案由服务端定型，
  /// 但「哪条能跳到哪」是导航逻辑，不该让后台模板来决定。
  String? _jumpLabel(SysNotifyItem n) {
    switch (n.code) {
      case 'order_paid':
      case 'order_done':
      case 'refund_approved':
      case 'refund_rejected':
        return '查看订单';
      case 'withdraw_approved':
      case 'withdraw_rejected':
        return '查看提现';
      case 'point_adjust':
        return '查看明细';
      case 'member_code_changed':
      case 'profile_updated':
        return '查看我的资料';
      case 'account_kicked':
        return '账号与安全';
      case 'article_removed':
        return '查看帖子';
      case 'content_approved':
      case 'content_rejected':
        return n.refType == 'product' ? '查看商品' : '查看内容';
    }
    return null;
  }

  Route<void>? _jumpRoute(SysNotifyItem n) {
    switch (n.code) {
      case 'order_paid':
      case 'order_done':
      case 'refund_approved':
      case 'refund_rejected':
        return n.refId > 0 ? OrderDetailPage.route(n.refId) : null;
      case 'withdraw_approved':
      case 'withdraw_rejected':
        return WithdrawPage.route();
      case 'point_adjust':
        return PointDetailPage.route();
      case 'member_code_changed':
      case 'profile_updated':
        // 通知只发给本人，落在自己的主页才能看到刚改的会员码/昵称。
        final me = AuthStore.instance.user?.id ?? 0;
        return me > 0 ? ProfileDetailPage.route(me) : null;
      case 'account_kicked':
        return SecurityPage.route();
      case 'article_removed':
        // 被下架的帖子详情会显示「不存在或已下架」，用户能核对是哪一篇；
        // 评论删除没有文章 id，跳不了，所以没有入口。
        return n.refId > 0
            ? MaterialPageRoute<void>(
                builder: (_) => ArticleDetailPage(id: n.refId))
            : null;
      case 'content_approved':
      case 'content_rejected':
        if (n.refId <= 0) return null;
        if (n.refType == 'product') {
          return ProductDetailPage.route(n.refId);
        }
        // 视频帖会由详情页自己重定向到全屏播放。
        return MaterialPageRoute<void>(
            builder: (_) => ArticleDetailPage(id: n.refId));
    }
    return null;
  }

  /// 公告行：沿用原来的形态（标题 + 三行摘要，点开弹窗看全文）。
  /// 公告只有几十到几百字，做成弹窗比塞进列表里更容易读完。
  Widget _noticeRow(({String title, String content}) n) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openNotice(n.title, n.content),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              n.title,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
            if (n.content.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                n.content,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _openNotice(String title, String content) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.5,
          ),
          child: SingleChildScrollView(
            child: Text(
              content,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.75,
                color: Color(0xFF4A4A4A),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('知道了', style: TextStyle(color: AppColors.primary)),
          ),
        ],
      ),
    );
  }
}
