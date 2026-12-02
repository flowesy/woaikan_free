/// **全项目唯一的域名出口。**
///
/// 铁律：整个 App 只有这个文件允许出现域名、IP、`http://` / `https://` 字面量。
/// 任何其他代码需要用地址，一律引用 `ApiConfig.host` 或 `ApiConfig.baseUrl`，
/// 不准自己拼字符串——否则换域名时要在全项目里搜，必然漏一处。
///
/// 打包时用 `--dart-define=API_HOST=https://xxx` 覆盖，改地址不用改代码：
/// ```
/// flutter build apk --release --dart-define=API_HOST=https://api.example.com
/// ```
library;

class ApiConfig {
  ApiConfig._();

  /// 服务端根地址。默认值是正式域名，本地联调时用 `--dart-define` 覆盖成局域网地址。
  static const String host = String.fromEnvironment(
    'API_HOST',
    defaultValue: 'https://api.example.com',
  );

  /// 接口前缀。`host` 与 `/api/v1` 的拼接也只在这里做一次。
  static const String baseUrl = '$host/api/v1';

  /// 「进群找我们」的跳转地址。
  ///
  /// 服务端用 302 指向实际的群链接（改目标不用发版），所以客户端**不存**群地址，
  /// 只拼这一个路径。域名仍然只有本文件知道，其它文件一律引用这里。
  static String get offUrl => '$host/off';

  /// 分享用的**独立域名**，不是 API 域名，也不要从 `host` 拼。
  ///
  /// 网页版是只读浏览站（history 路由 `/post/:id`），与接口服务完全分开：
  /// 换 API 地址不影响分享出去的老链接，反之亦然。
  static const String shareHost = 'https://share.example.com';

  /// 帖子分享地址。图文和视频都是 `articles` 表的行，共用同一个 id。
  ///
  /// [inv] 是**分享者**的会员码，也就是邀请码。带上它，链接被打开后
  /// 走「下载 → 剪贴板 → App 认领」，被邀请人注册就记在分享者名下。
  /// 未登录分享时传 null，链接与以前一个字都不差（老链接照常能开）。
  ///
  /// 用 query 而不是 path：`/post/12` 已经发出去过，路径不能动；
  /// 未知的 query 对老版本 H5 是无害的。
  static String sharePostUrl(int articleId, {int? inv}) {
    final tail = (inv == null || inv <= 0) ? '' : '?inv=$inv';
    return '$shareHost/post/$articleId$tail';
  }

  /// 邀请落地页。码就是会员码——改码之后旧链接立刻失效（后端查不到人），
  /// 这正是产品要的效果，不是 bug。
  static String inviteUrl(int code) => '$shareHost/i/$code';

  /// 剪贴板里给 App 认的格式，与 `core/invite_pending.dart` 里的前缀一致。
  static String inviteClipboardText(int code) => 'aikan:invite:$code';

  /// 应用内显示的版本号。
  /// 由 `build_apk.sh` 自动维护，不要手工编辑。
  static const String versionLabel = '1.6.7';

  /// 本机 versionCode，与 versionName 同源（去掉小数点 + 2000 的 arm64 偏移）。
  ///
  /// 在线更新只按这个整数比较：字符串比较会把 1.0.10 判成比 1.0.9 小。
  /// 同样由 `build_apk.sh` 自动写入，改版本不用碰这里。
  static const int versionCode = 2167;

  /// 登录页底部会显示这个地址，用于排查「为什么登录 404」。
  static String get displayHost => host;
}
