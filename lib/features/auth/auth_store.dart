import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_client.dart';
import '../../core/avatar_cache.dart';
import '../../core/feed_snapshot.dart';
import '../../core/follow_cache.dart';
import '../../core/profile_cover_cache.dart';
import '../upload/upload_api.dart';
import 'auth_api.dart';
import 'auth_models.dart';

/// 登录态单例。
///
/// 全项目只有一个地方持有 token 和当前用户。页面用 AnimatedBuilder /
/// ListenableBuilder 监听它，登录或退出后自动重建，不手动刷新。
class AuthStore extends ChangeNotifier {
  AuthStore._();

  static final AuthStore instance = AuthStore._();

  static const _kAccess = 'wak.auth.accessToken';
  static const _kRefresh = 'wak.auth.refreshToken';
  static const _kUser = 'wak.auth.user';

  String? _accessToken;
  String? _refreshToken;
  AppUser? _user;
  bool _bootstrapped = false;

  bool get isLoggedIn => _user != null && (_accessToken?.isNotEmpty ?? false);
  AppUser? get user => _user;
  bool get bootstrapped => _bootstrapped;

  String? get accessToken => _accessToken;

  /// 启动时恢复登录态。main() 在建 UI 之前调一次。
  ///
  /// 三种结果：
  ///  - 有 token 且 profile 成功 → 恢复登录
  ///  - 有 token 但 401 → 用 refresh 换一次，仍失败才清本地
  ///  - 网络异常 → **保留本地状态**，不能因为断网把用户登出
  Future<void> bootstrap() async {
    ApiClient.tokenProvider = () async => _accessToken;
    ApiClient.refreshHandler = tryRefresh;

    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString(_kAccess);
    _refreshToken = prefs.getString(_kRefresh);
    final cachedUser = prefs.getString(_kUser);

    if (cachedUser != null && cachedUser.isNotEmpty) {
      try {
        _user = AppUser.fromJson(
          jsonDecode(cachedUser) as Map<String, dynamic>,
        );
      } catch (_) {
        _user = null;
      }
    }

    if (_accessToken != null && _accessToken!.isNotEmpty) {
      try {
        _user = await AuthApi.profile();
        await _persistUser();
      } on ApiException catch (e) {
        if (e.isUnauthorized) {
          final ok = await tryRefresh();
          if (!ok) {
            await _clearLocal();
          }
        }
        // 网络异常：保持本地缓存，用户可以离线看到自己的昵称
      } catch (_) {
        // 其他异常同样保留本地状态
      }
    }

    _bootstrapped = true;
    notifyListeners();
  }

  /// 登录。
  Future<AppUser> login(String email, String password) async {
    final result = await AuthApi.login(email: email, password: password);
    await _applyLogin(result);
    return result.user;
  }

  /// 注册（注册即登录）。
  Future<AppUser> register({
    required String email,
    required String password,
    required String code,
    String nickname = '',
  }) async {
    final result = await AuthApi.register(
      email: email,
      password: password,
      code: code,
      nickname: nickname,
    );
    await _applyLogin(result);
    return result.user;
  }

  /// QQ 登录。未绑定的 QQ 由服务端直接建号。
  ///
  /// 顺序与邮箱登录不同：先由原生侧完成 QQ 授权，再向服务端取一次性票据，
  /// 最后带票据换本系统令牌。票据只有 5 分钟，所以授权在前、取票在后。
  Future<AppUser> qqLogin({
    required String accessToken,
    required String openid,
  }) async {
    final state = await AuthApi.qqPrepare();
    if (state.isEmpty) {
      throw ApiException('USR_OAUTH_STATE_INVALID', '登录票据获取失败，请重试', 400);
    }
    final result = await AuthApi.qqLogin(
      state: state,
      accessToken: accessToken,
      openid: openid,
    );
    await _applyLogin(result);
    return result.user;
  }

  /// 给当前已登录账号补绑 QQ。成功后需要重新拉一次资料。
  Future<void> qqBind({
    required String accessToken,
    required String openid,
  }) async {
    final state = await AuthApi.qqPrepare();
    if (state.isEmpty) {
      throw ApiException('USR_OAUTH_STATE_INVALID', '登录票据获取失败，请重试', 400);
    }
    await AuthApi.qqBind(
      state: state,
      accessToken: accessToken,
      openid: openid,
    );
    // 绑定成功后重拉资料，否则设置页还显示「未绑定」
    await refreshProfile();
  }

  /// 给当前账号补绑邮箱。
  ///
  /// 绑定成功后必须重拉资料：设置页的「已绑定」只认 profile 返回的
  /// boundProviders，不刷新会一直停在「未绑定」。
  Future<void> bindEmail({
    required String email,
    required String password,
    required String code,
  }) async {
    await AuthApi.bindEmail(email: email, password: password, code: code);
    await refreshProfile();
  }

