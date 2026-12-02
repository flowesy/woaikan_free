import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/app_toast.dart';
import '../message/chat_alert.dart';
import 'settings_widgets.dart';

/// 消息通知 · 二级页。
///
/// 2026-11-26 删掉了「评论 / 点赞 / 私信通知邮件」三个开关：
/// 它们没有 `prefKey`、也没有服务端字段，后端 `internal/usr/mailer.go`
/// 只发验证码邮件，根本不发通知邮件。留着等于骗用户点了会生效。
/// 站内提醒已经有「通知中心」，邮件这条通道整个不做。
///
/// 现在只剩四项，全部是真开关：
///   横幅 / 提示音 —— 落本地 `SharedPreferences`，`ChatAlert` 立刻生效
///   底栏红点      —— 落本地，底栏刷新时读（关掉只是不显示数字，不影响收消息）
///   试一下提醒    —— 排查工具，不是功能
class NotifyPage extends StatelessWidget {
  const NotifyPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const NotifyPage());

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: '消息通知',
      children: [
        SettingsCard(
          children: [
            SettingsSwitchRow(
              icon: Icons.picture_in_picture_alt_outlined,
              label: '悬浮窗消息横幅',
              initial: true,
              prefKey: ChatAlert.kPrefBanner,
              onChanged: (v) => ChatAlert.instance.applyPrefs(banner: v),
            ),
            SettingsSwitchRow(
              icon: Icons.volume_up_outlined,
              label: '私信提示音',
              initial: true,
              prefKey: ChatAlert.kPrefSound,
              onChanged: (v) => ChatAlert.instance.applyPrefs(sound: v),
            ),
            SettingsSwitchRow(
              icon: Icons.brightness_1_outlined,
              label: '底栏未读红点',
              initial: true,
              prefKey: ChatAlert.kPrefBadge,
              onChanged: (v) => ChatAlert.instance.applyPrefs(badge: v),
            ),
            // 「不弹」的时候先点这一行：能弹=代码没问题、问题在链路；
            // 不弹=代码问题。省掉「再找一台手机试一遍」那种排查。
            SettingsRow(
              icon: Icons.notifications_active_outlined,
              label: '试一下提醒',
              value: '立即弹一条',
              onTap: () {
                final ok = ChatAlert.instance.preview();
                if (!ok) {
                  AppToast.show(context, '横幅和提示音都关着，先在上面打开');
                }
              },
            ),
          ],
        ),
        SettingsCard(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Icon(
                    Icons.info_outline,
                    size: 15,
                    color: AppColors.textTertiary,
                  ),
                  SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '提醒只在前台有效：App 在后台或被系统清理时收不到。\n'
                      '关掉红点只是不显示数字，消息照常收，进消息页仍能看到未读。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.55,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
