/// App 启动公告弹窗。
///
/// 一条公告 = 一张卡：配图（或品牌渐变横幅）+ 标题 + 正文 + 主按钮 + 关闭。
/// 「今日不再弹出」是左下角一个复选框，默认**不勾** —— 默认勾上等于
/// 替用户做了「以后别告诉我」的决定，运营发一条重要通知就再也传不下去了。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../core/app_update.dart';
import '../core/notice.dart';
import 'update_dialog.dart';

/// 弹公告。[onDismissed] 在用户关掉之后回调，参数是「今天别再弹」。
Future<void> showNoticeDialog(BuildContext context, AppNotice notice) {
  return showDialog<void>(
    context: context,
    // 点遮罩不关：公告常常是「必须看一眼」的信息，误触关掉就再也看不到了。
    // 想关就点右上角的 ×，成本一样低，但不会手滑。
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.5),
    builder: (_) => NoticeDialog(notice: notice),
  );
}

class NoticeDialog extends StatefulWidget {
  const NoticeDialog({super.key, required this.notice});

  final AppNotice notice;

  @override
  State<NoticeDialog> createState() => _NoticeDialogState();
}

class _NoticeDialogState extends State<NoticeDialog> {
  /// 勾了「今日不再弹出」。默认不勾，理由见文件头。
  bool _muteToday = false;

  bool _closing = false;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // 正文最多占屏幕 46%：再高就把按钮挤出可视区，用户找不到「知道了」
    final maxBody = (mq.size.height * 0.46).clamp(120.0, 420.0);
    final n = widget.notice;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 30),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Transform.scale(
            // 0.94 → 1 除了「弹出来」的手感，还顺手消掉了首帧的硬切
            scale: 0.94 + 0.06 * t,
            child: Opacity(opacity: t, child: child),
          ),
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 320,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x2E000000),
                    blurRadius: 40,
                    offset: Offset(0, 16),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(n),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          n.title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            height: 1.35,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (n.content.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: maxBody),
                            child: SingleChildScrollView(
                              child: Text(
                                n.content,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  height: 1.65,
                                  color: Color(0xFF5B5F6B),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                    child: GestureDetector(
                      onTap: _onPrimary,
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: AppColors.brandGradient,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          n.buttonText.isEmpty ? '知道了' : n.buttonText,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _muteRow(),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 头部：有图用图，没图用品牌渐变。
  ///
  /// 有图时叠一层从上到下的白渐变，让图片底边和白色卡片自然过渡；
  /// 没有那层的话，一张深色配图会像被「切掉」一样生硬。
  Widget _header(AppNotice n) {
    if (!n.hasImage) {
      return Container(
        height: 96,
        decoration: const BoxDecoration(gradient: AppColors.brandGradient),
        alignment: Alignment.center,
        child: const Icon(
          Icons.campaign_rounded,
          size: 42,
          color: Colors.white,
        ),
      );
    }
    return SizedBox(
      height: 152,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.network(
            n.imageUrl,
            fit: BoxFit.cover,
            // 图挂了就退成渐变横幅，不留一块白板
            errorBuilder: (_, _, _) => Container(
              decoration: const BoxDecoration(gradient: AppColors.brandGradient),
              alignment: Alignment.center,
              child: const Icon(
                Icons.campaign_rounded,
                size: 42,
                color: Colors.white,
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0x00000000), Color(0xFFFFFFFF)],
                stops: [0, 0.68, 1],
              ),
            ),
          ),
          Positioned(top: 10, right: 10, child: _closeButton()),
        ],
      ),
    );
  }

  /// 关闭按钮：28 的半透明黑圆，压在图上任何一张图上都看得见。
  Widget _closeButton() {
    return GestureDetector(
      onTap: () => _dismiss(todayOnly: _muteToday),
      child: Container(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(
          color: Color(0x59000000),
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.close_rounded, size: 17, color: Colors.white),
      ),
    );
  }

  Widget _muteRow() {
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 20),
      child: Row(
        children: [
          // Checkbox 自带 48 的点击区，缩到 ~40 让整行不至于太高
          SizedBox(
            width: 40,
            height: 40,
            child: Checkbox(
              value: _muteToday,
              onChanged: (v) => setState(() => _muteToday = v ?? false),
              activeColor: AppColors.primary,
              side: const BorderSide(color: Color(0xFFC9C9CF), width: 1.4),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(width: 2),
          GestureDetector(
            onTap: () => setState(() => _muteToday = !_muteToday),
            child: const Text(
              '今日不再弹出',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onPrimary() async {
    final n = widget.notice;
    // 先把 Navigator 抓住：pop 之后自己这个 context 就不能再用了，
    // 而「去看看」要先关公告再弹更新框。
    final nav = Navigator.of(context);
    _dismiss(todayOnly: _muteToday);

    try {
      if (n.opensExternal) {
        await AppUpdate.openInBrowser(n.linkUrl);
        return;
      }
      if (!n.opensUpdate) return;
      // 复用关于页那条路径，不另写一套判断：拉不到就不弹，
      // 用户刚点完按钮，这时候再回一句「已是最新」也是多余的。
      final info = await AppUpdate.checkLatest();
      if (info == null || info.versionCode <= 0 || info.url.isEmpty) return;
      if (!AppUpdate.hasUpdate(info)) return;
      if (!nav.mounted) return;
      await showUpdateDialog(nav.context, info, forced: AppUpdate.isForced(info));
    } catch (_) {
      // 打开失败不提示：用户已经关掉公告，再弹一个错误框只会更困惑
    }
  }

  void _dismiss({required bool todayOnly}) {
    if (_closing) return;
    _closing = true;
    // 记账不 await：弹窗已经在关了，为一次 IO 拖慢关闭动画不划算。
    // 记不上最多下次再弹一次。
    unawaited(NoticeCenter.markSeen(widget.notice, todayOnly: todayOnly));
    Navigator.of(context).pop();
  }
}
