import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api_config.dart';
import '../../app/brand_config.dart';
import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/avatar_image.dart';
import '../../widgets/poster/poster_preview_page.dart';
import '../auth/auth_store.dart';
import 'invite_api.dart';
import 'invite_poster.dart';

/// 邀请系统。
///
/// 一页到底：**我的邀请码 → 两个数字 → 规则 → 谁邀请了我 → 我邀请了谁**。
/// 不拆成「邀请」和「邀请记录」两页：这一屏的所有数字都要同时出现
/// （认领后、改码后都要立刻刷新），分页只会让人来回跳。
///
/// 邀请码就是会员码，没有第二套编码——所以这里既没有「生成邀请码」，
/// 也没有「邀请码有效期」：会员码被后台改掉，旧链接自然失效。
class InvitePage extends StatefulWidget {
  const InvitePage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const InvitePage());

  @override
  State<InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends State<InvitePage> {
  InviteSummary? _s;
  bool _loading = true;
  String _error = '';

  final List<Invitee> _list = [];
  int _cursor = 0;
  bool _hasMore = false;
  bool _listLoaded = false;
  bool _loadingMore = false;

  /// 海报合成中。合成要解码头像 + 生成二维码，约几十毫秒，按钮得有反馈。
  bool _posting = false;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final s = await InviteApi.summary();
      if (!mounted) return;
      setState(() {
        _s = s;
        _loading = false;
      });
      _loadList(refresh: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '邀请信息加载失败，请稍后重试';
      });
    }
  }

  Future<void> _loadList({bool refresh = false}) async {
    if (!refresh && (_loadingMore || !_hasMore)) return;
    setState(() => _loadingMore = true);
    try {
      final p = await InviteApi.list(cursor: refresh ? 0 : _cursor);
      if (!mounted) return;
      setState(() {
        if (refresh) _list.clear();
        _list.addAll(p.items);
        _cursor = p.nextCursor;
        _hasMore = p.hasMore;
        _listLoaded = true;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _listLoaded = true;
        _loadingMore = false;
      });
    }
  }

  Future<void> _copyLink() async {
    final code = _s?.code ?? 0;
    if (code <= 0) return;
    final link = ApiConfig.inviteUrl(code);
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    AppToast.show(context, '邀请链接已复制，发到微信里就能用');
  }

  /// 生成邀请海报并推预览页。
  ///
  /// 取代原来的「二维码」弹窗：那个码不能存，用户只能截屏，截出来还带状态栏
  /// 和半透明遮罩。现在做成整张 750×1500 的图，与帖子海报同尺寸、同一套
  /// 码样式、同一个保存链路。
  ///
  /// 头像只读磁盘缓存——邀请页自己刚显示过，`files/img/` 里通常就有；
  /// 没命中画昵称首字，海报照常能出。
  Future<void> _openPoster() async {
    final code = _s?.code ?? 0;
    if (code <= 0 || _posting) return;
    setState(() => _posting = true);
    try {
      final u = AuthStore.instance.user;
      final bytes = await InvitePoster.build(
        code: code,
        nickname: u?.nickname ?? '',
        avatarUrl: u?.avatarUrl ?? '',
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        PosterPreviewPage.route(bytes: bytes, fileName: 'invite_$code'),
      );
    } catch (_) {
      if (mounted) {
        AppToast.show(context, '海报生成失败，请重试', tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  /// 手动填邀请码。窗口（24 小时）与「已绑定」都由服务端判，这里只显示结果。
  Future<void> _claimDialog() async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('填写邀请码', style: TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(9),
              ],
              decoration: const InputDecoration(
                hintText: '对方的会员码',
                hintStyle: TextStyle(fontSize: 13),
              ),
              style: const TextStyle(fontSize: 16, letterSpacing: 1),
            ),
            const SizedBox(height: 8),
            const Text(
              '只能填写一次，填完不可更换。',
              style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (code == null || code.isEmpty || !mounted) return;

    try {
      final inv = await InviteApi.claim(code, source: 'manual');
      if (!mounted) return;
      AppToast.show(context, '已绑定邀请人：${inv.nickname}');
      _boot();
    } on ApiException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message, tone: AppToastTone.error);
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '绑定失败，请稍后重试', tone: AppToastTone.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F8),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        title: const Text('邀请好友', style: TextStyle(fontSize: 16)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : _error.isNotEmpty
              ? _errorView()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                  children: [
                    _codeCard(),
                    const SizedBox(height: 10),
                    _statRow(),
                    const SizedBox(height: 10),
                    _ruleCard(),
                    if (_s?.inviter != null) ...[
                      const SizedBox(height: 10),
                      _inviterCard(_s!.inviter!),
                    ],
                    if (_s?.claimable == true) ...[
                      const SizedBox(height: 10),
                      _claimCard(),
                    ],
                    const SizedBox(height: 10),
                    _listCard(),
                    const SizedBox(height: 14),
                    _footNote(),
                  ],
                ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _error,
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          TextButton(onPressed: _boot, child: const Text('重试')),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 邀请码卡

  Widget _codeCard() {
    final s = _s;
    final hasCode = s?.hasCode == true;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.inviteSoft,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
        border: Border.all(color: AppColors.inviteLine),
      ),
      child: Column(
        children: [
          const Text(
            '我的邀请码',
            style: TextStyle(fontSize: 11.5, color: AppColors.inviteInk),
          ),
          const SizedBox(height: 4),
          Text(
            hasCode ? '${s!.code}' : '暂不可用',
            style: TextStyle(
              fontSize: hasCode ? 28 : 18,
              fontWeight: FontWeight.w700,
              letterSpacing: hasCode ? 2 : 0,
              color: AppColors.inviteInk,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hasCode ? '好友注册后自动成为你的邀请' : '账号暂未分配会员码，请联系客服',
            style: const TextStyle(fontSize: 11, color: AppColors.inviteInkSub),
          ),
          if (hasCode) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _inviteButton(
                    label: '复制邀请链接',
                    filled: true,
                    onTap: _copyLink,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _inviteButton(
                    label: _posting ? '生成中' : '邀请海报',
                    filled: false,
                    onTap: _posting ? null : _openPoster,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _inviteButton({
    required String label,
    required bool filled,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: filled ? AppColors.invite : Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: filled ? null : Border.all(color: AppColors.inviteLine),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: filled ? Colors.white : AppColors.inviteInk,
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 两个数字

  Widget _statRow() {
    final s = _s;
    return Row(
      children: [
        Expanded(child: _statCard('已邀请', '${s?.invitedTotal ?? 0}', '人')),
        const SizedBox(width: 10),
        Expanded(
          child: _statCard('累计获得', '${s?.earnedTotal ?? 0}',
              BrandConfig.pointsShort),
        ),
      ],
    );
  }

  Widget _statCard(String label, String value, String unit) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: AppColors.textTertiary),
          ),
          const SizedBox(height: 3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 3),
              Text(
                unit,
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 规则

  Widget _ruleCard() {
    final s = _s;
    final pts = s?.pointsPerInvite ?? 0;
    final limit = s?.dailyLimit ?? 0;
    final today = s?.todayCount ?? 0;

    // 分值与次数都来自服务端，运营在后台改完这里立刻变，客户端不写死。
    final String text;
    if (pts <= 0) {
      text = '邀请奖励暂未开启，邀请关系仍会记录';
    } else if (limit <= 0) {
      text = '每邀请 1 位新朋友注册 +$pts ${BrandConfig.pointsShort}，次数不限';
    } else {
      text = '每邀请 1 位新朋友注册 +$pts ${BrandConfig.pointsShort}，每日最多 $limit 次'
          '（今日 $today/$limit）';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline,
            size: 15,
            color: AppColors.invite,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 邀请人

  Widget _inviterCard(InviterCard inv) {
    final dead = inv.deleted;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Row(
        children: [
          AvatarImage(
            url: dead ? '' : inv.avatarUrl,
            size: 30,
            name: inv.nickname,
          ),
          const SizedBox(width: 10),
          const Text(
            '我的邀请人',
            style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              dead ? '该用户已注销' : inv.nickname,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: dead ? AppColors.textTertiary : AppColors.textPrimary,
              ),
            ),
          ),
          if (!dead && inv.memberCode > 0)
            Text(
              '会员码 ${inv.memberCode}',
              style: TextStyle(
                fontSize: 10.5,
                color: inv.isVanity ? AppColors.goldInk : AppColors.textTertiary,
                backgroundColor:
                    inv.isVanity ? AppColors.gold : Colors.transparent,
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 填写邀请码

  Widget _claimCard() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
        onTap: _claimDialog,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              const Icon(Icons.pin_outlined, size: 16, color: AppColors.invite),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '有邀请码？填写后绑定邀请人',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                ),
              ),
              const Text(
                '去填写',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.invite,
                ),
              ),
              const Icon(Icons.chevron_right, size: 16, color: AppColors.invite),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 已邀请

  Widget _listCard() {
    final s = _s;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '我邀请的人',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${s?.invitedTotal ?? 0}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textTertiary,
                ),
              ),
              const Spacer(),
              if ((s?.invitedToday ?? 0) > 0)
                Text(
                  '今日 +${s!.invitedToday}',
                  style: const TextStyle(fontSize: 11, color: AppColors.invite),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (_list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text(
                  _listLoaded ? '还没有邀请到朋友，把链接发给第一个吧' : '加载中…',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textTertiary,
                  ),
                ),
              ),
            )
          else
            for (final it in _list) _inviteeRow(it),
          if (_hasMore)
            Center(
              child: TextButton(
                onPressed: _loadingMore ? null : () => _loadList(),
                child: Text(
                  _loadingMore ? '加载中…' : '加载更多',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _inviteeRow(Invitee it) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          AvatarImage(url: it.avatarUrl, size: 28, name: it.nickname),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              it.nickname,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Text(
            it.joinedAt,
            style: const TextStyle(fontSize: 10.5, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _footNote() {
    return const Text(
      '邀请码就是你的会员码。若客服帮你更换了会员码，之前发出去的邀请链接会立即失效，'
      '已经建立的邀请关系不受影响。',
      style: TextStyle(
        fontSize: 10.5,
        height: 1.6,
        color: AppColors.textTertiary,
      ),
    );
  }
}
