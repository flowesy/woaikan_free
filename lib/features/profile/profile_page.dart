import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/brand_config.dart';
import '../../app/theme.dart';
import '../../api_config.dart';
import '../../widgets/login_guide.dart';
import '../../widgets/update_dot.dart';
import '../../widgets/user_avatar.dart';
import '../../core/app_update.dart';
import '../../core/todo.dart';
import '../auth/auth_models.dart';
import '../auth/auth_store.dart';
import '../invite/invite_api.dart';
import '../invite/invite_page.dart';
import '../market/my_orders_page.dart';
import '../market/publish_product_page.dart';
import '../market/withdraw_page.dart';
import '../point/point_api.dart';
import '../point/point_level.dart';
import '../point/point_level_page.dart';
import '../point/point_level_style.dart';
import '../point/point_sign_page.dart';
import '../settings/settings_page.dart';
import 'follow_list_page.dart';
import 'profile_api.dart';
import 'my_review_page.dart';
import 'profile_detail_page.dart';
import 'support_page.dart';

/// 我的 · 个人中心。
///
/// 用 ListenableBuilder 监听登录态：登录或退出后本页自动重建，
/// 不需要手动 setState，也不需要从登录页回传结果。
///
/// 2026-11-19 整改：
///   - 头部改浅色渐变 #FFEAE1 → #B6FAFF，**所有文字跟着改深色**
///     （白字压在浅底上完全看不清，这是这次最容易踩的坑）；
///   - 删掉整个「游戏中心」；
///   - 会员与权益改深色黑金卡，开通会员提成底部主按钮；
///   - 钱包/订单/我的发布（M84 前是「我的应用」占位）/我的商品改柔光色底 + 同色系图标；
///   - 头像可点，进个人主页（`ProfileDetailPage`）。
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  /// 关注数 / 粉丝数。服务端读计数列，这里只负责显示。
  /// 拿不到就是 0，不阻断整页。
  int _followingCount = 0;
  int _followerCount = 0;

  /// 我收藏了多少篇。原来这一格是「获赞」——全站没有点赞，永远是 0 且点了
  /// 弹「开发中」。2026-11-26 换成收藏：有真实数据，点进去就是收藏列表。
  int _favoriteCount = 0;

  /// 爱看点余额与签到状态。取不到就用空值，横幅照常显示，
  /// 不因为一个汇总接口失败让整页变白。
  PointSummary _points = PointSummary.empty;

  /// 邀请卡上的两个数字。为 null 时卡片显示静态文案，不留空白也不报错。
  InviteSummary? _invite;

  /// 汇总接口是否已经回来过。
  ///
  /// 等级徽章只在这个为 true 时才画：首帧 `earnedAuto` 是 0，
  /// 按它算出来是 Lv.1，先画再跳会闪一下，而且新用户会看到假的 Lv.1。
  /// 宁可不显示，也不显示错的值。
  bool _pointsLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadCounts();
    _loadPoints();
    // 登录/退出后重新取一次：换账号时数字必须是新的。
    AuthStore.instance.addListener(_loadCounts);
    AuthStore.instance.addListener(_loadPoints);
  }

  @override
  void dispose() {
    AuthStore.instance.removeListener(_loadCounts);
    AuthStore.instance.removeListener(_loadPoints);
    super.dispose();
  }

  /// 只拉汇总。任务列表归签到页管，我的页不再需要它——
  /// 少一个请求，也少一处「两页显示不同进度」的可能。
  Future<void> _loadPoints() async {
    final me = AuthStore.instance.user;
    if (me == null) {
      if (mounted) {
        setState(() {
          _points = PointSummary.empty;
          _pointsLoaded = false;
        });
      }
      return;
    }
    _loadInvite();
    try {
      final s = await PointApi.summary();
      if (!mounted) return;
      setState(() {
        _points = s;
        _pointsLoaded = true;
      });
    } catch (_) {
      // 静默失败：积分比整页次要，拿不到就显示 0，不阻断
    }
  }

  /// 邀请卡的副标题需要「已邀请 N 人 / 每人 +30」。
  ///
  /// 单独一次请求而不是塞进 `/point/summary`：邀请数据属于另一个域，
  /// 混进积分汇总会让两个域互相牵制。失败就当没有，卡片退回静态文案。
  Future<void> _loadInvite() async {
    if (AuthStore.instance.user == null) return;
    try {
      final s = await InviteApi.summary();
      if (!mounted) return;
      setState(() => _invite = s);
    } catch (_) {
      // 静默：邀请卡是加分项，拿不到不影响整页
    }
  }

  Future<void> _openInvite() async {
    await Navigator.of(context).push(InvitePage.route());
    if (!mounted) return;
    // 回来重拉：刚认领完，或刚分享出去，数字要跟着变。
    _loadInvite();
  }

  /// 进签到页。返回时带回最新汇总——在这里签完再退回来，
  /// 横幅必须立刻变成「已签到」，否则看着像没签成。
  ///
  /// 2026-11-24：头像行右侧那个签到胶囊已删除，横幅成为唯一入口。
  /// 用户拿到的反馈靠横幅右侧「去签到 → 已签到」的文字变化。
  Future<void> _openSignPage() async {
    final s = await Navigator.of(context).push(PointSignPage.route());
    if (!mounted) return;
    if (s != null) {
      setState(() {
        _points = s;
        _pointsLoaded = true;
      });
    } else {
      // 系统返回手势没带回值时兜底重拉，宁可多一次请求也不要显示旧状态。
      _loadPoints();
    }
  }

  Future<void> _loadCounts() async {
    final me = AuthStore.instance.user;
    if (me == null) {
      if (mounted) {
        setState(() {
          _followingCount = 0;
          _followerCount = 0;
          _favoriteCount = 0;
        });
      }
      return;
    }
    try {
      final p = await ProfileApi.get(me.id);
      if (!mounted) return;
      setState(() {
        _followingCount = p.followingCount;
        _followerCount = p.followerCount;
        // favoriteCount 只有「查自己」时服务端才下发，查别人恒为 0。
        _favoriteCount = p.favoriteCount;
      });
    } catch (_) {
      // 静默失败：三个数字比整页重要程度低
    }
  }

  /// 头部渐变：暖橙 → 浅青，方向 152°（左上到右下）。
  ///
  /// 只用于本页，不进 AppColors：它是「我的」页专属的版式，
  /// 不是全 App 的品牌色。以后若全 App 统一，再提到色板里。
  static const _headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFEAE1), Color(0xFFB6FAFF)],
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AuthStore.instance,
      builder: (context, _) {
        final store = AuthStore.instance;
        final loggedIn = store.isLoggedIn;

        // 整页都需要账号。未登录时只给引导，不露半截内容——
        // 露出资产卡、会员卡却全都点不动，用户会以为这是功能而不是没登录。
        // 与「消息」页保持同一形态，两个 Tab 的未登录体验才一致。
        if (!loggedIn) {
          return SafeArea(
            bottom: false,
            child: Column(
              children: [
                _buildTitleBar(),
                const Expanded(
                  child: LoginGuide(
                    icon: Icons.person_outline,
                    title: '登录后查看个人中心',
                    subtitle: '资料、钱包、订单、会员都在这',
                  ),
                ),
              ],
            ),
          );
        }

        return ListView(
          padding: EdgeInsets.zero,
          children: [
            _buildHeader(context),
            Transform.translate(
              offset: const Offset(0, -18),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _buildAssets(context),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _buildPointBanner(context),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _buildInviteCard(context),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _buildSettings(context),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '我爱看 v${ApiConfig.versionLabel}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textTertiary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          '此版本为我爱看开源版，pro版请联系QQ群聊：814118166',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// 未登录时的标题栏。与「消息」页同一套样式，切 Tab 时视觉不跳。
  Widget _buildTitleBar() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Text(
            '我的',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final user = AuthStore.instance.user!;
    final topInset = MediaQuery.of(context).padding.top;

    return Container(
      padding: EdgeInsets.fromLTRB(18, topInset + 6, 10, 40),
      decoration: const BoxDecoration(gradient: _headerGradient),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部工具行。这一行不是为了好看，是为了把头像从「贴着状态栏」
          // 的位置压下来。只留右上一个真入口（设置）。
          SizedBox(
            height: 40,
            child: Row(
              children: [
                const Spacer(),
                // 齿轮是「三处红点」的第一级：有新版本就在这里点一滴红。
                ValueListenableBuilder<String>(
                  valueListenable: AppUpdate.pending,
                  builder: (context, pending, _) => _headerAction(
                    icon: Icons.settings_outlined,
                    tip: '设置',
                    dot: pending.isNotEmpty,
                    onTap: () =>
                        Navigator.of(context).push(SettingsPage.route()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAvatar(context, user),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(
                      user.nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    // 简介：没填就给一句引导语，位置固定占一行。
                    Text(
                      user.bio.isEmpty ? '填写个性签名，让大家认识你…' : user.bio,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    // 用 Wrap 而不是 Row：标签多了会换行，不会溢出报黄条。
                    //
                    // 2026-11-24 改版：删掉独立的「靓号」胶囊，靓号这件事改由
                    // 会员码本身承载——is_vanity=1 时整颗胶囊变金。位置没动、
                    // 信息没丢，一行少一颗胶囊。
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _chip(
                          '会员码 ${user.memberCodeLabel}',
                          background: user.isVanity
                              ? AppColors.gold
                              : const Color(0xB8FFFFFF),
                          color: user.isVanity
                              ? AppColors.goldInk
                              : AppColors.textPrimary,
                          bold: user.isVanity,
                        ),
                        // 等级按「自然获得」换算，阈值在 point_level.dart，
                        // 后端只给 earnedAuto。两种情况下不画这颗：
                        // 汇总还没回来（会先闪一个假的 Lv.1）、
                        // 老后端不下发 earnedAuto（会让所有人都是 Lv.1）。
                        //
                        // 2026-11-25：这颗粒子成了等级中心的入口，颜色按档位取
                        // （十档见 point_level_style.dart），等级越高越沉。
                        if (_pointsLoaded && _points.earnedAuto != null)
                          _buildLevelChip(_points.earnedAuto!),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _stat(context, '关注', '$_followingCount',
                  onTap: () => _openFollowList(0)),
              _stat(context, '粉丝', '$_followerCount',
                  onTap: () => _openFollowList(1)),
              // 原「获赞」：全站不做点赞，永远是 0、点了弹「开发中」。
              // 换成收藏——有真实数据，点进去就是自己的收藏列表。
              _stat(context, '收藏', '$_favoriteCount', onTap: _openFavorites),
            ],
          ),
        ],
      ),
    );
  }

  Widget _headerAction({
    required IconData icon,
    required String tip,
    required VoidCallback onTap,
    bool dot = false,
  }) {
    final circle = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // 浅底上用白色半透明，不再用原来压紫底的 18% 白。
        color: Colors.white.withValues(alpha: 0.62),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 19, color: AppColors.textPrimary),
    );

    return Semantics(
      label: tip,
      button: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: dot
            ? Stack(
                clipBehavior: Clip.none,
                children: [
                  circle,
                  const Positioned(
                    right: -1,
                    top: -1,
                    child: UpdateDot(ring: true),
                  ),
                ],
              )
            : circle,
      ),
    );
  }

  /// 头像：可点，进个人主页。
  ///
  /// 改资料仍然只有「设置 → 账号卡右侧的编辑」一个入口；
  /// 这里点进去是「看」自己的主页，不是编辑。
  Widget _buildAvatar(BuildContext context, AppUser user) {
    return GestureDetector(
      onTap: () => Navigator.of(context).push(ProfileDetailPage.route(user.id)),
      child: UserAvatar(
        size: 68,
        url: user.avatarUrl,
        fallbackText:
            user.nickname.isEmpty ? '?' : user.nickname.characters.first,
        // 浅色头部上，半透明白会透出底色；用深紫底让头像边缘干净。
        backgroundColor: const Color(0xFF6C40D4),
        border: Border.all(color: Colors.white, width: 2),
        fontSize: 26,
      ),
    );
  }

  /// 头部小标签。胶囊底 + 深色或亮色字，与头部的浅色渐变配套。
  ///
  /// 高度固定 18 而不是靠 padding 撑：一颗是「会员码 10081」（10 个字），
  /// 另一颗是「Lv.37」（5 个字符），行高不一样会在同一行里高低不齐。
  /// 等级胶囊：既是标识也是入口，点一下进等级中心。
  ///
  /// 热区比看上去大：胶囊本体只有 18px 高，四周各补 5px 让拇指够得着。
  /// 这点内边距会把 Wrap 这一行撑高 10px，但两颗胶囊仍然中心对齐，
  /// 视觉上看不出差别。
  Widget _buildLevelChip(int earned) {
    final lv = levelOf(earned);
    final tier = tierStyleOf(lv);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(PointLevelPage.route(earned)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 5),
        child: _chip(
          'Lv.$lv',
          background: tier.bg,
          color: tier.fg,
          bold: true,
          border: tier.border,
        ),
      ),
    );
  }

  Widget _chip(
    String text, {
    Color background = const Color(0xB8FFFFFF),
    Color color = AppColors.textPrimary,
    bool bold = false,
    Color? border,
  }) {
    return Container(
      height: 18,
      constraints: const BoxConstraints(maxWidth: 150),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(9),
        border: border == null ? null : Border.all(color: border, width: 0.8),
      ),
      // 垂直居中用 Center(widthFactor: 1) 而不是 Container.alignment：
      // 后者会让容器向父级可用宽度撑满（金色会员码会变成一条长条），
      // widthFactor 才是「宽度贴合文字、高度撑满 18」。
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 10.5,
            height: 1.1,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  /// [onTap] 为空时点了弹「开发中」占位。现在三格都有真实去处
  /// （关注/粉丝进列表页、收藏进自己的收藏 tab），这个兜底只是防御。
  ///
  /// 三个数字**只在这里刷新**（用户 2026-11-23 定）：不加下拉、不随切 tab
  /// 自动刷。进页面时拉一次，回来再拉一次——用户可能在列表里取关过。
  Future<void> _openFollowList(int tab) async {
    final me = AuthStore.instance.user;
    if (me == null) return;
    unawaited(_loadCounts());
    await Navigator.of(context).push(
      FollowListPage.route(userId: me.id, initialTab: tab),
    );
    if (mounted) unawaited(_loadCounts());
  }

  /// 点「收藏」→ 自己的主页，直接落在收藏 tab（`initialTab: 2`）。
  ///
  /// 回来重拉一次计数：用户可能在里面取消了几个收藏，数字要跟着变。
  /// 与「关注 / 粉丝」同一个刷新口径——只在这两处刷，不加下拉、不随切 tab 刷。
  Future<void> _openFavorites() async {
    final me = AuthStore.instance.user;
    if (me == null) return;
    await Navigator.of(context).push(
      ProfileDetailPage.route(me.id, initialTab: 2),
    );
    if (mounted) unawaited(_loadCounts());
  }

  Widget _stat(BuildContext context, String label, String value,
      {VoidCallback? onTap}) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap ?? () => showTodo(context, label),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 资产卡四格的去向。
  ///
  /// 2026-11-26 商城上线后，钱包→提现、订单→我的订单、我的商品→我发布的。
  /// 2026-11-28（M84）：「我的应用」占位删除（应用分发整条线不做），
  /// 换成「我的发布」——原资产卡下方那行整条入口（旧名「我的审核」）同步删除，
  /// 同一页不摆两个入口。「审核中/已驳回」这类**状态**语义仍在
  /// 个人主页角标与通知中心里，不随入口改名变化。
  void _openAsset(String label) {
    switch (label) {
      case '钱包':
        Navigator.of(context).push(WithdrawPage.route());
        return;
      case '订单':
        Navigator.of(context).push(MyOrdersPage.route());
        return;
      case '我的发布':
        Navigator.of(context).push(MyReviewPage.route());
        return;
      case '我的商品':
        Navigator.of(context).push(MyProductsPage.route());
        return;
    }
  }

  /// 资产卡：四个入口从「裸线条图标」改成「柔光色底 + 同色系图标」。
  ///
  /// 浅色头部下，纯线条图标会发虚；加一块 46×46 的浅色圆角底，
  /// 既有块面识别度，又不会像深色实心块那样压住页面。
  Widget _buildAssets(BuildContext context) {
    const items = <(IconData, String, Color, Color)>[
      (
        Icons.account_balance_wallet_outlined,
        '钱包',
        Color(0xFFFF9F43),
        Color(0xFFFFF1E3),
      ),
      (
        Icons.receipt_long_outlined,
        '订单',
        Color(0xFF4B7BEC),
        Color(0xFFEAF0FF),
      ),
      (Icons.description_outlined, '我的发布', Color(0xFF8A5AF6), Color(0xFFF3EFFE)),
      (
        Icons.storefront_outlined,
        '我的商品',
        Color(0xFF36C65A),
        Color(0xFFE9F8EE),
      ),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Row(
        children: items.map((it) {
          return Expanded(
            child: InkWell(
              onTap: () => _openAsset(it.$2),
              child: Column(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: it.$4,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Icon(it.$1, color: it.$3, size: 22),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    it.$2,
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

  /// 爱看点入口：一条金色横幅。
  ///
  /// 2026-11-24 第二次改版：原来那张深色资产卡（余额 + 签到按钮）和下面的
  /// 白色任务卡都搬进了签到页，我的页只留这一个入口。
  /// 理由是三张卡视觉权重一样、用户没有落点，任务列表还把页面撑到一屏半。
  ///
  /// 底色用浅金而不是深色：整页只剩这一处金，深色会跟签到页的金卡抢重点；
  /// 浅金在浅色页面里更「轻」，读起来像入口而不像资产。
  /// 邀请卡（2026-11-25）。位置在签到下面、设置上面——
  /// 上半屏是「能拿到好处」的区域，往下才是设置与客服。
  ///
  /// 白卡 + 珊瑚红点缀，不做第二块深色大横幅：金色签到已经占了深色块，
  /// 再来一个会打架；电商类个人中心里会员卡是深色、其余都是白卡，也是同一道理。
  Widget _buildInviteCard(BuildContext context) {
    final s = _invite;
    final pts = s?.pointsPerInvite ?? 0;
    final invited = s?.invitedTotal ?? 0;

    // 三个文案分支：任务被关掉 / 已经邀请过人 / 从没邀请过。
    // 不写成「已邀请 0 人」，那读起来像出错。
    final String subtitle;
    if (pts <= 0) {
      subtitle = '邀请好友注册，一起领${BrandConfig.pointsName}';
    } else if (invited > 0) {
      subtitle = '已邀请 $invited 人 · 每人 +$pts ${BrandConfig.pointsShort}';
    } else {
      subtitle = '每邀请 1 位好友 +$pts ${BrandConfig.pointsShort}';
    }

    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
        onTap: _openInvite,
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 12, 13, 11),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.inviteLine),
            borderRadius: BorderRadius.circular(AppSizes.cardRadius),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.inviteSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.card_giftcard,
                  size: 18,
                  color: AppColors.invite,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '邀请好友',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.invite,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Text(
                  '立即邀请',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPointBanner(BuildContext context) {
    final signed = _points.signedToday;
    final streak = _points.streakDay;
    final unit = BrandConfig.pointsShort;

    // 最高档从下发规则里取，不写死 15——后台改了分值这句要跟着变。
    final maxPts = _points.signRules.isEmpty ? 0 : _points.signRules.last;

    // 四种文案，最后两种是兜底：后端还是旧版（不下发 signRules）或接口挂了，
    // 不能写成「连签最多 0 看点，今天可得 0」这种自相矛盾的句子。
    final String subtitle;
    if (signed) {
      subtitle = _points.nextPoints > 0
          ? '今天已签到，明天可得 ${_points.nextPoints} $unit'
          : '今天已签到';
    } else if (_points.nextPoints <= 0) {
      subtitle = '签到、做任务都能领${BrandConfig.pointsName}';
    } else if (streak > 0) {
      subtitle = '已连续签到 $streak 天，今天可得 ${_points.nextPoints} $unit';
    } else if (maxPts > 0) {
      subtitle = '连签最多 $maxPts $unit，今天可得 ${_points.nextPoints}';
    } else {
      subtitle = '今天可得 ${_points.nextPoints} $unit';
    }

    return Material(
      color: AppColors.goldSoft,
      borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
        onTap: _openSignPage,
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 12, 13, 11),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.goldLine),
            borderRadius: BorderRadius.circular(AppSizes.cardRadius),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.gold,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.event_available_outlined,
                      size: 18,
                      color: AppColors.goldInk,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '每日签到领爱看点',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.goldOnSoft,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.goldOnSoftSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 「去签到」是按钮，「已签到」只是状态，别让后者看起来还能点。
                  Container(
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: signed ? AppColors.goldSoft : AppColors.gold,
                      borderRadius: BorderRadius.circular(13),
                      border: signed
                          ? Border.all(color: AppColors.goldLine)
                          : null,
                    ),
                    child: Text(
                      signed ? '已签到' : '去签到',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: signed ? AppColors.goldDeep : AppColors.goldInk,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // 分隔线下面放余额与累计：用户会想知道「我现在有多少」，
              // 但这不是这一屏的主角，所以压成一行小字。
              Container(
                padding: const EdgeInsets.only(top: 9),
                decoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: AppColors.goldLine, width: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    _bannerStat('余额', BrandConfig.amount(_points.balance)),
                    const SizedBox(width: 16),
                    // 与等级同口径：显示任务累计（自然获得），不含后台补偿。
                    // 叫「任务累计」而不是「累计」：余额里含补偿，两个数不相等，
                    // 标题不把范围说死，用户会拿余额去减这个数算账。
                    // 老后端没有 earnedAuto 时退回累计获得，不至于显示成 0。
                    _bannerStat(
                      '任务累计',
                      BrandConfig.amount(_points.earnedAuto ?? _points.totalEarned),
                    ),
                    const Spacer(),
                    const Text(
                      '任务与明细',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.goldOnSoftSub,
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      size: 13,
                      color: AppColors.goldOnSoftSub,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bannerStat(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            color: AppColors.goldOnSoftSub,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          value,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: AppColors.goldOnSoft,
          ),
        ),
      ],
    );
  }

  Widget _buildSettings(BuildContext context) {
    // 只剩「客服与反馈」一项：「设置」在头部右上角，「关于我们」在设置页里。
    // 原来这里是个数组 + 循环，只有一项时那层循环没有意义，直接写一个 ListTile。
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: () => Navigator.of(context).push(SupportPage.route()),
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        leading: const Icon(
          Icons.headset_mic_outlined,
          size: 20,
          color: AppColors.textSecondary,
        ),
        title: const Text(
          '客服与反馈',
          style: TextStyle(fontSize: 14, color: AppColors.textPrimary),
        ),
        trailing: const Icon(
          Icons.chevron_right,
          size: 18,
          color: AppColors.textTertiary,
        ),
      ),
    );
  }
}
