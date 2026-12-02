import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import '../../core/app_update.dart';
import '../../core/deep_links.dart';
import '../../core/invite_pending.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/update_dot.dart';
import '../article/feed_signal.dart';
import '../article/article_api.dart';
import '../article/article_detail_page.dart';
import '../article/video_page.dart';
import '../auth/auth_store.dart';
import '../auth/login_page.dart';
import '../home/home_page.dart';
import '../message/message_page.dart';
import '../message/chat_alert.dart';
import '../message/chat_api.dart';
import '../message/chat_page.dart';
import '../message/chat_ws.dart';
import '../message/notify_api.dart';
import '../profile/profile_page.dart';
import '../square/square_page.dart';
import '../article/parse/parse_page.dart';
import '../article/publish/publish_page.dart';
import '../market/publish_product_page.dart';
import 'shell_signals.dart';

/// 应用外壳：底部五个视觉槽位 + 页面常驻。
///
/// 用 IndexedStack 而不是「点一下才建、切走就销毁」：
/// 四个 Tab 页面在启动时装好，切 Tab 只是换露出的那一层，页面本身不重建。
/// 于是滑到一半的列表、填了一半的输入框，切走再回来都还在原处——
/// 用户说的「僵硬」，本质就是页面在反复重建。
///
/// 中间的发布按钮**不在 IndexedStack 里**，它只是底部栏上的一个按钮，
/// 点击弹底部面板（showModalBottomSheet），不参与页面切换。
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => MainShellState();
}

class MainShellState extends State<MainShell> {
  int _index = 0;

  /// 邀请码确认条正在弹。深链与回前台可能同时触发，加个闸避免叠两层。
  bool _invitePrompting = false;

  /// 私信未读 + 互动提醒未读的总和，只用于底栏红点。
  final ValueNotifier<int> _unread = ValueNotifier<int>(0);
  StreamSubscription<Map<String, dynamic>>? _chatSub;
  Timer? _unreadTimer;

