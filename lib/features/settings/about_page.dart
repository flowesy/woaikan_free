import 'package:flutter/material.dart';

import '../../api_config.dart';
import '../../app/theme.dart';
import '../../core/app_update.dart';
import '../../widgets/update_dialog.dart';
import '../../widgets/update_dot.dart';
import '../../widgets/user_avatar.dart';
import '../auth/auth_store.dart';
import '../legal/legal_doc_page.dart';
import '../legal/legal_text.dart';
import 'settings_widgets.dart';

/// 关于我爱看 · 二级页。
///
/// 「检查更新」是手动触发路径：不节流、失败有提示。
/// 启动后的静默检查在 `app/app.dart`，两条路径共用同一个弹窗。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const AboutPage());

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _updateValue = '点击检查';

  /// 上次点了「稍后」的版本号。非空就一直显示「有新版本」。
  ///
  /// 值本身由 `AppUpdate.pending` 这个全局信号持有 —— 因为同一个红点
  /// 还要出现在「我的」齿轮和设置页，只有一处能写、多处能读才不会打架。
  String _pending = '';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _pending = AppUpdate.pending.value;
    AppUpdate.pending.addListener(_onPending);
  }

  @override
  void dispose() {
    AppUpdate.pending.removeListener(_onPending);
    super.dispose();
  }

  void _onPending() {
    if (mounted) setState(() => _pending = AppUpdate.pending.value);
  }

  Future<void> _forgetPending() async {
    await AppUpdate.clearPending();
    // clearPending 会同步改信号，_onPending 里已经 setState 过了。
  }

  Future<void> _check() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _updateValue = '检查中…';
    });
    try {
      final info = await AppUpdate.checkLatest();
      if (!mounted) return;
      if (info == null) {
        // 404：后台还没发过版，等同于「已是最新」，不打扰用户。
        setState(() => _updateValue = '已是最新');
        await _forgetPending();
        return;
      }
      await AppUpdate.markChecked();
      if (!AppUpdate.hasUpdate(info)) {
        setState(() => _updateValue = '已是最新');
        await _forgetPending();
        return;
      }
      // 查到新版本就落一笔标记：哪怕用户直接退出弹窗，
      // 这行也会一直写着「有新版本」，直到他真的装上新包。
      // 标记只写一处（信号 + 落盘），_pending 由监听器跟着变，不再手改。
      setState(() => _updateValue = '发现 v${info.versionName}');
      await AppUpdate.markPending(info.versionName);
      if (!mounted) return;
      await showUpdateDialog(context, info, forced: AppUpdate.isForced(info));
    } on UpdateException catch (e) {
      if (mounted) {
        setState(() => _updateValue = '检查失败');
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _updateValue = '检查失败');
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('检查更新失败，请稍后再试')));
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: '关于我爱看',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 16, 0, 24),
          child: Column(
            children: [
              // 已登录就显示自己的头像（和设置页账号卡同一个组件），
              // 未登录退回原来的品牌渐变「爱」字块 —— 关于页未登录也能进。
              () {
                final user = AuthStore.instance.user;
                if (user == null || user.avatarUrl.isEmpty) {
                  return Container(
                    width: 68,
                    height: 68,
                    decoration: const BoxDecoration(
                      gradient: AppColors.brandGradient,
                      borderRadius: BorderRadius.all(Radius.circular(18)),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      '爱',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }
                return ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: UserAvatar(
                    size: 68,
                    url: user.avatarUrl,
                    fallbackText: user.nickname.isEmpty
                        ? '爱'
                        : user.nickname.characters.first,
                    gradient: AppColors.brandGradient,
                    fontSize: 30,
                  ),
                );
              }(),
              const SizedBox(height: 12),
              const Text(
                '我爱看',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'v${ApiConfig.versionLabel}（${ApiConfig.versionCode}）',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textTertiary,
                ),
              ),
              const SizedBox(height: 6),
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
        SettingsCard(
          children: [
            SettingsRow(
              icon: Icons.system_update_alt,
              label: '检查更新',
              // 有待更新版本时，这一行本身就带状态，不用点进去才知道。
              value: _pending.isEmpty ? _updateValue : '有新版本 v$_pending',
              valueColor: _pending.isEmpty ? null : AppColors.primary,
              trailing: _pending.isEmpty ? null : const UpdateDot(),
              onTap: _checking ? null : _check,
            ),
            SettingsRow(
              icon: Icons.description_outlined,
              label: '服务协议',
              onTap: () => Navigator.of(context).push(
                LegalDocPage.route(kTermsDoc),
              ),
            ),
            SettingsRow(
              icon: Icons.privacy_tip_outlined,
              label: '隐私政策',
              onTap: () => Navigator.of(context).push(
                LegalDocPage.route(kPrivacyDoc),
              ),
            ),
            SettingsRow(
              // 盾牌带感叹号：这是「内容来源与风险说明」，不是又一份协议正文，
              // 用 article 图标会和服务协议长得一模一样。
              icon: Icons.gpp_maybe_outlined,
              label: '免责声明',
              onTap: () => Navigator.of(context).push(
                LegalDocPage.route(kDisclaimerDoc),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text(
            '社区 · 视频 · 应用 · 商城',
            style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
          ),
        ),
      ],
    );
  }
}
