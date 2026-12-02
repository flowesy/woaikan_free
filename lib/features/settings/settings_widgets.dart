import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';

// 设置模块的共享外观。
//
// 视觉基线来自 `示例素材UI` 里的「设置抽屉第三版」：
// 纯白页面 + 浅灰卡片（#F7F7F8）分块、近黑线性图标、单行 52 高、圆角 14。
//
// 为什么单独抽一个文件：设置页有 7 个平级页面，如果每页各自写一遍
// 顶栏和卡片，改一次圆角要改 7 处，迟早改漏。

/// 设置模块所有页面的统一外壳。
///
/// 不用 AppBar：参考图是「大字标题 + 内容」的结构，AppBar 会把
/// 标题压成 17px 并加一条分割线，白底上看着像多了一条缝。
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.settingsPage,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                    color: AppColors.textPrimary,
                    tooltip: '返回',
                  ),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一张浅灰卡片。卡片内不画分隔线，靠行高与留白分行。
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.children,
    this.margin = const EdgeInsets.only(bottom: 12),
    this.padding = const EdgeInsets.symmetric(horizontal: 4),
  });

  final List<Widget> children;
  final EdgeInsets margin;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.settingsCard,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// 标准行：图标 + 文字 +（右侧状态）+（箭头）。
///
/// 三点约定：
///  - `onTap == null` 时**不画箭头**。已绑定的登录方式就是这样——
///    没有箭头，用户才不会反复去点。
///  - `trailing` 传了就显示在状态字后面，用于「解绑」这种红色小按钮。
///  - `valueMuted` 是「已绑定 / 未绑定」这类状态字，统一走次级灰。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.label,
    this.icon,
    this.leading,
    this.value,
    this.trailing,
    this.onTap,
    this.chevron = true,
    this.labelColor,
    this.valueColor,
    this.height = 52,
  });

  final String label;
  final IconData? icon;

  /// 自定义左图标。QQ 用真实企鹅图，Material 里没有能替代的线条图标。
  /// 传了它就不再画 [icon]。
  final Widget? leading;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final Color? labelColor;

  /// 右侧文字的强调色。默认灰，「有新版本」这类状态用品牌紫。
  final Color? valueColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 12),
                ] else if (icon != null) ...[
                  Icon(
                    icon,
                    size: 20,
                    color: enabled
                        ? AppColors.iconStrong
                        : AppColors.textTertiary,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      color:
                          labelColor ??
                          (enabled
                              ? AppColors.textPrimary
                              : AppColors.textSecondary),
                    ),
                  ),
                ),
                if (value != null)
                  Text(
                    value!,
                    style: TextStyle(
                      fontSize: 13,
                      color: valueColor ?? AppColors.textTertiary,
                    ),
                  ),
                if (trailing != null) ...[const SizedBox(width: 6), trailing!],
                if (chevron && enabled) ...[
                  const SizedBox(width: 2),
                  const Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: Color(0xFFC4C4C4),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 开关行。设置项当前只存本地，杀进程回默认——本期没进用户模型。
class SettingsSwitchRow extends StatefulWidget {
  const SettingsSwitchRow({
    super.key,
    required this.label,
    this.icon,
    this.initial = false,
    this.prefKey,
    this.onChanged,
  });

  final String label;
  final IconData? icon;

  /// 没有 [prefKey] 时的初始值；有 [prefKey] 时只在读不到本地值时兜底。
  final bool initial;

  /// 给了这个键就**落本地**，并且成为唯一事实来源。
  ///
  /// 2026-11-21 加：之前这个开关只是 `setState` 改一下自己，退出页面就复位，
  /// 等于假的。私信的「横幅 / 提示音」两个开关要求真的能关掉提醒。
  final String? prefKey;

  /// 变化回调。用于让运行中的服务（如 ChatAlert）立刻生效，不必等重启。
  final ValueChanged<bool>? onChanged;

  @override
  State<SettingsSwitchRow> createState() => _SettingsSwitchRowState();
}

class _SettingsSwitchRowState extends State<SettingsSwitchRow> {
  late bool _on = widget.initial;

  @override
  void initState() {
    super.initState();
    if (widget.prefKey != null) _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getBool(widget.prefKey!);
      if (!mounted || v == null) return;
      setState(() => _on = v);
      widget.onChanged?.call(v);
    } catch (_) {
      // 读不到就保持默认值
    }
  }

  Future<void> _set(bool v) async {
    setState(() => _on = v);
    widget.onChanged?.call(v);
    if (widget.prefKey == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(widget.prefKey!, v);
    } catch (_) {
      // 存不下去也不回滚：用户当下看到的反馈比持久化更重要
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      label: widget.label,
      icon: widget.icon,
      chevron: false,
      onTap: () => _set(!_on),
      trailing: Switch(
        value: _on,
        onChanged: _set,
        activeThumbColor: Colors.white,
        activeTrackColor: AppColors.primary,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

/// 说明段落。放在卡片外面，灰字，不占卡片。
class SettingsNote extends StatelessWidget {
  const SettingsNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 14),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12.5,
          height: 1.6,
          color: AppColors.textTertiary,
        ),
      ),
    );
  }
}

/// 设置模块统一的提示。用 SnackBar 而不是弹窗：
/// 绑定成功、解绑成功这类结果不需要用户点确认。
void showSettingsTip(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 1800),
      ),
    );
}

/// 灰底红字按钮（退出登录用）。
///
/// 底色必须跟卡片一致（#F7F7F8）：页面是纯白，白底白按钮等于只剩一行红字，
/// 看着像散落在页面上的文本，而不是一个能点的东西。
class SettingsTextButton extends StatelessWidget {
  const SettingsTextButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color = AppColors.danger,
  });

  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.settingsCard,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 52,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 红底白字的主按钮（注销整个账号用）。放在页面最后，与普通操作彻底分开。
class SettingsDangerButton extends StatelessWidget {
  const SettingsDangerButton({
    super.key,
    required this.label,
    required this.onTap,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null || loading;
    return Material(
      color: disabled ? const Color(0xFFF3C3C9) : AppColors.danger,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: disabled ? null : onTap,
        child: SizedBox(
          height: 50,
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  )
                : Text(
                    label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
