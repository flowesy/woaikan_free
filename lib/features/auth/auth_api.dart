import '../../core/api_client.dart';
import 'auth_models.dart';

/// 账号接口。只做请求与反序列化，不做状态管理。
///
/// 接口契约的权威出处是服务端 docs/06-接口文档，客户端不重复定义规则。
class AuthApi {
  AuthApi._();

  /// 发验证码。scene: register（注册）/ reset（找回密码）/ bind（已登录补绑邮箱）。
  ///
  /// 服务端刻意不返回「该邮箱是否已注册」——否则这个接口就是账号枚举工具。
  static Future<SendCodeResult> sendCode(String email, String scene) async {
    final data = await ApiClient.post('/usr/auth/email/send-code', {
      'email': email,
      'scene': scene,
    }, allowRefresh: false);
    return SendCodeResult.fromJson(data ?? const {});
  }

  /// 注册即登录。
  static Future<LoginResult> register({
    required String email,
    required String password,
    required String code,
    String nickname = '',
  }) async {
    final data = await ApiClient.post('/usr/auth/email/register', {
      'email': email,
      'password': password,
      'code': code,
      'nickname': nickname,
    }, allowRefresh: false);
    return LoginResult.fromJson(data!);
  }

  /// 邮箱密码登录。
  static Future<LoginResult> login({
    required String email,
    required String password,
  }) async {
    final data = await ApiClient.post('/usr/auth/email/login', {
      'email': email,
      'password': password,
    }, allowRefresh: false);
    return LoginResult.fromJson(data!);
  }

  /// 刷新令牌。每次都会换新的 refresh，旧值立即失效。
  static Future<TokenPair> refresh(String refreshToken) async {
    final data = await ApiClient.post('/usr/auth/refresh', {
      'refreshToken': refreshToken,
    }, allowRefresh: false);
    return TokenPair.fromJson(data!);
  }

  /// 退出当前设备。服务端幂等，失败也不阻塞本地退出。
  static Future<void> logout() async {
    await ApiClient.post('/usr/auth/logout', const {}, allowRefresh: false);
  }

  /// 取当前登录用户。
  static Future<AppUser> profile() async {
    final data = await ApiClient.get('/usr/profile', allowRefresh: false);
    return AppUser.fromJson(data!);
  }

  /// 编辑资料：只提交四项文本。头像走 upload/avatar 的签票 + commit，
  /// 不放进这个请求体 —— 服务端不接受客户端直接指定头像 URL。
  static Future<AppUser> updateProfile({
    required String nickname,
    required String bio,
    required String gender,
    String? birthday,
  }) async {
    final data = await ApiClient.post('/usr/profile/update', {
      'nickname': nickname,
      'bio': bio,
      'gender': gender,
      // null 用空串表达「清空生日」，服务端转成 SQL NULL。
      'birthday': birthday ?? '',
    });
    return AppUser.fromJson(data!);
  }

  // ---------- QQ ----------

  /// 取一次性登录票据。
  ///
  /// 顺序必须是「先授权、后取票」：用户在 QQ 授权页可能停留很久，
  /// 票据只有 5 分钟，先取会过期。
  static Future<String> qqPrepare() async {
    final data = await ApiClient.post(
      '/usr/auth/qq/prepare',
      const {},
      allowRefresh: false,
    );
    return (data?['state'] as String?) ?? '';
  }

  /// QQ 登录。未绑定的 QQ 由服务端直接建号。
  static Future<LoginResult> qqLogin({
    required String state,
    required String accessToken,
    required String openid,
  }) async {
    final data = await ApiClient.post('/usr/auth/qq/login', {
      'state': state,
      'accessToken': accessToken,
      'openid': openid,
    }, allowRefresh: false);
    return LoginResult.fromJson(data!);
  }

  /// 给当前已登录账号补绑 QQ。
  static Future<void> qqBind({
    required String state,
    required String accessToken,
    required String openid,
  }) async {
    await ApiClient.post('/usr/auth/qq/bind', {
      'state': state,
      'accessToken': accessToken,
      'openid': openid,
    });
  }

  // ---------- 绑定邮箱 / 解绑 / 注销 ----------

  /// 给当前账号补绑邮箱。
  ///
  /// [password] 是「邮箱这条登录路径的密码」：QQ 注册的账号原本没有密码，
  /// 只绑邮箱不设密码的话，邮箱登录根本用不了。
  static Future<void> bindEmail({
    required String email,
    required String password,
    required String code,
  }) async {
    await ApiClient.post('/usr/auth/email/bind', {
      'email': email,
      'password': password,
      'code': code,
    });
  }

  /// 解绑一种登录方式（email / qq / phone）。
  ///
  /// 服务端会数一遍剩余的绑定数，只剩一种时返回 USR_LAST_IDENTITY。
  static Future<void> unbind(String provider) async {
    await ApiClient.post('/usr/auth/unbind', {'provider': provider});
  }

  /// 注销整个账号。
  ///
  /// 服务端只把 status 改成 deleted 并清空 user_identities，
  /// 客户端拿到成功响应后必须清本地令牌。
  static Future<void> deleteAccount() async {
    await ApiClient.post('/usr/account/delete', const {});
  }
}
