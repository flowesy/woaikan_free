/// App 启动公告：拉取「此刻生效的一条」、判断该不该弹、记本地标记。
///
/// 这里不画界面（`core/` 只放不渲染的基础设施），弹窗在
/// `lib/widgets/notice_dialog.dart`。
///
/// 为什么频控在客户端：
/// 服务端算不出用户本地是几号，也存不下「这台设备今天看过了」。
/// 一旦放服务端就要建一张以设备为键的表，而本项目连登录审计都不做，
/// 为一条公告建表更不值得。所以服务端只给「此刻生效的公告」，
/// 弹不弹由这里的三个本地键决定。
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../api_config.dart';

/// 一条公告。字段与后台表单、`GET /api/v1/notice/active` 一一对应。
class AppNotice {
  const AppNotice({
    required this.id,
    required this.title,
    required this.content,
    required this.imageUrl,
    required this.buttonText,
    required this.linkType,
    required this.linkUrl,
    required this.audience,
    required this.freq,
  });

  factory AppNotice.fromJson(Map<String, dynamic> j) => AppNotice(
    id: (j['id'] as num?)?.toInt() ?? 0,
    title: j['title']?.toString() ?? '',
    content: j['content']?.toString() ?? '',
    imageUrl: j['imageUrl']?.toString() ?? '',
    buttonText: j['buttonText']?.toString() ?? '知道了',
    linkType: j['linkType']?.toString() ?? 'none',
    linkUrl: j['linkUrl']?.toString() ?? '',
    audience: j['audience']?.toString() ?? 'all',
    freq: j['freq']?.toString() ?? 'once_day',
  );

  final int id;
  final String title;
  final String content;
  final String imageUrl;
  final String buttonText;

  /// none=不跳转，external=打开外链，update=打开检查更新。
  final String linkType;
  final String linkUrl;

  /// all / logged_in / guest。
  final String audience;

  /// every_launch / once_day / once。
  final String freq;

  bool get hasImage => imageUrl.isNotEmpty;
  bool get opensExternal => linkType == 'external' && linkUrl.isNotEmpty;
  bool get opensUpdate => linkType == 'update';
}

/// 公告的拉取与频控。
class NoticeCenter {
  NoticeCenter._();

  /// 「今天已经弹过这条」的日期键（yyyy-MM-dd）。
  static const String _dayPrefix = 'notice_day_';

  /// 「只弹一次」的永久键。
  static const String _oncePrefix = 'notice_once_';

  /// 单次请求的超时。3 秒是刻意的：冷启动 1 秒后就开始查，
  /// 再等太久弹窗就没意义了（用户要求「不要超过 1 秒」的体感）。
  static const Duration _timeout = Duration(seconds: 3);

  /// 拉一条此刻该弹的公告；没有就返回 null。
  ///
  /// 三个过滤条件按顺序：可见人群 → 频控 → 取第一条。
  /// 服务端最多下发 3 条，但**一次只弹一条**（需求方 2026-11-18 定），
  /// 弹完关掉就结束，不做「看完这条弹下一条」的队列 —— 连弹两个框最招人烦。
  static Future<AppNotice?> fetchNext({required bool loggedIn}) async {
    final list = await _fetchActive();
    for (final n in list) {
      if (n.id <= 0 || n.title.isEmpty) continue;
      if (!_audienceMatches(n, loggedIn)) continue;
      if (await _blocked(n)) continue;
      return n;
    }
    return null;
  }

  static bool _audienceMatches(AppNotice n, bool loggedIn) {
    switch (n.audience) {
      case 'logged_in':
        return loggedIn;
      case 'guest':
        return !loggedIn;
      default:
        return true;
    }
  }

  /// 取一次。**网络类失败会重试一次**（间隔 800ms）。
  ///
  /// 2026-11-18 修：冷启动后第 1 秒就发请求（原来是 3 秒），网络更容易还没
  /// 就绪 —— 尤其刚装完首次启动，系统还在解压与首屏加载。原来一次失败就
  /// 直接返回空，结果公告「这一整天都看不到」，只有下次冷启动才可能再查。
  /// 超时不重试：3 秒都拿不到，再等一轮只会让弹窗迟迟不出现。
  ///
  /// 超时从 8 秒收到 3 秒（2026-11-18）：用户要求弹窗尽快出现，
  /// 8 秒的超时会让「1 秒后开始查」变成「9 秒才放弃」。
  static Future<List<AppNotice>> _fetchActive() async {
    try {
      return await _getActive();
    } on TimeoutException {
      return const [];
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      try {
        return await _getActive();
      } catch (_) {
        return const [];
      }
    }
  }

  static Future<List<AppNotice>> _getActive() async {
    final client = http.Client();
    try {
      final resp = await client
          .get(
            Uri.parse('${ApiConfig.baseUrl}/notice/active'),
            headers: const {'Cache-Control': 'no-cache'},
          )
          .timeout(_timeout);
      if (resp.statusCode != 200) return const [];
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      if (body is! Map<String, dynamic> || body['code'] != 'OK') return const [];
      final data = body['data'];
      if (data is! Map<String, dynamic>) return const [];
      final raw = data['notices'];
      if (raw is! List) return const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AppNotice.fromJson)
          .toList(growable: false);
    } finally {
      client.close();
    }
  }

  /// 这条现在还能不能弹。
  static Future<bool> _blocked(AppNotice n) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString('$_oncePrefix${n.id}') == '1') return true;
    final day = prefs.getString('$_dayPrefix${n.id}');
    if (day == null || day.isEmpty) return false;
    // 只比日期不比时间：跨天自动失效，不需要定时任务去清
    return day == _today();
  }

  /// 弹完之后记账。
  ///
  /// [todayOnly] 是用户在弹窗里勾了「今日不再弹出」：
  /// 不管 freq 是什么，今天都不再来。不勾时按 freq 记：
  ///   - once       记永久，以后永不弹
  ///   - once_day   记今天，明天照常弹
  ///   - every_launch 不记，下次冷启动继续弹
  static Future<void> markSeen(AppNotice n, {bool todayOnly = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (todayOnly || n.freq == 'once_day') {
        await prefs.setString('$_dayPrefix${n.id}', _today());
      } else if (n.freq == 'once') {
        await prefs.setString('$_oncePrefix${n.id}', '1');
      }
    } catch (_) {
      // 记不上最多下次再弹一次，不影响功能
    }
  }

  static String _today() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }
}
