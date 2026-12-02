import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api_config.dart';
import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/avatar_image.dart';
import '../message/chat_api.dart';
import '../message/chat_page.dart';
import 'support_api.dart';

/// 客服与反馈。
///
/// 三块内容按「多快能拿到答复」排序，不是按重要度：
///   1. 在线联系管理员 —— 直接开私信，最快；
///   2. 邮箱 —— 异步，只展示，长按可复制；
///   3. 加入群聊 —— 要跳出 App，放最后，不打断前两块。
///
/// 管理员列表为空或接口失败时**整块不画**，只留邮箱和群链接。
/// 留一个空标题下面没内容，比少一块更让人以为坏了。
class SupportPage extends StatefulWidget {
  const SupportPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const SupportPage());

  @override
  State<SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends State<SupportPage> {
  /// 写死的联系邮箱。需求方明确：只展示、不调起、不复制按钮。
  /// 用 SelectableText 渲染，长按能选中复制——那是系统自带能力，不算做功能。
  static const String _email = 'flowesy@qq.com';

  List<SupportAdmin> _admins = const [];
  bool _loading = true;

  /// 正在打开会话的管理员 id，0 表示空闲。防连点开出两个会话页。
  int _opening = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await SupportApi.admins();
      if (!mounted) return;
      setState(() {
        _admins = list;
        _loading = false;
      });
    } catch (_) {
      // 静默失败：拿不到管理员就只显示邮箱和群，不弹错。
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  /// 点管理员 → 开会话 → 进聊天页。
  ///
  /// 复用私信的 `ChatApi.open`（幂等，已有会话返回旧的），
  /// 所以这里不需要判断「以前聊过没有」。
  Future<void> _openChat(SupportAdmin a) async {
    if (_opening != 0) return;
    setState(() => _opening = a.id);
    try {
      final c = await ChatApi.open(a.id);
      if (!mounted) return;
      setState(() => _opening = 0);
      Navigator.of(context).push(ChatPage.route(c));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _opening = 0);
      AppToast.show(context, e.message, tone: AppToastTone.error);
    } catch (_) {
      if (!mounted) return;
      setState(() => _opening = 0);
      AppToast.show(context, '打开聊天失败，请重试', tone: AppToastTone.error);
    }
  }

  /// 加入群聊：`/off` 由 Nginx 302 到实际群链接，客户端只认这一个短链。
  Future<void> _openGroup() async {
    try {
      final ok = await launchUrl(
        Uri.parse(ApiConfig.offUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!ok && mounted) {
        AppToast.show(context, '没能打开浏览器，请稍后再试', tone: AppToastTone.error);
      }
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '没能打开浏览器，请稍后再试', tone: AppToastTone.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          color: AppColors.textPrimary,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          '客服与反馈',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
              children: [
                _buildIntro(),
                if (_admins.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildAdmins(),
                ],
                const SizedBox(height: 12),
                _buildEmail(),
                const SizedBox(height: 12),
                _buildGroup(),
              ],
            ),
    );
  }

  Widget _buildIntro() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(4, 2, 4, 0),
      child: Text(
        '遇到问题可以直接找我们。优先用在线联系，看到会尽快回。',
        style: TextStyle(
          fontSize: 12,
          height: 1.6,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildAdmins() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < _admins.length; i++) ...[
            if (i > 0)
              const Divider(height: 1, indent: 68, color: AppColors.divider),
            _buildAdminRow(_admins[i], i == 0),
          ],
        ],
      ),
    );
  }

  Widget _buildAdminRow(SupportAdmin a, bool primary) {
    final busy = _opening == a.id;
    return InkWell(
      onTap: _opening != 0 ? null : () => _openChat(a),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            // 2026-11-28 起：客服头像走 AvatarImage（按 URL 的 files/img/ 通道）。
            // 此前误用 UserAvatar——那是「我的头像」的全局单例视图，两位客服
            // 会互相覆盖成同一张脸，还会顶掉「我的页」的头像。见 M83。
            AvatarImage(size: 40, url: a.avatarUrl, name: a.nickname),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          a.nickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      // 第一个挂「客服」角标：将来有多个管理员时，
                      // 用户一眼知道先找谁，不用挨个问。
                      if (primary) ...[
                        const SizedBox(width: 6),
                        Container(
                          height: 16,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            color: AppColors.goldSoft,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.goldLine),
                          ),
                          child: const Center(
                            widthFactor: 1,
                            child: Text(
                              '客服',
                              style: TextStyle(
                                fontSize: 9.5,
                                height: 1.1,
                                fontWeight: FontWeight.w600,
                                color: AppColors.goldOnSoft,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    '点击直接发消息，通常 24 小时内回复',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: AppColors.textTertiary,
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmail() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '邮件',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 6),
          const SelectableText(
            _email,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            '长按可复制',
            style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _buildGroup() {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(AppSizes.cardRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.cardRadius),
        onTap: _openGroup,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              const Icon(
                Icons.groups_2_outlined,
                size: 20,
                color: AppColors.primary,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '加入群聊',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '在浏览器里打开，和其他用户一起交流',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.open_in_new,
                size: 16,
                color: AppColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
