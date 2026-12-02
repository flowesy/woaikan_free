import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import '../../core/invite_pending.dart';
import '../../core/api_client.dart';
import '../../widgets/app_toast.dart';
import '../legal/legal_doc_page.dart';
import '../legal/legal_models.dart';
import '../legal/legal_text.dart';
import 'qq_auth.dart';
import 'auth_api.dart';
import 'auth_store.dart';

/// 登录 / 注册。
///
/// 主方式：邮箱 + 密码。注册时需要邮箱验证码。
/// 手机号与第三方登录保留入口，本期提示未开放（服务端对应 501）。
///
/// 这一版只改外观，不改流程：
/// 去掉了紫渐变、31px 双行大标语、「当前服务器」那类调试信息，
/// 把「登录 / 注册」的切换从顶部 tab 挪到底部一行文字链接。
/// 一屏只留一个视觉焦点——标题、表单、主按钮。
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  static Route<bool> route() =>
      MaterialPageRoute<bool>(builder: (_) => const LoginPage());

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _nicknameCtrl = TextEditingController();

  /// 邀请码（选填）。落地页会把码写进剪贴板，这里首帧读出来预填。
  final _inviteCtrl = TextEditingController();
  bool _inviteOpen = false;
  bool _invitePrefilled = false;

  /// 0 = 登录，1 = 注册
  int _mode = 0;
  bool _agreed = false;

  /// 用户没勾协议就点登录时，把协议行描红并抖一下。
  ///
  /// 只给一句 toast 是不够的：toast 在页面底部一闪而过，
  /// 而协议行在按钮下面，用户根本不会把两件事联系起来。
  bool _agreeWarn = false;
  int _agreeNudge = 0;
  Timer? _warnTimer;
  bool _loading = false;
  bool _sending = false;
  bool _obscure = true;
  int _countdown = 0;
  Timer? _timer;

  /// 协议链接的手势识别器。
  ///
  /// 用 recognizer 而不是 WidgetSpan：文本流里的对齐交给排版，
  /// WidgetSpan 要自己算 baseline，行高会跳。识别器由本 State 持有并释放。
  late final TapGestureRecognizer _termsTap = TapGestureRecognizer()
    ..onTap = () => _openLegal(kTermsDoc);
  late final TapGestureRecognizer _privacyTap = TapGestureRecognizer()
    ..onTap = () => _openLegal(kPrivacyDoc);

  /// 协议链接样式：紫色 + 下划线，肉眼能看出可点。
  ///
  /// 加下划线是刻意的：之前只是变紫，用户普遍以为那是在强调协议名，
  /// 不认为能点开。
  static const TextStyle _linkStyle = TextStyle(
    fontSize: 12,
    color: AppColors.primary,
    fontWeight: FontWeight.w500,
    decoration: TextDecoration.underline,
    decorationColor: AppColors.primary,
  );

  /// 打开协议正文（阅读模式，底部没有「同意」按钮 —— 这里是查看，不是同意流程）。
  void _openLegal(LegalDoc doc) {
    if (!mounted) return;
    Navigator.of(context).push(LegalDocPage.route(doc));
  }

  @override
  void initState() {
    super.initState();
    // 首帧时窗口往往还没拿到焦点，Android 10+ 这时读剪贴板会拿到 null。
    // 所以等首帧之后再读；回到前台也补一次（readClipboardCode 自己最多读两次）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_prefillInvite());
    });
    appForeground.addListener(_onForegroundForInvite);
  }

  void _onForegroundForInvite() {
    if (!appForeground.value) return;
    unawaited(_prefillInvite());
  }

  /// 落地页点「下载 App」时会把 `aikan:invite:10299` 写进剪贴板，
  /// 装完打开注册时读出来预填。读不到（用户拒绝/系统限制）也不要紧：
  /// 下面还留着「有邀请码？」的手动入口，两条路都能到。
  Future<void> _prefillInvite() async {
    if (!mounted || _invitePrefilled) return;
    // 再让出一小段时间给窗口焦点；两次失败后 readClipboardCode 会自己停下。
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    final code = await InvitePending.readClipboardCode();
    if (!mounted || code == null) return;
    setState(() {
      _inviteCtrl.text = code;
      _inviteOpen = true;
      _invitePrefilled = true;
    });
  }

  @override
  void dispose() {
    appForeground.removeListener(_onForegroundForInvite);
    _timer?.cancel();
    _warnTimer?.cancel();
    _termsTap.dispose();
    _privacyTap.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _codeCtrl.dispose();
    _nicknameCtrl.dispose();
    _inviteCtrl.dispose();
    super.dispose();
  }

  /// 浅色提示条。登录成功那种「欢迎」用 success，其余用 info。
  /// 错误文案本身已经说明问题，这里只负责让它别再是一块黑砖。
  void _toast(String msg, {AppToastTone tone = AppToastTone.info}) {
    if (!mounted) return;
    AppToast.show(context, msg, tone: tone);
  }

  /// 三个登录入口共用的协议闸。
  ///
  /// 之前只有邮箱登录校验过 `_agreed`，QQ 登录和「发送验证码」都能绕过去 ——
  /// QQ 那条等于没同意任何条款就完成了注册，发验证码那条在同意之前
  /// 就把邮箱交给了服务端。合规上两条都说不通，所以统一收在这里。
  ///
  /// 返回 false 表示已拦下，调用方直接 return，不要再往下走。
  bool _ensureAgreed() {
    if (_agreed) return true;

    _warnTimer?.cancel();
    setState(() {
      _agreeWarn = true;
      _agreeNudge++;
    });
    _warnTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _agreeWarn = false);
    });
    _toast('请先阅读并同意服务协议与隐私政策');
    return false;
  }

  Future<void> _sendCode() async {
    if (!_ensureAgreed()) return;
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _toast('请先填写正确的邮箱');
      return;
    }
    setState(() => _sending = true);
    try {
      final res = await AuthApi.sendCode(email, 'register');
      if (!mounted) return;
      // 不自动填任何东西：验证码必须用户从邮件里自己抄。
      // 服务端 DEV_MODE 由 .env 控制，正式环境为 false。
      _toast('验证码已发送，请查收邮件');
      _startCountdown(res.cooldown);
    } on ApiException catch (e) {
      _toast(e.message);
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
    if (!_ensureAgreed()) return;

    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      final email = _emailCtrl.text.trim();
      final password = _passwordCtrl.text;
      if (_mode == 0) {
        await AuthStore.instance.login(email, password);
      } else {
        await AuthStore.instance.register(
          email: email,
          password: password,
          code: _codeCtrl.text.trim(),
          nickname: _nicknameCtrl.text.trim(),
        );
      }
      // 有邀请码就顺手认领掉：注册走这条，登录也走这条（老用户会因
      // 「已绑定 / 超 24 小时」被服务端静默拒掉，不打扰他）。
      await InvitePending.claimOnLogin(manualCode: _inviteCtrl.text.trim());
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('操作失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _topBar(),
              const SizedBox(height: 26),
              _heading(),
              const SizedBox(height: 22),
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _emailField(),
                    const SizedBox(height: 12),
                    _passwordField(),
                    if (_mode == 1) ...[
                      const SizedBox(height: 12),
                      _codeRow(),
                      const SizedBox(height: 12),
                      _nicknameField(),
                      const SizedBox(height: 4),
                      _inviteField(),
                    ],
                  ],
                ),
              ),
              if (_mode == 0) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => _toast('找回密码功能待开发'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      '忘记密码？',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _submitButton(),
              const SizedBox(height: 14),
              _agreeRow(),
              const SizedBox(height: 26),
              _otherLoginDivider(),
              const SizedBox(height: 16),
              _thirdParty(),
              const SizedBox(height: 22),
              _switchMode(),
            ],
          ),
        ),
      ),
    );
  }

  /// 顶部只留返回箭头与应用名。
  ///
  /// 这里原本是"浮动白圆 + 应用名 + 紫标签"，三层叠在渐变上；
  /// 白底之后圆和标签都没有存在的必要了。
  Widget _topBar() {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new, size: 18),
          color: AppColors.textPrimary,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          tooltip: '返回',
        ),
        const SizedBox(width: 6),
        const Text(
          '我爱看',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  /// 标题 + 一行说明。说明文案保留：用户第一次进来得知道
  /// 「这里可以用邮箱，也可以用 QQ」。
  Widget _heading() {
    final isLogin = _mode == 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isLogin ? '欢迎回来' : '创建账号',
          style: const TextStyle(
            fontSize: 25,
            height: 1.2,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          isLogin ? '邮箱 + 密码登录，或直接用 QQ' : '邮箱注册，验证码会发到你的邮箱',
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  /// 输入框统一形态：填充底、无描边、聚焦时才出现紫色边。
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

  Widget _emailField() {
    return TextFormField(
      controller: _emailCtrl,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.next,
      style: const TextStyle(fontSize: 14.5),
      decoration: _decoration('请输入邮箱地址', Icons.mail_outline),
      validator: (v) {
        final s = (v ?? '').trim();
        if (s.isEmpty) return '请输入邮箱';
        if (!s.contains('@') || !s.contains('.')) return '邮箱格式不正确';
        return null;
      },
    );
  }

  Widget _passwordField() {
    return TextFormField(
      controller: _passwordCtrl,
      obscureText: _obscure,
      textInputAction: _mode == 0 ? TextInputAction.done : TextInputAction.next,
      style: const TextStyle(fontSize: 14.5),
      decoration: _decoration(
        _mode == 0 ? '请输入密码' : '设置密码（8-64 位，含字母和数字）',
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
        if (s.isEmpty) return '请输入密码';
        if (_mode == 1) {
          if (s.length < 8) return '密码至少 8 位';
          final hasLetter = RegExp(r'[A-Za-z]').hasMatch(s);
          final hasDigit = RegExp(r'[0-9]').hasMatch(s);
          if (!hasLetter || !hasDigit) return '密码需同时包含字母和数字';
        }
        return null;
      },
    );
  }

  Widget _codeRow() {
    final cooling = _countdown > 0;
    return Row(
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
              final s = (v ?? '').trim();
              if (s.length != 6) return '请输入 6 位验证码';
              return null;
            },
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 104,
          height: 54,
          child: OutlinedButton(
            onPressed: (cooling || _sending) ? null : _sendCode,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              foregroundColor: AppColors.primary,
              side: BorderSide(
                color: (cooling || _sending)
                    ? AppColors.primary.withValues(alpha: 0.30)
                    : AppColors.primary,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            // 样式写在 Text 上而不是 button.textStyle：后者是替换
            // DefaultTextStyle，会把字体族丢掉，中文可能渲染成方块。
            child: Text(
              _sending ? '发送中' : (cooling ? '${_countdown}s' : '获取验证码'),
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _nicknameField() {
    return TextFormField(
      controller: _nicknameCtrl,
      maxLength: 16,
      style: const TextStyle(fontSize: 14.5),
      decoration: _decoration(
        '昵称（选填）',
        Icons.person_outline,
      ).copyWith(counterText: ''),
    );
  }

  /// 邀请码：默认只显示一行小字「有邀请码？」，点开才出输入框。
  ///
  /// 不默认展开：注册页每多一个输入框就多一分放弃率。只有从分享链接来的
  /// 人（剪贴板里已带码）才会自动展开，那时他确实需要看到这一项。
  Widget _inviteField() {
    if (!_inviteOpen) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => setState(() => _inviteOpen = true),
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: const Text(
            '有邀请码？点这里填写',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _inviteCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(9),
          ],
          style: const TextStyle(fontSize: 14.5, letterSpacing: 1),
          decoration: _decoration('邀请码（选填）', Icons.card_giftcard),
        ),
        if (_invitePrefilled)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              '已从分享链接自动填入，可修改或清空',
              style: TextStyle(fontSize: 10.5, color: AppColors.textTertiary),
            ),
          ),
      ],
    );
  }

  Widget _submitButton() {
    return SizedBox(
      height: 52,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: _loading ? null : AppColors.brandGradient,
          color: _loading ? AppColors.textTertiary : null,
          borderRadius: BorderRadius.circular(26),
          boxShadow: _loading
              ? null
              : [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.28),
                    blurRadius: 16,
                    offset: const Offset(0, 7),
                  ),
                ],
        ),
        child: TextButton(
          onPressed: _loading ? null : _submit,
          child: _loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation(Colors.white),
                  ),
                )
              : Text(
                  _mode == 0 ? '登 录' : '注册并登录',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                  ),
                ),
        ),
      ),
    );
  }

  /// 协议勾选。自绘圆形选框——Material 的 Checkbox 在小尺寸下视觉太重。
  ///
  /// 没勾就点登录时：整行左右抖两下 + 描红 1.8 秒。
  /// 抖动用 `sin` 衰减，比固定位移更像「被推了一下」。
  Widget _agreeRow() {
    final row = GestureDetector(
      onTap: () => setState(() {
        _agreed = !_agreed;
        if (_agreed) _agreeWarn = false;
      }),
      behavior: HitTestBehavior.opaque,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _agreed ? AppColors.primary : Colors.transparent,
              border: Border.all(
                color: _agreeWarn
                    ? AppColors.danger
                    : (_agreed ? AppColors.primary : AppColors.textTertiary),
                width: 1.5,
              ),
            ),
            child: _agreed
                ? const Icon(Icons.check, size: 12, color: Colors.white)
                : null,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: '我已阅读并同意 ',
                style: TextStyle(
                  fontSize: 12,
                  color: _agreeWarn
                      ? AppColors.danger
                      : AppColors.textSecondary,
                ),
                children: [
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
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return TweenAnimationBuilder<double>(
      // key 一变就重新播一遍，用户连点两次也能各抖一次。
      key: ValueKey(_agreeNudge),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOut,
      builder: (context, t, child) {
        final dx = _agreeNudge == 0
            ? 0.0
            : 6 * (1 - t) * math.sin(t * math.pi * 5);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: row,
    );
  }

  /// QQ 登录。
  ///
  /// 四步顺序不能颠倒：
  ///   1. 检查是否装了 QQ（没装直接提示，不去拉授权）
  ///   2. 拉起 QQ 授权，拿 access_token + openid
  ///   3. 向服务端取一次性票据（5 分钟有效，所以放在授权之后）
  ///   4. 用票据换本系统令牌，服务端会自己向 QQ 复核 openid
  Future<void> _onQQLogin() async {
    if (_loading) return;
    // QQ 登录也是一条完整的注册路径（服务端首次遇到 openid 会直接建号），
    // 所以同样必须先同意协议。
    if (!_ensureAgreed()) return;
    setState(() => _loading = true);
    // 从拉起 QQ 到登录回填完成，全程静默全局弹窗。
    // 跳 QQ 会让 App 进后台，回来时启动检查会补查并弹公告；那个弹窗
    // 压在这张页面上，用户看到的就是「点了登录什么也没发生」。
    authInProgress.value++;
    try {
      if (!await QqAuth.isInstalled()) {
        if (mounted) _toast('未安装 QQ，请先安装');
        return;
      }

      final QqToken token = await QqAuth.login();

      final user = await AuthStore.instance.qqLogin(
        accessToken: token.accessToken,
        openid: token.openid,
      );

      // QQ 首登也是建号，邀请同样在这里认领（没有注册页，全靠这一步兜住）。
      await InvitePending.claimOnLogin();
      if (!mounted) return;
      _toast('登录成功，欢迎 ${user.nickname}', tone: AppToastTone.success);
      _popSelf();
    } on QqAuthException catch (e) {
      // 用户自己点了取消，不该再弹错误
      if (!e.isCancelled && mounted) _toast(e.message);
    } on ApiException catch (e) {
      if (mounted) _toast(e.message);
    } catch (_) {
      if (mounted) _toast('QQ 登录失败，请重试');
    } finally {
      authInProgress.value--;
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 只退登录页自己这一层。
  ///
  /// 直接 `Navigator.pop(true)` 会退掉**当前栈顶**——如果授权返回时有弹层
  /// 盖在上面（公告、更新、任何 dialog），被退掉的是那个弹层，登录页还留着，
  /// 调用方 await 的 `true` 永远收不到，表现就是「授权回来了却像没登录」。
  /// 先把上面盖着的一次性路由收掉，再退自己。
  void _popSelf() {
    final nav = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      nav.popUntil((r) => r == route);
    }
    nav.pop(true);
  }

  Widget _otherLoginDivider() {
    return Row(
      children: const [
        Expanded(child: Divider(color: AppColors.divider, height: 1)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            '其他方式登录',
            style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
          ),
        ),
        Expanded(child: Divider(color: AppColors.divider, height: 1)),
      ],
    );
  }

  /// 三个 46px 圆形入口。
  ///
  /// 白底上白圆会糊成一片，所以补一圈极淡描边；QQ 用真实企鹅图，
  /// Material 里没有能替代它的线条图标（气泡图标认不出是 QQ）。
  ///
  /// QQ 那个不画描边：图本身自带白圆，46 的图正好填满 46 的槽位，
  /// 再套一圈边框就成了"圆里套圆"，企鹅被挤小一圈。
  Widget _thirdParty() {
  Widget entry(
    Widget child,
    String label, {
    VoidCallback? onTap,
    bool bordered = true,
    bool bare = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(40),
      // bare 的图自带圆底和白边，再叠水波纹就会出现「重影」。
      splashFactory: bare ? NoSplash.splashFactory : null,
      onTap: onTap ?? () => _toast('$label登录暂未开放'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          bare
              // QQ 图本身自带白圆，直接铺满 46 的槽位，不再套一层容器。
              ? SizedBox(width: 46, height: 46, child: child)
              : Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: bordered
                  ? Border.all(color: AppColors.divider, width: 0.8)
                  : null,
            ),
            alignment: Alignment.center,
            child: child,
          ),
            const SizedBox(height: 7),
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        entry(
          Image.asset(
            'assets/icons/qq.png',
            width: 46,
            height: 46,
            fit: BoxFit.cover,
          ),
          'QQ',
          onTap: _onQQLogin,
          bare: true,
        ),
        const SizedBox(width: 40),
        entry(
          const Icon(Icons.smartphone, size: 24, color: AppColors.primary),
          '手机号',
        ),
        const SizedBox(width: 40),
        entry(
          const Icon(
            Icons.chat_bubble_outline,
            size: 23,
            color: AppColors.success,
          ),
          '微信',
        ),
      ],
    );
  }

  /// 底部切换。替代原来的顶部 tab：少一层视觉块，页面立刻干净。
  Widget _switchMode() {
    final isLogin = _mode == 0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          isLogin ? '还没有账号？' : '已经有账号？',
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        GestureDetector(
          onTap: () => setState(() => _mode = isLogin ? 1 : 0),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            child: Text(
              isLogin ? '立即注册' : '去登录',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.primary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
