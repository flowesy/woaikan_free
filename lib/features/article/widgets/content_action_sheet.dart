import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme.dart';

/// 内容操作（修改 / 删除）。
///
/// 2026-11-27 从 `PopupMenuButton` 换成底部面板，三个原因：
///  1. 默认菜单是 Material 那套（白卡片 + 系统阴影 + 48dp 行高），
///     和项目里自定义的 AppDialog / AppSheet 完全不是一套语言；
///  2. 视频页是全屏沉浸黑底，弹出纯白菜单像贴了一张纸；
///     深色变体（[dark]）就是为了不再闪那一块白；
///  3. 两项操作权重差得很远（删除不可逆），原来只靠一个字色区分。
enum ContentAction { edit, delete }

/// 弹出内容操作面板。返回 null 表示用户取消（点了遮罩或「取消」）。
///
/// [canEdit] 为 false 时只显示「删除」：审核中（pending）的稿子不给改，
/// 否则管理员正在看的稿子和最终通过的不是同一份。
Future<ContentAction?> showContentActionSheet(
  BuildContext context, {
  required bool canEdit,
  bool dark = false,
}) {
  // 打开的一瞬给一次轻震：面板从底部滑上来，手指此时已经离开按钮了。
  HapticFeedback.selectionClick();
  return showModalBottomSheet<ContentAction>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    // 深色页面上遮罩要更重一点，否则视频画面透出来像没弹层。
    barrierColor: dark ? Colors.black.withValues(alpha: 0.62) : Colors.black45,
    builder: (_) => _ContentActionSheet(canEdit: canEdit, dark: dark),
  );
}

class _ContentActionSheet extends StatelessWidget {
  const _ContentActionSheet({required this.canEdit, required this.dark});

  final bool canEdit;
  final bool dark;

  // 浅色
  static const _lightBg = Colors.white;
  static const _lightTitle = AppColors.textPrimary;
  static const _lightSub = AppColors.textSecondary;
  static const _lightDivider = AppColors.divider;
  static const _lightCancelBg = Color(0xFFF7F7F8);
  static const _lightEditBox = Color(0xFFF1ECFE);
  static const _lightDeleteBox = Color(0xFFFEECEF);

  // 深色（视频页）
  static const _darkBg = Color(0xFF1C1C1E);
  static const _darkTitle = Colors.white;
  static const _darkSub = Color(0x80FFFFFF);
  static const _darkDivider = Color(0x1AFFFFFF);
  static const _darkCancelBg = Color(0x0FFFFFFF);
  static const _darkEditIcon = Color(0xFFB79BFF);
  static const _darkDeleteIcon = Color(0xFFFF6B7F);
  static const _darkEditBox = Color(0x388A5AF6);
  static const _darkDeleteBox = Color(0x33F6425A);

  Color get _bg => dark ? _darkBg : _lightBg;
  Color get _title => dark ? _darkTitle : _lightTitle;
  Color get _sub => dark ? _darkSub : _lightSub;
  Color get _divider => dark ? _darkDivider : _lightDivider;
  Color get _cancelBg => dark ? _darkCancelBg : _lightCancelBg;
  Color get _cancelText => dark ? const Color(0x8CFFFFFF) : _lightSub;
  Color get _handle => dark ? const Color(0x38FFFFFF) : AppColors.divider;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.vertical(
      top: Radius.circular(AppSizes.sheetRadius),
    );
    return Container(
      decoration: BoxDecoration(color: _bg, borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 9, bottom: 5),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: _handle,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            if (canEdit)
              _row(
                icon: Icons.edit_outlined,
                iconColor: dark ? _darkEditIcon : AppColors.primary,
                boxColor: dark ? _darkEditBox : _lightEditBox,
                label: '修改',
                labelColor: _title,
                // 视频帖只能改标题与文案，副标题跟着变，
                // 免得用户点进去才发现没有图片可改。
                subtitle: '改标题、正文和图片',
                onTap: () => Navigator.of(context).pop(ContentAction.edit),
              ),
            if (canEdit)
              Padding(
                padding: const EdgeInsets.only(left: 70),
                child: Container(height: 1, color: _divider),
              ),
            _row(
              icon: Icons.delete_outline_rounded,
              iconColor: dark ? _darkDeleteIcon : AppColors.danger,
              boxColor: dark ? _darkDeleteBox : _lightDeleteBox,
              label: '删除',
              labelColor: dark ? _darkDeleteIcon : AppColors.danger,
              subtitle: '其他人看不到，需二次确认',
              onTap: () => Navigator.of(context).pop(ContentAction.delete),
            ),
            Container(height: 8, color: _cancelBg),
            InkWell(
              onTap: () => Navigator.of(context).pop(),
              child: SizedBox(
                height: 48,
                child: Center(
                  child: Text(
                    '取消',
                    style: TextStyle(fontSize: 15, color: _cancelText),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row({
    required IconData icon,
    required Color iconColor,
    required Color boxColor,
    required String label,
    required Color labelColor,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 9, 18, 9),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: boxColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 19, color: iconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(fontSize: 15, color: labelColor),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11.5, color: _sub),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