  /// 解绑一种登录方式（email / qq / phone）。
  ///
  /// 服务端只剩一种时会拒绝，这里不预先判断——判断逻辑只有服务端一份，
  /// 客户端多写一份迟早会和服务端对不上。
  Future<void> unbind(String provider) async {
    await AuthApi.unbind(provider);
    await refreshProfile();
  }

  /// 注销整个账号。
  ///
  /// 只有服务端返回成功才清本地：请求失败时保留登录态，
  /// 否则用户会以为号已经注销了，实际服务端什么都没做。
  Future<void> deleteAccount() async {
    await AuthApi.deleteAccount();
    await _clearLocal();
  }

  /// 更换头像：签票 → 直传 COS → 确认落库。
  ///
  /// 传字节而不是文件路径：裁剪页输出的就是 PNG 字节，
  /// 中间再落一份临时文件只会多出「什么时候清理」的问题。
  /// 服务端返回的是更新后的完整 user，直接覆盖本地资料并通知界面。
  Future<void> uploadAvatar({
    required Uint8List bytes,
    required String ext,
  }) async {
    final updated = await UploadApi.uploadAvatar(ext: ext, bytes: bytes);
    _user = updated;
    await _persistUser();
    notifyListeners();
    // 换头像 = 允许重新取链接的时机之一。URL 是 UUID，必然变，warm 会下新图并删旧文件。
    _warmAvatar();
  }

  /// 换个人主页背景图。
  ///
  /// 与换头像同一条链路：直传 COS + commit，服务端确认对象存在才落 cover_url。
  /// 落库后立刻把新图写进背景图缓存，下次进个人主页不闪。
  Future<void> uploadCover({
    required Uint8List bytes,
    required String ext,
  }) async {
    final updated = await UploadApi.uploadCover(ext: ext, bytes: bytes);
    _user = updated;
    await _persistUser();
    notifyListeners();
    if (updated.coverUrl.isNotEmpty) {
      unawaited(ProfileCoverCache.instance.sync(updated.coverUrl));
    }
  }

  /// 重新拉一次资料。
  ///
  /// 绑定/解绑登录方式后必须调一次：`boundProviders` 只有 profile 接口返回，
  /// 不刷新的话设置页会一直停在绑定前的状态。
  Future<void> refreshProfile() async {
    try {
      _user = await AuthApi.profile();
      await _persistUser();
      notifyListeners();
      // profile 可能带回和登录响应不同的头像地址（QQ 首登建号时写的是 QQ 头像，
      // 用户改过之后库里是新图）。URL 没变时 warm 同步短路，不会多一次请求。
      _warmAvatar();
    } catch (_) {
      // 网络异常保留旧资料，不因为刷新失败把用户踢掉
    }
  }

