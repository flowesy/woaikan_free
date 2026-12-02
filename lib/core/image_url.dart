/// 图片地址的唯一出口：数据万象（COS CI）的缩略参数在这里拼。
///
/// **注意：存储侧的 URL 规则写在了客户端。**
///
/// 这是全项目唯一一处把「CDN / 对象存储的地址规则」放在 App 侧的地方。
/// 这么做的原因是：后端目前只返回原图地址（`coverUrl` / `authorAvatar`），
/// 没有缩略图字段。要加字段 = 改表 + 改接口 + 改模型 + 重新部署，
/// 而这件事本身只是往 URL 尾巴上挂一段固定文本，代价不对等。
///
/// **代价，上线前必须知道：**
///
/// 1. 以后换 CDN、换图片处理服务、改参数，都要**发 App 版本**。
///    服务端改不了，也没法灰度。
/// 2. 如果哪天后端开始返回带签名的私有 URL（`?q-signature=...`），
///    这里拼接会破坏签名。真到那天，必须改成后端返回两个字段。
/// 3. 详情页要原图，必须调 [original]，不能直接把接口给的地址交给 Image。
/// 4. 参数顺序敏感：`imageMogr2/thumbnail/800x/format/webp` 顺序不能调换、
///    不能有空格。所以全项目只在这里写一次，别处一律不要手拼。
///
/// 服务端不需要知道这些参数长什么样 —— 它只负责把文件存好、把原图地址返回。
class ImageUrl {
  ImageUrl._();

  /// 列表封面宽度。
  ///
  /// 一屏两列、1080p 手机上每列约 500 物理像素。取 800 是留了 1.5 倍余量，
  /// 2x/3x 屏都不糊，同时把单张压到 40–80KB（原图通常 2–5MB）。
  static const int feedWidth = 800;

  /// 头像宽度。列表里最大 44 逻辑像素，3x 屏才 132，取 160 够。
  static const int avatarWidth = 160;

  /// 详情页正文图。比列表大一档，但也不给原图 —— 原图动辄 5MB，
  /// 一屏两百字里塞几张 5MB 的图，流量和内存都不值。
  static const int detailWidth = 1440;

  /// 首页分组横幅宽度。
  ///
  /// 横幅是满宽 × 2.35:1，393dp 的 3x 屏约 1107 物理像素，
  /// 取 1080 刚好——再大就是白花流量，再小在高密度屏上会糊。
  static const int bannerWidth = 1080;

  /// 聊天（私信 / 客服）图片宽度。
  ///
  /// 气泡最大只到屏宽的 55%（约 216dp，3x 屏 648 物理像素），
  /// 取 900 给点击放大留一点余量。**关键是别再下原图**：
  /// 原图动辄 3–8MB，一个会话十几张就是几十 MB，弱网下每张都要等。
  static const int chatWidth = 900;

  /// 「我的头像」宽度（2026-11-28）。
  ///
  /// 比别人头像大一档：「我的页」头像 68dp、3x 屏 204 物理像素，160 会糊。
  /// 用途见 `AvatarCache.warm`：**只有原图超过单张 3MB 上限时**才降级到
  /// 这档缩略落盘显示；正常情况下「我的头像」仍走原图（首帧同步读盘的
  /// 老口径不变）。与 avatarWidth 分开是常量，不是配置——全项目约定。
  static const int avatarMeWidth = 320;

  static String feed(String url) => thumb(url, feedWidth);

  static String avatar(String url) => thumb(url, avatarWidth);

  static String detail(String url) => thumb(url, detailWidth);

  static String banner(String url) => thumb(url, bannerWidth);

  static String chat(String url) => thumb(url, chatWidth);

  /// 「我的头像」的缩略档（320 宽 webp）。见 [avatarMeWidth]。
  static String avatarMe(String url) => thumb(url, avatarMeWidth);

  /// 按宽度等比缩放的地址。
  ///
  /// 不用 `thumbnail/!50p` 那种百分比：用户传的图有的是 4000×3000、
  /// 有的是 1080×1920，都缩 50% 之后一张 2000px、一张 540px，
  /// 前者在列表里仍然大得离谱。按固定宽才能让每张的下载量都稳定。
  ///
  /// `/format/webp` 再省约 30% 体积。安卓端 WebView 和 Image 都原生支持，
  /// 没有兼容问题。
  static String thumb(String url, int width) {
    if (url.isEmpty || !url.startsWith('http')) return url;
    // 已经处理过的地址不重复挂参数（比如服务端以后自己拼好了）。
    if (url.contains('imageMogr2')) return url;
    final sep = url.contains('?') ? '&' : '?';
    return '$url${sep}imageMogr2/thumbnail/${width}x/format/webp';
  }

  /// 去掉所有处理参数，拿原图。
  ///
  /// 不直接 `url.split('?').first`：万一以后地址上还挂着真实签名参数，
  /// 那样会把签名一起扔掉。这里只摘掉 `imageMogr2...` 那一段。
  static String original(String url) {
    final q = url.indexOf('?');
    if (q < 0) return url;
    final base = url.substring(0, q);
    final rest = url
        .substring(q + 1)
        .split('&')
        .where((p) => p.isNotEmpty && !p.startsWith('imageMogr2'))
        .toList();
    return rest.isEmpty ? base : '$base?${rest.join('&')}';
  }
}
