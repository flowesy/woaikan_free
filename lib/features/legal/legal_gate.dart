import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import 'legal_doc_page.dart';
import 'legal_models.dart';
import 'legal_store.dart';
import 'legal_text.dart';

/// 首次启动的协议闸门。
///
/// 挂在 `MaterialApp.builder` 上 —— 它在 `Navigator` **外面**，这是唯一
/// 能保证「返回键退不掉、deep link 绕不过」的位置。未同意时**不把 child
/// 放进树**，所以 `MainShell` 的 `initState` 根本不会执行：不是「先闪一帧
/// 首页再盖住」，而是首页压根没被创建。
///
/// 三条硬约束（见 docs/06-合规与安全/02-隐私政策.md 1.1）：
///  1. 居中卡片，不是底部抽屉（抽屉看着像能划走）
///  2. 不构建 Navigator 以下的任何东西
///  3. **未同意不联网**：启动检查与头像预热都由 `legalAccepted` 触发，
///     见 `lib/app/app.dart` 与 `lib/main.dart`
///
/// 一个已知差异：卡片上的系统返回键会退出 App（因为此时没有 route 可以
/// 拦）。这与「不同意并退出」是同一个结果，不构成绕过；全文页有自己的
/// 返回按钮，可以正常回到卡片。
class PrivacyGate extends StatefulWidget {
  const PrivacyGate({super.key, required this.child});

  final Widget child;

  /// 测试开关：widget / golden 测试里置 false 直接放行。
  /// 没有它，所有 golden 都会停在卡片上（与 ChatWs.enabled 同一套做法）。
  static bool enabled = true;

  @override
  State<PrivacyGate> createState() => _PrivacyGateState();
}

class _PrivacyGateState extends State<PrivacyGate> {
  bool _accepted = LegalStore.accepted;

  /// 非空表示正在看某一篇全文。用同层切换而不是 push 路由：
  /// 路由能被返回键 pop 掉，等于给了一个「没看完就退出流程」的口子。
  LegalDoc? _viewing;

  /// 「不同意」的二次确认。同样不能用 showDialog —— 本组件在 Navigator
  /// **外面**，这里 `Navigator.of` 找不到导航器，只能同层切换一张小卡。
  bool _confirmExit = false;

  late final TapGestureRecognizer _termsTap = TapGestureRecognizer()
    ..onTap = () => setState(() => _viewing = kTermsDoc);
  late final TapGestureRecognizer _privacyTap = TapGestureRecognizer()
    ..onTap = () => setState(() => _viewing = kPrivacyDoc);

  @override
  void dispose() {
    _termsTap.dispose();
    _privacyTap.dispose();
    super.dispose();
  }

  void _accept() {
    // 先放行界面，再落盘：用户点完就该看到首页，不该等一次磁盘写。
    // LegalStore.accept() 内部会同步置内存位，即使 await 没回来也已生效。
    setState(() {
      _accepted = true;
      _viewing = null;
    });
    unawaited(LegalStore.accept());
    legalAccepted.value = true;
  }

  void _decline() {
    // 不同意 = 退出 App。不提供「仅浏览」：浏览本身就会打接口，
    // IP、UA、请求路径都会进服务端日志，那也是一条「处理了个人信息
    // 但没有同意」的路径。卸载即撤回。
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    if (!PrivacyGate.enabled || _accepted) return widget.child;
    final doc = _viewing;
    return Scaffold(
      backgroundColor: const Color(0xFFF8F8F8),
      body: SafeArea(
        bottom: false,
        child: doc != null
            ? LegalDocView(
                doc: doc,
                onBack: () => setState(() => _viewing = null),
                onAgree: _accept,
              )
            : (_confirmExit ? _exitCard() : _card()),
      ),
    );
  }

  /// 协议卡。版式照 2026-11-23 的参考图重做（卡片、字号、段落、按钮形态），
  /// **文字全部用我们自己的口径**，不照抄别家的：
  ///   · 未成年写「14 周岁」，与 `docs/06-合规与安全/02-隐私政策.md` 第七节一致；
  ///   · 不提《未成年人个人信息保护规则》—— 我们没有这份文件；
  ///   · 不在这里罗列「收集设备信息、IP 地址」清单，那属于隐私政策正文。
  Widget _card() {
    final maxH = MediaQuery.sizeOf(context).height * 0.8;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 320, maxHeight: maxH),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 26, 24, 0),
                  child: Text(
                    '个人信息保护提示',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                // 正文超长时只滚这一段，按钮永远留在可见区。
                // Flexible 必须是这一层 Column 的直接子节点 —— 挂在内层 Column
                // 上会因为高度无界直接报 RenderFlex 错。
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('欢迎使用我爱看！', style: _bodyStyle),
                        const SizedBox(height: 10),
                        Text.rich(
                          TextSpan(
                            style: _bodyStyle,
                            children: [
                              const TextSpan(text: '我们将通过'),
                              TextSpan(
                                text: '《服务协议》',
                                style: _linkStyle,
                                recognizer: _termsTap,
                              ),
                              const TextSpan(text: '和'),
                              TextSpan(
                                text: '《隐私政策》',
                                style: _linkStyle,
                                recognizer: _privacyTap,
                              ),
                              const TextSpan(
                                text: '，帮助您了解我们提供的服务、'
                                    '我们如何处理个人信息，以及您享有的权利。',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '我们重视未成年人的个人信息保护。'
                          '若您未满 14 周岁，请在监护人陪同下阅读并同意上述协议。',
                          style: _bodyStyle,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '点击"同意"，表示您已知情并同意上述协议。',
                          style: _bodyStyle,
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 14),
                  child: Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: FilledButton(
                          onPressed: _accept,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(23),
                            ),
                          ),
                          child: const Text(
                            '同意并继续',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      TextButton(
                        onPressed: () => setState(() => _confirmExit = true),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textTertiary,
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        child: const Text('不同意', style: TextStyle(fontSize: 13)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 「不同意」的二次确认卡片。
  ///
  /// 加这一步是因为「不同意」离「同意」太近，误触就退出了；退出后再进来
  /// 还是这张卡，用户会以为 App 坏了。两个按钮里**「再想想」是主色**，
  /// 默认把人往「留下」引导。
  Widget _exitCard() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '确定退出吗？',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '不同意《服务协议》与《隐私政策》，将无法使用我爱看。',
                  textAlign: TextAlign.center,
                  style: _bodyStyle,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    onPressed: () => setState(() => _confirmExit = false),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(23),
                      ),
                    ),
                    child: const Text(
                      '再想想',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                TextButton(
                  onPressed: _decline,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textTertiary,
                    minimumSize: const Size(0, 40),
                  ),
                  child: const Text('仍要退出', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 正文样式：左对齐、13sp、行高 1.75。
  static const TextStyle _bodyStyle = TextStyle(
    fontSize: 13,
    height: 1.75,
    color: Color(0xFF4A4A4A),
  );

  /// 协议链接：品牌色 + 下划线。点开仍是**同层切换**，不是 push 路由。
  static const TextStyle _linkStyle = TextStyle(
    fontSize: 13,
    height: 1.75,
    color: AppColors.primary,
    fontWeight: FontWeight.w500,
    decoration: TextDecoration.underline,
    decorationColor: AppColors.primary,
  );
}