  /// 用 refresh 换新令牌。返回 false 表示需要重新登录。
  ///
  /// 服务端做轮换 + 盗用检测：如果这个 refresh 已经被用过（上一代），
  /// 服务端会作废全部会话，这里只能落到「重新登录」。
  Future<bool> tryRefresh() async {
    final rt = _refreshToken;
    if (rt == null || rt.isEmpty) return false;
    try {
      final pair = await AuthApi.refresh(rt);
      _accessToken = pair.accessToken;
      _refreshToken = pair.refreshToken;
      await _persistTokens();
      // 刷新成功顺带更新一次资料，避免昵称改了这边还显示旧的
      try {
        _user = await AuthApi.profile();
        await _persistUser();
      } catch (_) {}
      notifyListeners();
      return true;
    } on ApiException {
      await _clearLocal();
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 退出登录。
  ///
  /// 2026-11-21 改：**本地先登出，服务端和磁盘放后台**。
  ///
  /// 旧顺序是 `await AuthApi.logout()` 再清本地，而接口超时是 15 秒——
  /// 用户点了「退出」要盯着界面等一次网络往返，网络差时就是「卡一下」。
  /// 现在的顺序是：内存清空 + 通知（界面立刻变未登录）→ 三个后续动作都不 await。
  ///
  /// 代价：极端情况下（点完立刻杀进程）本地 token 可能没删掉。
  /// 可以接受——服务端的 token 也在走作废，且下次启动 bootstrap 会校验 profile。
  Future<void> logout() async {
    // 1) 内存置空并通知：这一步是同步的，界面立刻响应
    _accessToken = null;
    _refreshToken = null;
    _user = null;
    // 只清内存，磁盘按 uid 保留，重新登录还省一次下载。
    AvatarCache.instance.clearMemory();
    notifyListeners();

    // 2) 后面三件都不阻塞 UI
    // 服务端作废令牌：失败无所谓，令牌到期自然失效
    unawaited(AuthApi.logout().catchError((_) {}));
    unawaited(_purgeLocal());
    // 快照必须清：only_me 的帖子会出现在作者自己的列表里，
    // 换个号登录还留着上一个号的快照，等于把别人的私密内容摆给新用户看。
    unawaited(FeedSnapshot.clear());
    // 关注缓存同理：关注流里可能有上一个账号关注的人的帖子，必须清。
    unawaited(FollowCache.instance.clearAll());
  }

  /// 删掉磁盘上的登录态。后台执行，失败也不影响已经完成的登出。
  Future<void> _purgeLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kAccess);
      await prefs.remove(_kRefresh);
      await prefs.remove(_kUser);
    } catch (_) {
      // 磁盘异常不该让用户「退不出去」
    }
  }

  /// 编辑资料：四项文本一次提交，成功后本地立即生效。
  ///
  /// 头像不在这里，走 uploadAvatar（直传 COS + commit）。
  /// 改资料也算「允许重新取链接」的时机，所以完成后 warm 一次；
  /// 没换头像的话 URL 不变，warm 同步短路，不会多一次请求。
  Future<void> updateProfile({
    required String nickname,
    required String bio,
    required String gender,
    String? birthday,
  }) async {
    _user = await AuthApi.updateProfile(
      nickname: nickname,
      bio: bio,
      gender: gender,
      birthday: birthday,
    );
    await _persistUser();
    notifyListeners();
    _warmAvatar();
  }

  /// 仅供渲染测试构造「已登录」状态，生产代码不要调用。
  /// 用它是为了在没有网络的情况下也能渲染登录后的界面。
  @visibleForTesting
  void debugSetSession({required AppUser user}) {
    _user = user;
    _accessToken = 'debug-access-token';
    _refreshToken = 'debug-refresh-token';
    notifyListeners();
  }

  Future<void> _applyLogin(LoginResult result) async {
    _accessToken = result.accessToken;
    _refreshToken = result.refreshToken;
    _user = result.user;
    await _persistTokens();
    await _persistUser();
    notifyListeners();

    // 登录 / 注册 / QQ 授权的响应里**没有** `boundProviders` 与 `identities`
    // ——那是 profile 独有字段（登录响应多查一次库不值得）。
    // 不补拉一次的话，用 QQ 登录进来的人，在「账号与安全」里会看到
    // QQ 显示「未绑定」，等于自己刚用过的方式被判成没绑。
    //
    // 放在 notifyListeners 之后、且不 await：登录跳转不等这一趟网络，
    // 资料回来后 store 再通知一次，设置页自动重建。
    unawaited(refreshProfile());
    // 这里故意 await：上限 600ms，用户看到的是「登录中…」多转半秒，
    // 而不是进到首页后顶着一个空头像等几秒。超时也不会卡住。
    await _warmAvatarBounded();
  }

  /// 登录转场期间预热头像，最多等 600ms。
  ///
  /// QQ 登录后的头像是外链（`q.qlogo.cn`），冷 DNS + TLS 常要一两秒。
  /// 旧写法只 `unawaited(_warmAvatar())`，于是用户先看到昵称首字，
  /// 几秒后突然换成头像——就是他反馈的「头像不会马上显示」。
  /// 现在把这段等待藏进登录转场：600ms 内回来就直接出图，
  /// 超时也不拦着界面，下载继续在后台跑，回来时再 `notifyListeners`。
  Future<void> _warmAvatarBounded() async {
    final u = _user;
    if (u == null) return;
    AvatarCache.instance.bind(u.id);
    try {
      await AvatarCache.instance
          .warm(u.avatarUrl)
          .timeout(const Duration(milliseconds: 600));
    } catch (_) {
      // 超时/失败都继续在后台跑，界面不等
    }
  }

  /// 允许重新取头像链接的三个时机：新登录 / 换头像 / 改资料。
  /// 冷启动那一次在 main.dart 里做。
  /// warm 内部在 URL 没变时同步短路，所以这里不会造成每次登录多一次下载。
  void _warmAvatar() {
    final u = _user;
    if (u == null) return;
    AvatarCache.instance.bind(u.id);
    unawaited(AvatarCache.instance.warm(u.avatarUrl));
  }

  Future<void> _persistTokens() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAccess, _accessToken ?? '');
    await prefs.setString(_kRefresh, _refreshToken ?? '');
  }

  Future<void> _persistUser() async {
    if (_user == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kUser, jsonEncode(_user!.toJson()));
  }

  Future<void> _clearLocal() async {
    _accessToken = null;
    _refreshToken = null;
    _user = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kAccess);
    await prefs.remove(_kRefresh);
    await prefs.remove(_kUser);
    notifyListeners();
  }
}
