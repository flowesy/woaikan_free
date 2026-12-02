import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../widgets/app_dialog.dart';
import '../auth/auth_models.dart';
import '../auth/auth_store.dart';
import 'settings_widgets.dart';

/// 注销账号 · 三级页。
///
/// 两个颗粒度放在同一页，是因为它们经常被混为一谈：
///
///  - **解绑单个登录方式**：只去掉一种登录途径，账号主体、会员码、
///    昵称全都还在，另一种方式照样能登进来。
///  - **注销整个账号**：服务端清空全部绑定并把 users.status 改成 deleted，
///    账号再也登不进来，数据保留但不可用。
///
/// 用词必须分开：解绑就叫解绑，注销只留给整个账号。两者后果差一个数量级。
class DeactivatePage extends StatefulWidget {
  const DeactivatePage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const DeactivatePage());

  @override
  State<DeactivatePage> createState() => _DeactivatePageState();
}

class _DeactivatePageState extends State<DeactivatePage> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // 与账号安全页同理：绑定明细只有 profile 返回，进页面补拉一次，
    // 否则「解绑」按钮会按上一步的旧状态渲染。
    AuthStore.instance.refreshProfile();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AuthStore.instance,
      builder: (context, _) {
        final user = AuthStore.instance.user;
        if (user == null) {
          // 注销成功后本地已被清空，这一帧直接退出到主框架
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              Navigator.of(context).popUntil((route) => route.isFirst);
            }
          });
          return const SizedBox.shrink();
        }
        return SettingsScaffold(
          title: '注销账号',
          children: [
            const SettingsNote(
              '解绑某一种方式只影响那一条登录途径，账号本身不受影响；'
              '注销整个账号会清空全部登录方式，之后再也无法登录，且不可恢复。',
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Text(
                '解绑单个登录方式',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
            SettingsCard(
              children: [
                _unbindRow(
                  user: user,
                  provider: 'phone',
                  label: '手机号',
                  icon: Icons.smartphone_outlined,
                ),
                _unbindRow(
                  user: user,
                  provider: 'email',
                  label: '邮箱',
                  icon: Icons.mail_outline,
                ),
                _unbindRow(user: user, provider: 'qq', label: 'QQ'),
              ],
            ),
            const SizedBox(height: 8),
            SettingsDangerButton(
              label: '注销整个账号',
              loading: _busy,
              onTap: _busy ? null : () => _confirmDeleteAccount(),
            ),
            const SizedBox(height: 12),
            const SettingsNote(
              '注销后账号无法登录，昵称、会员码、绑定关系都会失效；'
              '内容数据保留，不再对外展示。',
            ),
          ],
        );
      },
    );
  }

  /// 一行解绑项。
  ///
  /// 三种状态：
  ///  - 未绑定：灰字「未绑定」，点不动
  ///  - 已绑定且还剩多种：红字「解绑」，二次确认后调接口
  ///  - 已绑定且只剩这一种：灰字「至少保留一种」，点不动（服务端也会拦）
  Widget _unbindRow({
    required AppUser user,
    required String provider,
    required String label,
    IconData? icon,
  }) {
    final identity = user.identityOf(provider);
    if (identity == null) {
      return SettingsRow(
        label: label,
        icon: icon,
        value: '未绑定',
        onTap: null,
        chevron: false,
        labelColor: AppColors.textSecondary,
      );
    }

    final isLast = user.boundProviders.length <= 1;
    return SettingsRow(
      label: label,
      icon: icon,
      leading: provider == 'qq'
          ? Image.asset('assets/icons/qq.png', width: 24, height: 24)
          : null,
      value: identity.masked,
      chevron: false,
      onTap: null,
      labelColor: AppColors.textPrimary,
      trailing: isLast
          ? const Text(
              '至少保留一种',
              style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary),
            )
          : TextButton(
              onPressed: () => _confirmUnbind(label, provider),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(44, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                '解绑',
                style: TextStyle(fontSize: 13, color: AppColors.danger),
              ),
            ),
    );
  }

  Future<void> _confirmUnbind(String label, String provider) async {
    final ok = await showAppConfirm(
      context,
      title: '解绑$label',
      message: '解绑后不能用$label登录这个账号。如果这是最后一种登录方式，系统会拒绝解绑。',
      confirmText: '解绑',
      tone: DialogTone.warning,
      icon: Icons.link_off_rounded,
    );
    if (!ok || !mounted) return;

    try {
      await AuthStore.instance.unbind(provider);
      if (mounted) showSettingsTip(context, '$label已解绑');
    } on ApiException catch (e) {
      if (mounted) showSettingsTip(context, e.message);
    } catch (_) {
      if (mounted) showSettingsTip(context, '解绑失败，请重试');
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final ok = await showAppConfirm(
      context,
      title: '注销整个账号',
      message: '所有登录方式都会被解绑，账号将无法再登录，也无法恢复。',
      note: '此操作立即生效，无法撤销',
      confirmText: '确认注销',
      tone: DialogTone.danger,
      icon: Icons.error_outline_rounded,
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    try {
      await AuthStore.instance.deleteAccount();
      // 本地已清空，ListenableBuilder 会把人送回主框架
      if (mounted) showSettingsTip(context, '账号已注销');
    } on ApiException catch (e) {
      if (mounted) showSettingsTip(context, e.message);
    } catch (_) {
      if (mounted) showSettingsTip(context, '注销失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
