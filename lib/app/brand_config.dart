/// 品牌与货币文案的**唯一出口**。
///
/// 铁律：整个 App 只允许这个文件出现「爱看点」这三个字。
/// 其它地方一律引用 [BrandConfig.pointsName] / [BrandConfig.pointsShort]，
/// 否则换品牌时要在全项目里搜中文，必然漏一处。
///
/// 与 `api_config.dart` 成对：那个管「对外接口地址的唯一出口」，
/// 这个管「对外品牌的唯一出口」。两个 `*_config.dart` 合起来是一条规则——
/// 全局配置只在这两个文件里找，其它地方都不用翻。
///
/// 换品牌**不用改代码**，打包时覆盖即可：
/// ```
/// flutter build apk --release \
///   --dart-define=POINTS_NAME=金币 \
///   --dart-define=POINTS_SHORT=金币
/// ```
library;

class BrandConfig {
  BrandConfig._();

  /// 货币全称。显示成「1,280 爱看点」。
  ///
  /// 名字永远不写进数据库——服务端只存整数，换品牌一行 SQL 都不用改。
  static const String pointsName = String.fromEnvironment(
    'POINTS_NAME',
    defaultValue: '爱看点',
  );

  /// 货币短名。用在空间紧张处，例如任务行尾的「+5 看点」。
  static const String pointsShort = String.fromEnvironment(
    'POINTS_SHORT',
    defaultValue: '看点',
  );

  /// 品牌定位语。**只出现在分享海报的品牌块里**，App 内不显示
  /// （开屏是 120dp 图标 + 固定 2000ms，加一行字要改版式，收益不值）。
  ///
  /// 之所以要进这个文件：它同时出现在「帖子海报」与「邀请海报」两处，
  /// 写死两份，将来换品牌就会漏掉其中一张。
  static const String slogan = String.fromEnvironment(
    'BRAND_SLOGAN',
    defaultValue: '年轻人的社区',
  );

  /// 「1,280 爱看点」。千分位在客户端加，服务端只给整数。
  static String points(int n) => '${_thousands(n)} $pointsName';

  /// 带正负号的紧凑写法：「+10 看点」「-80 看点」。
  static String pointsSigned(int n) {
    final sign = n > 0 ? '+' : '';
    return '$sign${_thousands(n)} $pointsShort';
  }

  /// 只给数字加千分位，不带单位——余额卡里数字和单位分开排版时用。
  static String amount(int n) => _thousands(n);

  static String _thousands(int n) {
    final neg = n < 0;
    final s = n.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return neg ? '-${buf.toString()}' : buf.toString();
  }
}
