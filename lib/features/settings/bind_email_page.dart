import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../auth/auth_api.dart';
import '../auth/auth_store.dart';
import 'settings_widgets.dart';

/// 绑定邮箱。
///
/// QQ 注册的账号本来没有密码，这里一次性收三样东西：
/// 邮箱 + 验证码 + 密码。缺一不可——
///  - 没有验证码，等于让用户随手填一个别人的邮箱
///  - 没有密码，邮箱这条路根本登录不了（邮箱登录是密码制）
///
/// 提交成功后服务端会把这条邮箱写进 user_identities，
/// 下次 profile 回来就是「已绑定」。
class BindEmailPage extends StatefulWidget {
  const BindEmailPage({super.key});

  static Route<bool> route() =>
      MaterialPageRoute<bool>(builder: (_) => const BindEmailPage());

  @override
  State<BindEmailPage> createState() => _BindEmailPageState();
}

class _BindEmailPageState extends State<BindEmailPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _sending = false;
  bool _submitting = false;
  bool _obscure = true;
  int _countdown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _tip(String msg) {
    if (!mounted) return;
    showSettingsTip(context, msg);
  }

  Future<void> _sendCode() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _tip('请先填写正确的邮箱');
      return;
    }
    setState(() => _sending = true);
    try {
      final res = await AuthApi.sendCode(email, 'bind');
      if (!mounted) return;
      _tip('验证码已发送，请查收邮件');
      _startCountdown(res.cooldown);
    } on ApiException catch (e) {
      _tip(e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _startCountdown(int seconds) {
    _timer?.cancel();
    setState(() => _countdown = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_countdown <= 1) {
        t.cancel();
        setState(() => _countdown = 0);
      } else {
        setState(() => _countdown--);
      }
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      await AuthStore.instance.bindEmail(
        email: _emailCtrl.text.trim(),
        password: _passwordCtrl.text,
        code: _codeCtrl.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      _tip('邮箱绑定成功');
    } on ApiException catch (e) {
      _tip(e.message);
    } catch (_) {
      _tip('绑定失败，请重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 输入框形态与登录页一致：填充底、无描边、聚焦才出紫边。
  InputDecoration _decoration(String hint, IconData icon, {Widget? suffix}) {
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: color == Colors.transparent
          ? BorderSide.none
          : BorderSide(color: color, width: width),
    );

    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 13.5, color: AppColors.textTertiary),
      filled: true,
      fillColor: const Color(0xFFF5F5F7),
      prefixIcon: Icon(icon, size: 20, color: AppColors.textTertiary),
      suffixIcon: suffix,
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      border: border(Colors.transparent, 0),
      enabledBorder: border(Colors.transparent, 0),
      focusedBorder: border(AppColors.primary, 1.4),
      errorBorder: border(AppColors.danger, 1.2),
      focusedErrorBorder: border(AppColors.danger, 1.4),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: '绑定邮箱',
      children: [
        const SettingsNote(
          '绑定后可以用「邮箱 + 密码」登录，也能作为找回账号的依据。'
          '邮箱需要先收一次验证码，证明它确实是你的。',
        ),
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                style: const TextStyle(fontSize: 14.5),
                decoration: _decoration('邮箱地址', Icons.mail_outline),
                validator: (v) {
                  final s = (v ?? '').trim();
                  if (s.isEmpty) return '请输入邮箱';
                  if (!s.contains('@') || !s.contains('.')) return '邮箱格式不正确';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _codeCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: const TextStyle(fontSize: 14.5),
                      decoration: _decoration(
                        '6 位验证码',
                        Icons.grid_3x3,
                      ).copyWith(counterText: ''),
                      validator: (v) {
                        if ((v ?? '').trim().length != 6) return '请输入 6 位验证码';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 104,
                    height: 54,
                    child: OutlinedButton(
                      onPressed: (_countdown > 0 || _sending)
                          ? null
                          : _sendCode,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        foregroundColor: AppColors.primary,
                        side: BorderSide(
                          color: (_countdown > 0 || _sending)
                              ? AppColors.primary.withValues(alpha: 0.30)
                              : AppColors.primary,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      // 样式写在 Text 上而不是 button 的 textStyle 上：
                      // textStyle 是「替换」DefaultTextStyle，会把字体族一起丢掉，
                      // 中文在部分环境下会渲染成方块；Text.style 是「合并」，字体族保得住。
                      child: Text(
                        _sending
                            ? '发送中'
                            : (_countdown > 0 ? '${_countdown}s' : '获取验证码'),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _passwordCtrl,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                style: const TextStyle(fontSize: 14.5),
                decoration: _decoration(
                  '设置登录密码（8-64 位）',
                  Icons.lock_outline,
                  suffix: IconButton(
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 19,
                      color: AppColors.textTertiary,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: (v) {
                  final s = v ?? '';
                  if (s.isEmpty) return '请设置登录密码';
                  if (s.length < 8) return '密码至少 8 位';
                  final hasLetter = RegExp(r'[A-Za-z]').hasMatch(s);
                  final hasDigit = RegExp(r'[0-9]').hasMatch(s);
                  if (!hasLetter || !hasDigit) return '密码需同时包含字母和数字';
                  return null;
                },
              ),
              const SizedBox(height: 22),
              SizedBox(
                height: 52,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: _submitting ? null : AppColors.brandGradient,
                    color: _submitting ? AppColors.textTertiary : null,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: TextButton(
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation(Colors.white),
                            ),
                          )
                        : const Text(
                            '确认绑定',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
