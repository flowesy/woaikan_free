/// 离线提示：连不上服务端时的一张卡。
///
/// 口径（2026-11-21 定）：
///  - **只认「连不上服务端」**，不去区分用户手机有没有网。手机没网时这张卡
///    同样会弹，因为用户此刻确实什么也刷不出来，还不如告诉他出了什么事。
///  - 每次冷启动**最多弹一次**（[_shown] 是进程级静态量，杀掉进程才会复位）。
///    回前台的复检不会重复弹 —— 那张卡弹第二遍只会被当成骚扰。
///  - 判据是 `/health` 的**响应体**而不只是状态码：酒店、机场的强制门户
///    会返回 200 的登录页，只看状态码会把「被劫持」当成「服务正常」。
///  - 「进群找我们」只拼 [ApiConfig.offUrl]，真正的群链接由服务端 302 指过去，
///    换群不用发版；域名也仍然只有 api_config.dart 一处。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../api_config.dart';
import '../app/theme.dart';

class OfflinePrompt {
  OfflinePrompt._();

  /// 本次进程是否已经弹过。冷启动一次，之后回前台不再弹。
  static bool _shown = false;

  /// 关掉探测。
  ///
  /// Widget / golden 测试里没有网络，探活必然判成「连不上」，
  /// 那张卡会盖在所有截图上（2026-11-21 就是这么把 广场-商城 的基准打崩的）。
  /// 与 `ChatWs.enabled` 同一套做法：测试在 setUpAll 里置 false。
  static bool enabled = true;

  /// 并发探测合并：启动检查和回前台可能同时触发，两次探活没必要都发。
  static Future<bool>? _probing;

  @visibleForTesting
  static void resetForTest() {
    _shown = false;
    _probing = null;
  }

  /// 服务端是否连不上。true = 连不上（应该弹卡）。
  ///
  /// 3 秒超时：探测本身不能比业务请求还慢，否则用户看到的是一段没有反馈的空白。
  static Future<bool> unreachable({
    Duration timeout = const Duration(seconds: 3),
  }) {
    if (!enabled) return Future<bool>.value(false);
    return _probing ??= _probe(timeout).whenComplete(() => _probing = null);
  }

  static Future<bool> _probe(Duration timeout) async {
    try {
      final res = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/health'))
          .timeout(timeout);
      if (res.statusCode != 200) return true;
      // 强制门户会返回 200 的 HTML 登录页，必须看内容才算数。
      return !res.body.contains('"code":"OK"');
    } catch (_) {
      // 超时、DNS 失败、连接被拒、证书错误 —— 对用户来说都是「连不上」。
      return true;
    }
  }

  /// 需要时弹卡。重复调用安全（同一进程只弹一次）。
  ///
  /// [confirmed] 为 true 表示调用方已经探过活且确认连不上，这里不再重复探测
  /// ——否则离线时要白等两次 3 秒超时。
  static Future<void> showIfNeeded(
    BuildContext context, {
    bool confirmed = false,
  }) async {
    if (!enabled) return;
    if (_shown) return;
    if (!confirmed && !await unreachable()) return;
    if (_shown) return;
    _shown = true;
    if (!context.mounted) return;
    try {
      await showDialog<void>(
        context: context,
        // 点遮罩不关：这张卡只有两个出口，用户不会误触丢失信息。
        barrierDismissible: false,
        barrierColor: Colors.black.withValues(alpha: 0.5),
        builder: (_) => const OfflineDialog(),
      );
    } catch (_) {
      // 弹不出来就算了，别把异常冒到启动流程里
    }
  }
}

/// 「这次是我们的问题」——文案刻意不写「请检查您的网络」，
/// 把责任揽过来，出口直接给到人（群）。
class OfflineDialog extends StatefulWidget {
  const OfflineDialog({super.key});

  @override
  State<OfflineDialog> createState() => _OfflineDialogState();
}

class _OfflineDialogState extends State<OfflineDialog> {
  bool _opening = false;

  Future<void> _joinGroup() async {
    if (_opening) return;
    setState(() => _opening = true);
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse(ApiConfig.offUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _opening = false);
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('没能打开浏览器，请稍后再试')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 30),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (context, t, child) => Transform.scale(
            scale: 0.94 + 0.06 * t,
            child: Opacity(opacity: t, child: child),
          ),
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 320,
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1A000000),
                    blurRadius: 28,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.10),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.cloud_off_rounded,
                        size: 24,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Center(
                    child: Text(
                      '这次是我们的问题',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    '服务暂时连不上，不是你的操作有问题。我们已经在处理了。\n'
                    '有急事可以直接进群找我们，你的问题我们优先答。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 44,
                    child: FilledButton(
                      onPressed: _opening ? null : _joinGroup,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        _opening ? '正在打开…' : '进群找我们',
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textTertiary,
                      minimumSize: const Size.fromHeight(38),
                    ),
                    child: const Text(
                      '知道了',
                      style: TextStyle(fontSize: 13.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
