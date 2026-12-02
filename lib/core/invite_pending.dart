import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/invite/invite_api.dart';
import 'api_client.dart';

/// 落地页写进剪贴板的邀请码前缀。
///
/// 带前缀而不是直接放一个数字：用户剪贴板里本来就有电话号码、验证码、
/// 一串数字的可能，只凭「是数字」就当成邀请码去认领，会莫名其妙绑定错人。
const String kInviteClipboardPrefix = 'aikan:invite:';

/// 待认领的邀请码与登录后的自动认领。
///
/// 为什么放在 `core/`：`features/auth` 与 `features/invite` 都要用它，
/// 放任何一边都会让另一个板块反向依赖。它不画界面，符合 core 的定位。
///
/// 为什么不在注册接口里带码：直装的 APK 没有安装来源，链接只能把码交给
/// 浏览器/剪贴板。归因统一在「登录成功之后」由一个接口完成，
/// 邮箱注册、QQ 首登两条路径才不会各写一套。
///
/// 剪贴板的读取纪律（2026-11-26 定）：
///   · 每次进程启动最多读 2 次：首帧后一次，失败后允许登录成功时再补一次；
///   · 不用定时器、不在 build 里读、不在每次回前台循环读；
///   · Android 12+ 每次读取都会弹系统提示，所以次数必须可控。
class InvitePending {
  InvitePending._();

  static const _keyCode = 'invite.pending.code';
  static const _keySource = 'invite.pending.source';

  /// 已经提示过绑定的码。只用于「别同一个码反复弹」，不参与归因。
  static const _keyPrompted = 'invite.prompted.code';

  /// 单次进程启动内允许的剪贴板读取次数。
  static const int _maxClipboardAttempts = 2;

  static int _clipboardAttempts = 0;
  static bool _readingClipboard = false;
  static String? _clipboardCode;

  /// 测试用：重置「本次启动已读几次」的计数。
  ///
  /// 生产环境不调；跨用例复用静态状态会互相污染。
  @visibleForTesting
  static void debugResetClipboardGuard() {
    _clipboardAttempts = 0;
    _readingClipboard = false;
    _clipboardCode = null;
  }

  /// 深链（`aikan://invite/{code}` 或 `/i/{code}`）刚收到的码。
  ///
  /// MainShell 监听它，在已登录时弹「绑定到当前账号？」确认条。
  /// 不直接在这里认领：深链可能来自别人转发的链接，静默绑定是错的。
  static final ValueNotifier<String?> incomingLink = ValueNotifier<String?>(null);

  /// 记下「待认领」的码。落地页跳转前、或用户手动填的时候调。
  static Future<void> remember(String code, {String source = 'manual'}) async {
    final c = code.trim();
    if (c.isEmpty) return;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_keyCode, c);
    await sp.setString(_keySource, source);
  }

  /// 深链到达：先落盘，再通知界面。
  static Future<void> receiveLink(String code) async {
    final c = code.trim();
    if (!RegExp(r'^\d{1,9}$').hasMatch(c)) return;
    await remember(c, source: 'link');
    incomingLink.value = c;
  }

  /// 读待认领的码，不清除。返回 null 表示没有。
  static Future<({String code, String source})?> peek() async {
    final sp = await SharedPreferences.getInstance();
    final code = sp.getString(_keyCode);
    if (code == null || code.isEmpty) return null;
    return (code: code, source: sp.getString(_keySource) ?? 'manual');
  }

  static Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_keyCode);
    await sp.remove(_keySource);
  }

  /// 上一个已经提示过绑定的码，用于去重。
  static Future<String?> lastPromptedCode() async {
    final sp = await SharedPreferences.getInstance();
    return sp.getString(_keyPrompted);
  }

  static Future<void> markPrompted(String code) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_keyPrompted, code.trim());
  }

  /// 从剪贴板里认出邀请码。认不出返回 null（不报错）。
  ///
  /// 读到就缓存，后续调用直接返回同一个码，不再触发系统提示。
  /// 第一次可能因为「窗口还没拿到焦点」返回 null，调用方可以再试一次；
  /// 第二次仍失败就放弃，本次启动不再读。
  static Future<String?> readClipboardCode() async {
    final cached = _clipboardCode;
    if (cached != null) return cached;
    if (_readingClipboard) return null;
    if (_clipboardAttempts >= _maxClipboardAttempts) return null;

    _readingClipboard = true;
    _clipboardAttempts++;
    try {
      final d = await Clipboard.getData(Clipboard.kTextPlain);
      final t = (d?.text ?? '').trim();
      if (!t.startsWith(kInviteClipboardPrefix)) return null;
      final code = t.substring(kInviteClipboardPrefix.length).trim();
      if (!RegExp(r'^\d{1,9}$').hasMatch(code)) return null;
      _clipboardCode = code;
      return code;
    } catch (_) {
      // 剪贴板不可用（部分机型/权限）就当没有，不影响注册。
      return null;
    } finally {
      _readingClipboard = false;
    }
  }

  /// 登录或注册成功后调用：有码就认领，返回邀请人；没有或失败返回 null。
  ///
  /// 失败也**不弹错**：用户主动填码时走的是页面上的按钮，那里才需要提示；
  /// 这里是「顺带认领」，弹个红条只会让人莫名其妙。
  ///
  /// [clipboardCode] 由调用方预先读好时传入，避免同一次登录重复读剪贴板。
  static Future<InviterCard?> claimOnLogin({
    String? manualCode,
    String? clipboardCode,
  }) async {
    var code = (manualCode ?? '').trim();
    var source = 'manual';

    if (code.isEmpty) {
      final p = await peek();
      if (p != null) {
        code = p.code;
        source = p.source;
      }
    }

    if (code.isEmpty) {
      final c = clipboardCode ?? await readClipboardCode();
      if (c != null) {
        code = c;
        source = 'link';
      }
    }

    if (code.isEmpty) return null;

    try {
      final inv = await InviteApi.claim(code, source: source);
      // 已经用掉的码不再缓存：同一台设备换账号登录时，别拿旧码再试一遍。
      _clipboardCode = null;
      await clear();
      return inv;
    } on ApiException catch (e) {
      // 4xx 是「已绑定 / 超窗口 / 码失效」，再试一万次也一样，清掉本地记录；
      // 网络错误（status 0）保留，下次登录还有机会。
      if (e.status >= 400 && e.status < 500) {
        _clipboardCode = null;
        await clear();
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
