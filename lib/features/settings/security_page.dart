import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/todo.dart';
import '../auth/qq_auth.dart';
import '../auth/auth_models.dart';
import '../auth/auth_store.dart';
import 'bind_email_page.dart';
import 'deactivate_page.dart';
import 'settings_widgets.dart';

/// 账号与安全 · 二级页。
///
/// 四行登录方式 + 修改密码 + 注销账号，全部一屏可见。
///
/// 一条刻意的规则：**已绑定的行点不动。**
/// 不是「点了弹提示」，而是 `onTap` 直接给 null，连箭头都不画——
/// 否则用户每次进来都要点一下试试，试完还是那句「暂不支持更换」。
/// 解绑统一收在「注销账号」页，那里一次能把整件事说清楚。
class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const SecurityPage());

  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> {
  @override
  void initState() {
    super.initState();
    // 绑定状态和脱敏明细只有 profile 接口返回。进页面补拉一次，覆盖两种
    // 过时情形：刚登录时资料还没回来、在别的设备上改过绑定。
    // 不 await：页面先用当前资料渲染，回来后再重建。
    AuthStore.instance.refreshProfile();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AuthStore.instance,
      builder: (context, _) {
        final user = AuthStore.instance.user;
        if (user == null) return const SizedBox.shrink();
        return SettingsScaffold(
          title: '账号与安全',
          children: [
            SettingsCard(
              children: [
                // 手机号还没做，明确写「暂未开放」，不给可点的假象
                const SettingsRow(
                  icon: Icons.smartphone_outlined,
                  label: '手机号',
                  value: '暂未开放',
                ),
                _providerRow(
                  context,
                  user: user,
                  provider: 'email',
                  label: '邮箱',
                  icon: Icons.mail_outline,
                  onBind: () =>
                      Navigator.of(context).push(BindEmailPage.route()),
                ),
                _providerRow(
                  context,
                  user: user,
                  provider: 'qq',
                  label: 'QQ',
                  onBind: () => _bindQQ(context),
                ),
                const SettingsRow(
                  icon: Icons.chat_bubble_outline,
                  label: '微信',
                  value: '暂未开放',
                ),
              ],
            ),
            SettingsCard(
              children: [
                SettingsRow(
                  icon: Icons.password,
                  label: '修改密码',
                  onTap: () => showTodo(context, '修改密码'),
                ),
              ],
            ),
            SettingsCard(
              children: [
                SettingsRow(
                  icon: Icons.delete_outline,
                  label: '注销账号',
                  labelColor: AppColors.danger,
                  onTap: () =>
                      Navigator.of(context).push(DeactivatePage.route()),
                ),
              ],
            ),
            const SettingsNote('注销账号可以只解绑某一种登录方式，也可以把整个账号注销掉。'),
          ],
        );
      },
    );
  }

  /// 一种登录方式的行：未绑定可点去绑，已绑定显示「已绑定」且整行禁用。
  Widget _providerRow(
    BuildContext context, {
    required AppUser user,
    required String provider,
    required String label,
    IconData? icon,
    required VoidCallback onBind,
  }) {
    final bound = user.hasProvider(provider);
    return SettingsRow(
      label: label,
      icon: icon,
      leading: provider == 'qq'
          ? Image.asset('assets/icons/qq.png', width: 24, height: 24)
          : null,
      value: bound ? '已绑定' : '未绑定',
      // 已绑定 = 不可点：onTap 给 null，箭头也跟着消失
      onTap: bound ? null : onBind,
      labelColor: AppColors.textPrimary,
    );
  }

  /// QQ 绑定。四步顺序不能颠倒：查安装 → 授权 → 取票 → 换绑定。
  Future<void> _bindQQ(BuildContext context) async {
    try {
      if (!await QqAuth.isInstalled()) {
        if (context.mounted) showSettingsTip(context, '未安装 QQ，请先安装');
        return;
      }
      final token = await QqAuth.login();
      await AuthStore.instance.qqBind(
        accessToken: token.accessToken,
        openid: token.openid,
      );
      if (context.mounted) showSettingsTip(context, 'QQ 绑定成功');
    } on QqAuthException catch (e) {
      // 用户自己取消授权，不弹错误
      if (!e.isCancelled && context.mounted) {
        showSettingsTip(context, e.message);
      }
    } on ApiException catch (e) {
      if (context.mounted) showSettingsTip(context, e.message);
    } catch (_) {
      if (context.mounted) showSettingsTip(context, '绑定失败，请重试');
    }
  }
}