  @override
  void initState() {
    super.initState();
    _chatSub = ChatWs.instance.frames.listen(_onChatFrame);
    chatUnreadTick.addListener(_onTick);
    // 提醒被读掉 / 新增时也刷新——底栏红点是两个来源之和。
    notifyUnreadTick.addListener(_onTick);
    // 回前台补一次私信同步：App 在后台时 WS 可能早就断了，
    // 断线期间的消息不会重推，只能自己拉。
    appForeground.addListener(_onForeground);
    // 深链刚收到的邀请码：已登录时弹确认条，不静默绑定。
    InvitePending.incomingLink.addListener(_onIncomingInvite);
    // 深链带来的帖子。冷启动那一次写在 MainShell 挂载之前，
    // 光靠监听会漏掉，所以首帧后还要主动取一次（见下面的 postFrame）。
    DeepLinks.pendingPost.addListener(_onDeepLinkPost);
    // 同意协议之后再放行：未同意时深链的帖子要压着，不能为了开一页先联网。
    legalAccepted.addListener(_onDeepLinkPost);
    // 重连成功同样要补：管道接上 ≠ 数据补齐。
    ChatWs.instance.onReconnected = _requestResync;
    // 横幅与提示音：预加载音频、读开关（都不阻塞首帧）
    unawaited(ChatAlert.instance.init());
    if (AuthStore.instance.isLoggedIn) unawaited(_refreshUnread());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _onDeepLinkPost();
      unawaited(_maybePromptPendingInvite());
    });
  }

  @override
  void dispose() {
    _chatSub?.cancel();
    _unreadTimer?.cancel();
    chatUnreadTick.removeListener(_onTick);
    notifyUnreadTick.removeListener(_onTick);
    appForeground.removeListener(_onForeground);
    InvitePending.incomingLink.removeListener(_onIncomingInvite);
    DeepLinks.pendingPost.removeListener(_onDeepLinkPost);
    legalAccepted.removeListener(_onDeepLinkPost);
    if (ChatWs.instance.onReconnected == _requestResync) {
      ChatWs.instance.onReconnected = null;
    }
    _unread.dispose();
    super.dispose();
  }

  void _onTick() => unawaited(_refreshUnread());

  void _onForeground() {
    if (!appForeground.value) return;
    _requestResync();
    unawaited(_maybePromptPendingInvite());
  }

  void _onIncomingInvite() {
    if (InvitePending.incomingLink.value == null) return;
    unawaited(_maybePromptPendingInvite());
  }

  /// 深链带来了一篇帖子：取走编号后按类型打开。
  ///
  /// **必须多查一次详情**：链接里只有 id，而视频要直达 `VideoPage`——
  /// 走 `ArticleDetailPage` 中转会先闪一帧白底（与分享面板同一个坑）。
  /// `ArticleApi` 有进程内缓存，紧接着详情页自己再取一次是命中，不重复请求。
  ///
  /// 内容已删 / 不可见就静默留在首页：用户是从浏览器点进来的，
  /// 一句「帖子不存在」只会让他以为是 App 坏了。
  void _onDeepLinkPost() {
    final id = DeepLinks.pendingPost.value;
    if (id == null || !mounted) return;
    // 合规硬要求：未同意协议前一条请求都不许发，而开详情要先查类型。
    // 这里**不消费** pending，等同意那一刻由下面的 legalAccepted 监听补上。
    if (!legalAccepted.value) return;
    // 立刻消费，否则它会一直挂着，下次深链到达前被重复打开。
    DeepLinks.pendingPost.value = null;
    unawaited(_openPostById(id));
  }

  Future<void> _openPostById(int id) async {
    try {
      final detail = await ArticleApi.detail(id);
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => detail.item.isVideo
              ? VideoPage(articleId: id)
              : ArticleDetailPage(id: id),
        ),
      );
    } catch (_) {
      // 取不到就不跳：留在首页，让用户自己找。
    }
  }

  /// 已登录用户遇到邀请码：弹一条确认，不静默绑定。
  ///
  /// 触发来源有三个：冷启动读剪贴板、从后台回前台、深链刚到达。
  /// 同一个码只提示一次；忽略后清掉待认领，避免下次又弹。
  Future<void> _maybePromptPendingInvite() async {
    if (!AuthStore.instance.isLoggedIn || _invitePrompting) return;

    final p = await InvitePending.peek();
    var code = p?.code ?? '';
    if (code.isEmpty) {
      code = await InvitePending.readClipboardCode() ?? '';
    }
    if (!mounted || code.isEmpty) return;

    final last = await InvitePending.lastPromptedCode();
    if (last == code) {
      // 这个码已经问过用户了（忽略过），别再打扰。
      await InvitePending.clear();
      if (InvitePending.incomingLink.value == code) {
        InvitePending.incomingLink.value = null;
      }
      return;
    }
    await InvitePending.markPrompted(code);
    if (!mounted) return;

    _invitePrompting = true;
    try {
      final bind = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppSizes.sheetRadius),
          ),
        ),
        builder: (ctx) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '检测到邀请码',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '邀请码 $code，绑定到当前账号？',
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.6,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textPrimary,
                            side: const BorderSide(color: AppColors.divider),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('忽略'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          onPressed: () => Navigator.of(ctx).pop(true),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('绑定'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

      if (!mounted) return;
      if (bind == true) {
        final inv = await InvitePending.claimOnLogin(manualCode: code);
        if (!mounted) return;
        AppToast.show(
          context,
          inv == null ? '绑定失败，可能已绑定或已超过 24 小时' : '已绑定邀请人',
          tone: inv == null ? AppToastTone.error : AppToastTone.success,
        );
      } else {
        // 用户明确忽略：清掉待认领，别在下次回前台再弹。
        await InvitePending.clear();
      }
    } finally {
      _invitePrompting = false;
      if (InvitePending.incomingLink.value == code) {
        InvitePending.incomingLink.value = null;
      }
    }
  }

  /// 请求一次私信数据重同步。
  ///
  /// 只发信号不直接拉：谁需要谁自己听，避免外壳和消息页各拉一遍。
  void _requestResync() {
    if (!AuthStore.instance.isLoggedIn) return;
    chatResyncTick.value++;
  }

  /// 收到新消息就刷新一次红点。这里不是轮询：
  /// 只有 WS 推来消息或别的页面主动通知时才发请求。
  ///
  /// 横幅与提示音不在这里触发：`ChatAlert.init()` 自己订阅了同一路帧，
  /// 少一处「外壳忘了接」的隐患（2026-11-21 真机上就是红点会变、横幅不弹）。
  void _onChatFrame(Map<String, dynamic> f) {
    final type = f['type']?.toString();
    if (type != 'msg' && type != 'recall') return;
    _unreadTimer?.cancel();
    _unreadTimer = Timer(const Duration(milliseconds: 400), () {
      unawaited(_refreshUnread());
    });
  }

  /// 点横幅进会话。会话对象可能是 null（本地库还没这一行），那样就只收起横幅。
  Future<void> _openAlert(ChatAlertData data) async {
    ChatAlert.instance.consume();
    final conv = data.conversation;
    if (conv == null) return;
    await Navigator.of(context).push(ChatPage.route(conv));
    if (mounted) _requestResync();
  }

  /// 底栏红点 = 私信未读 + 互动提醒未读。
  ///
  /// 两个接口并行发：它们互不依赖，串起来等就是白等一倍时间。
  /// 任一失败按 0 算——红点少一个数字，好过整个底栏不敢显示。
  Future<void> _refreshUnread() async {
    if (!AuthStore.instance.isLoggedIn) {
      _unread.value = 0;
      return;
    }
    final r = await Future.wait<int>([
      ChatApi.unread().catchError((_) => 0),
      NotifyApi.unread().then((u) => u.total).catchError((_) => 0),
    ]);
    _unread.value = r[0] + r[1];
  }

  /// 供子页面跳转到指定 Tab（例如「我的」里点钱包跳到广场商城）。
  void switchTo(int index) => _select(index);

  /// 切 Tab。
  ///
  /// 除了换 IndexedStack 的下标，还要把下标写进 [currentTabIndex] ——
  /// 广场里的视频靠它知道自己「已经不在屏幕上了」，从而停掉播放。
  /// IndexedStack 不会销毁页面，也没有任何生命周期回调可用，这是唯一可靠的信号。
  void _select(int index) {
    if (index < 0 || index > 3) return;
    currentTabIndex.value = index;
    if (index == _index) return;
    setState(() => _index = index);
    // 切到消息 tab 就同步一次：IndexedStack 不会重建页面，
    // 不主动拉的话用户看到的是上次进来时的旧列表。
    if (index == 2) _requestResync();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      body: Stack(
        children: [
          IndexedStack(
            index: _index,
            children: const [
              HomePage(),
              SquarePage(),
              MessagePage(),
              ProfilePage(),
            ],
          ),
          // 新消息横幅压在页面之上，但不吃点击（收起时 IgnorePointer）
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ChatAlertBanner(onOpen: _openAlert),
          ),
        ],
      ),
      bottomNavigationBar: ListenableBuilder(
        // badgeOn 也要监听：设置里关掉红点后返回，底栏不会重建，
        // 只靠 _unread 的通知是推不到这里的。
        listenable: Listenable.merge([
          AppUpdate.pending,
          _unread,
          ChatAlert.instance.badgeOn,
        ]),
        builder: (context, _) => _buildBottomBar(
          context,
          hasUpdate: AppUpdate.pending.value.isNotEmpty,
          // 关掉红点只是不画数字，未读数照常统计——
          // 用户进消息页仍然能看到哪条没读。
          unread: ChatAlert.instance.badgeOn.value ? _unread.value : 0,
        ),
      ),
    );
  }

  /// 底部导航（2026-11-23 定稿：贴底，不做悬浮）。
  ///
  /// 之前试过悬浮胶囊（左右 12、底部 8、圆角 26），实际效果是「浮着一条、
  /// 底下还漏一条」，用户否掉。现在贴死屏幕底边，只保留这一轮做对的部分：
  /// 图标 23 + 文字 10、选中态填充色、发布键 44 圆、未读/更新红点。
  ///
  /// 广场视频子页整屏是黑的，底栏用 `AppColors.videoBg` 与页面**完全同色**，
  /// 视觉上连成一片；用纯黑会因为差 8 个色阶在暗光下看到接缝。
  /// 浅色页用 0.5px 发丝线代替投影：贴底之后上方投影只会显脏。
  Widget _buildBottomBar(
    BuildContext context, {
    required bool hasUpdate,
    required int unread,
  }) {
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return ValueListenableBuilder<bool>(
      valueListenable: squareVideoActive,
      builder: (context, videoOn, _) {
        final dark = videoOn && _index == kSquareTabIndex;
        return Container(
          height: 56 + bottomInset,
          padding: EdgeInsets.only(bottom: bottomInset),
          decoration: BoxDecoration(
            color: dark ? AppColors.videoBg : Colors.white,
            border: Border(
              top: BorderSide(
                color: dark ? const Color(0xFF1A1A1A) : const Color(0x0F000000),
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            children: [
              _tab(0, Icons.home_filled, Icons.home_outlined, '首页',
                  dark: dark),
              _tab(1, Icons.grid_view_rounded, Icons.grid_view_outlined, '广场',
                  dark: dark),
              _publishSlot(dark: dark),
              _tab(2, Icons.chat_bubble, Icons.chat_bubble_outline, '消息',
                  dot: unread > 0, dark: dark),
              // 底栏也点一滴：新版本的红点要一眼能看见，逼用户先进「我的」
              // 才知道有更新，等于白做。
              _tab(3, Icons.person, Icons.person_outline, '我的',
                  dot: hasUpdate, dark: dark),
            ],
          ),
        );
      },
    );
  }

  Widget _tab(
    int index,
    IconData active,
    IconData inactive,
    String label, {
    bool dot = false,
    bool dark = false,
  }) {
    final selected = _index == index;
    final activeColor = dark ? Colors.white : AppColors.primary;
    final idleColor = dark ? const Color(0xFF8E8E93) : AppColors.textSecondary;
    final color = selected ? activeColor : idleColor;

    final icon = Icon(
      selected ? active : inactive,
      size: 23,
      color: color,
    );
    return Expanded(
      child: InkWell(
        // 只做点击切换，不做左右滑动：横滑会和商品横滑、图片轮播抢手势。
        onTap: () => _select(index),
        borderRadius: BorderRadius.circular(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            dot
                ? Stack(
                    clipBehavior: Clip.none,
                    children: [
                      icon,
                      const Positioned(
                        right: -4,
                        top: -2,
                        child: UpdateDot(size: 7, ring: true),
                      ),
                    ],
                  )
                : icon,
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 0.2,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 中间的凸起发布按钮。它是按钮不是 Tab，不改变当前页面。
  Widget _publishSlot({bool dark = false}) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _showPublishSheet(context),
        child: Center(
          child: Transform.translate(
            offset: const Offset(0, -6),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: AppColors.brandGradient,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary
                        .withValues(alpha: dark ? 0.45 : 0.32),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: const Icon(Icons.add_rounded, color: Colors.white, size: 26),
            ),
          ),
        ),
      ),
    );
  }

  void _showPublishSheet(BuildContext context) {
    showAppSheet<void>(
      context,
      title: '发布',
      child: Builder(
        builder: (sheetContext) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _publishTile(
                      sheetContext,
                      icon: Icons.edit_note_rounded,
                      title: '发帖子',
                      subtitle: '文字与图片',
                      color: AppColors.primary,
                      publishType: 'image_text',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _publishTile(
                      sheetContext,
                      icon: Icons.play_circle_outline_rounded,
                      title: '发视频',
                      subtitle: '上传一段视频',
                      color: AppColors.accent,
                      publishType: 'video',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _publishTile(
                      sheetContext,
                      icon: Icons.link_rounded,
                      title: '发布解析',
                      subtitle: '从分享链接取素材',
                      color: Color(0xFFFF9F43),
                      onOpen: () => Navigator.of(context).push<bool>(
                            ParsePage.route(),
                          ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _publishTile(
                      sheetContext,
                      // 2026-11-26：原「发软件」。应用分发这条线暂时不做，
                      // 位置先换成商品——但商品发布本身也还没开工，
                      // 所以点进去是一句定制的「正在筹备」，不是「功能待开发」。
                      icon: Icons.storefront_outlined,
                      title: '发布商品',
                      subtitle: '闲置与二手',
                      color: AppColors.success,
                      onOpen: () => Navigator.of(context)
                          .push<bool>(PublishProductPage.route()),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 发布前的登录闸。
  ///
  /// 2026-11-18 新增：之前四个格子直接进编辑页，未登录用户能认认真真
  /// 写完文案、选好图，点发布才被 401 顶回来，等于白干。
  /// 现在在**选完类型、还没开始编辑**的时候就拦一次。
  ///
  /// 返回 true 表示「可以继续」，此时用户一定已登录。
  Future<bool> _ensureLoggedIn() async {
    if (AuthStore.instance.isLoggedIn) return true;
    final ok = await Navigator.of(context).push<bool>(LoginPage.route());
    return ok == true && AuthStore.instance.isLoggedIn;
  }

  /// 2×2 大图标格。
  ///
  /// 一行 4 个在 360dp 屏上每格只有 80 宽，标题稍长就换行、热区也小；
  /// 2×2 每格 160 宽，可以带一行说明，单手也好点。
  Widget _publishTile(
    BuildContext sheetContext, {
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    String? publishType,
    Future<bool?> Function()? onOpen,
  }) {
    return Material(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          // 还没做的格子（发布商品）不进登录闸：拉人去登录、回来只说一句
          // 「暂未开放」，比直接说更气人。
          final todoOnly = publishType == null && onOpen == null;
          // 先收面板再走：登录页压在半截面板上不好看。
          Navigator.of(sheetContext).pop();
          if (todoOnly) {
            // 定制文案，不用 showTodo 的「X功能待开发」：那是给开发看的
            // 口径，摆在一个正经业务格子上很难看，而且什么都没告诉用户。
            AppToast.show(context, '商品发布正在筹备，先逛逛广场的商城');
            return;
          }
          // 登录闸放在这里，而不是发布按钮上 —— 用户动手前就知道要登录。
          if (!await _ensureLoggedIn()) return;
          if (!mounted) return;

          if (onOpen != null) {
            // 发布解析：解析页返回 true 才算真的发出去了。
            final published = await onOpen();
            // 解析页可能发图文也可能发视频，这里拿不到类型，
            // 两条流都戳一下 —— 顶多少刷一次，漏刷用户就得杀进程。
            if (published == true) {
              pokeFeed('image_text');
              pokeFeed('video');
            }
            return;
          }

          // 必须接住发布页的返回值：true 表示真的发出去了。
          // 之前这里把结果丢掉，首页就不知道该刷新 —— 用户发完回首页看到的还是旧列表，
          // 只能大退重进（2026-11-16 的问题）。
          //
          // 按类型分开通知：发图文刷首页、发视频刷广场视频流，
          // 别让用户正看着的那条流被无端重拉、滚回顶部。
          final published = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => PublishPage(initialType: publishType!),
            ),
          );
          if (published == true) pokeFeed(publishType!);
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(height: 11),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
