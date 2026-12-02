/// 评论时间显示。
///
/// 口径（与抖音一致，2026-11-22 定）：
///
/// | 距今 | 显示 |
/// |---|---|
/// | < 1 分钟 | 刚刚 |
/// | < 1 小时 | X 分钟前 |
/// | < 24 小时 | X 小时前 |
/// | 同年 | MM-DD |
/// | 跨年 | YYYY-MM-DD |
///
/// 为什么 24 小时以上不写「3 天前」：评论区一屏十几条，
/// 「3 天前 / 5 天前 / 11 天前」看起来都差不多，反而分不出新旧；
/// 直接给日期更利于判断「这个帖子还在活跃吗」。
///
/// 放在 core 而不是 article 板块：这是纯格式化，不画界面、不依赖任何板块，
/// 以后私信、通知要复用直接 import。
library;

String commentTime(DateTime dt, {DateTime? now}) {
  final cur = now ?? DateTime.now();
  // 服务端存的是北京时间（无时区），客户端按本地时间读，直接比即可。
  final diff = cur.difference(dt);

  if (diff.isNegative) {
    // 手机时间比服务器慢的情形，别显示「-3 分钟前」。
    return '刚刚';
  }
  if (diff.inMinutes < 1) {
    return '刚刚';
  }
  if (diff.inHours < 1) {
    return '${diff.inMinutes}分钟前';
  }
  if (diff.inHours < 24) {
    return '${diff.inHours}小时前';
  }

  String two(int n) => n.toString().padLeft(2, '0');
  if (dt.year == cur.year) {
    return '${two(dt.month)}-${two(dt.day)}';
  }
  return '${dt.year}-${two(dt.month)}-${two(dt.day)}';
}
