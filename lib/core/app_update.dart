/// App 在线更新的底层能力：查版本、下载、校验、调起安装、节流与同意状态。
///
/// 这里不画任何界面（按板块归属规矩，`core/` 只放不渲染的基础设施）；
/// 弹窗在 `lib/widgets/update_dialog.dart`，因为「关于页手动检查」和
/// 「启动静默检查」两处都要用。
///
/// 版本判定放在客户端：服务端只给一份纯数据，不认识渠道、架构、灰度，
/// 老 App 也不会因为服务端改了比较规则而判断错乱。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api_config.dart';

/// 更新检查/下载过程中的可展示错误。
class UpdateException implements Exception {
  UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// `GET /api/v1/app/latest` 返回的一条版本信息。
class UpdateInfo {
  const UpdateInfo({
    required this.versionName,
    required this.versionCode,
    required this.minVersionCode,
    required this.sizeBytes,
    required this.md5,
    required this.url,
    required this.notes,
    required this.publishedAt,
  });

  factory UpdateInfo.fromJson(Map<String, dynamic> j) => UpdateInfo(
    versionName: j['versionName']?.toString() ?? '',
    versionCode: (j['versionCode'] as num?)?.toInt() ?? 0,
    minVersionCode: (j['minVersionCode'] as num?)?.toInt() ?? 0,
    sizeBytes: (j['sizeBytes'] as num?)?.toInt() ?? 0,
    md5: j['md5']?.toString() ?? '',
    url: j['url']?.toString() ?? '',
    notes:
        (j['notes'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
        const <String>[],
    publishedAt: j['publishedAt']?.toString() ?? '',
  );

  final String versionName;
  final int versionCode;
  final int minVersionCode;
  final int sizeBytes;
  final String md5;
  final String url;
  final List<String> notes;
  final String publishedAt;

  String get sizeLabel => '${(sizeBytes / 1048576).toStringAsFixed(1)} MB';
}

class AppUpdate {
  AppUpdate._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.woaikan/installer',
  );

  static const String _lastCheckKey = 'app_update_last_check_at';

  /// 上一次「自动弹窗」提示过的版本号。
  ///
  /// 2026-11-16 改为「每次冷启动都查、同一个版本只弹一次」：
  /// 之前按时间节流（24h），用户装完当天检查过就再也收不到提示，
  /// 反馈「打开 App 默认检测更新」没生效。记住版本号比记住时间更准 ——
  /// 后台一发新版，下次打开必然提示，而同一版不会反复烦人。
  static const String _shownVersionKey = 'app_update_shown_version';

  /// 用户点过「稍后」的版本号。
  ///
  /// 只用于「入口留标记」：`hasShownFor` 管的是「启动时别再弹」，
  /// 而这里管的是「你看过这个提示、但还没更新」—— 两者不能共用，
  /// 否则点了稍后连痕迹都不留，用户下次进设置根本想不起来还有新版本。
  static const String _pendingVersionKey = 'app_update_pending_version';

  /// 待更新版本号的**全局信号**，空串表示没有。
  ///
  /// 红点要跨页面同步：关于页自己读盘只能管住自己，一级页的
  /// 「关于我爱看」和「我的」右上角齿轮都得知道有没有新版本。
  /// 所以把状态提出来做成 ValueNotifier —— 谁要显示谁听它，
  /// 落盘照旧；冷启动先用 [bootstrap] 把盘里的值灌进来，首帧就有红点，
  /// 不用等网络回来才知道。
  static final ValueNotifier<String> pending = ValueNotifier<String>('');

  /// 有没有新版。只按整数 versionCode 比，不做字符串比较。
  static bool hasUpdate(UpdateInfo info) =>
      info.versionCode > ApiConfig.versionCode;

  /// 是否强制更新：本机版本低于服务端下发的最低可用版本。
  static bool isForced(UpdateInfo info) =>
      info.minVersionCode > 0 && ApiConfig.versionCode < info.minVersionCode;

  /// 查最新版本。
  ///
  /// 三种结果分开处理：
  /// - `404 APP_VERSION_NOT_CONFIGURED` → 还没发过版，返回 null（静默无更新）
  /// - 超时 / 5xx → 抛 [UpdateException]，静默检查时吞掉、手动检查时提示
  /// - 200 → [UpdateInfo]
  static Future<UpdateInfo?> checkLatest() async {
    final client = http.Client();
    try {
      final resp = await client
          .get(
            Uri.parse('${ApiConfig.baseUrl}/app/latest'),
            headers: const {'Cache-Control': 'no-cache'},
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode == 404) return null;
      if (resp.statusCode != 200) {
        throw UpdateException('检查更新失败（${resp.statusCode}）');
      }
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      if (body is! Map<String, dynamic>) {
        throw UpdateException('版本数据格式异常');
      }
      if (body['code'] != 'OK') {
        throw UpdateException(body['message']?.toString() ?? '版本信息异常');
      }
      final data = body['data'];
      if (data is! Map<String, dynamic>) return null;
      final info = UpdateInfo.fromJson(data);
      // 服务端数据填错时不要让客户端弹一个没法下载的框。
      if (info.versionCode <= 0 || info.url.isEmpty) {
        throw UpdateException('版本信息不完整');
      }
      return info;
    } on TimeoutException {
      throw UpdateException('检查更新超时，请稍后再试');
    } on SocketException {
      throw UpdateException('网络不可用');
    } finally {
      client.close();
    }
  }

  /// 流式下载 APK 到 `files/update/`，边下边报进度，落盘前校验 MD5。
  ///
  /// 用 `.tmp` 再 rename：中途失败不会留下一个「看着像装好了」的半截文件。
  /// 服务端 MD5 留空时跳过校验（COS 分片上传的 ETag 不是 MD5）。
  static Future<File> download(
    UpdateInfo info,
    void Function(int received, int total) onProgress,
  ) async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/update',
    );
    await dir.create(recursive: true);
    final name = 'aikan-${info.versionName}-${info.versionCode}.apk';
    final dest = File('${dir.path}/$name');
    final tmp = File('${dest.path}.tmp');

    // 只留本次要下的那个包：升级成功后旧包没有用了，留着占用户存储。
    for (final entity in dir.listSync()) {
      if (entity is File &&
          entity.path.endsWith('.apk') &&
          entity.path != dest.path) {
        try {
          await entity.delete();
        } catch (_) {
          // 旧包删不掉不该挡住本次更新
        }
      }
    }
    if (await tmp.exists()) await tmp.delete();

    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(info.url));
      final streamed = await client
          .send(req)
          .timeout(const Duration(seconds: 20));
      if (streamed.statusCode != 200) {
        throw UpdateException('下载失败（${streamed.statusCode}）');
      }
      final total = info.sizeBytes > 0
          ? info.sizeBytes
          : (streamed.contentLength ?? 0);
      var received = 0;
      final sink = tmp.openWrite();
      try {
        await streamed.stream.forEach((chunk) {
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, total);
        });
      } finally {
        await sink.close();
      }
    } on TimeoutException {
      throw UpdateException('下载超时，请检查网络');
    } on SocketException {
      throw UpdateException('下载中断，请检查网络');
    } finally {
      client.close();
    }

    if (info.md5.isNotEmpty) {
      // md5.bind 走流式，不把 30 MB 一次读进内存。
      final digest = await md5.bind(tmp.openRead()).first;
      if (digest.toString() != info.md5.toLowerCase()) {
        await tmp.delete();
        throw UpdateException('安装包校验失败，请重试');
      }
    }
    if (await dest.exists()) await dest.delete();
    await tmp.rename(dest.path);
    return dest;
  }

  // ---- 原生安装通道 ----

  /// 是否已允许「安装未知应用」。这是 AppOps 特殊权限，不是运行时权限：
  /// 系统不会弹「允许/拒绝」，只能引导用户去设置页手拨开关。
  static Future<bool> canInstall() async {
    try {
      return await _channel.invokeMethod<bool>('canInstall') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> openInstallSettings() =>
      _channel.invokeMethod<void>('openInstallSettings');

  static Future<void> install(String path) =>
      _channel.invokeMethod<void>('install', {'path': path});

  /// 浏览器下载路径：零授权、拿不到进度，作为兜底。
  static Future<void> openInBrowser(String url) =>
      _channel.invokeMethod<void>('openUrl', {'url': url});

  // ---- 节流与合规状态 ----

  /// 这个版本号的自动弹窗是不是已经出现过。
  ///
  /// 只用于「启动自动检查」这条路径；关于页手动点「检查更新」不受此限制，
  /// 用户主动查就得每次都给结果。
  static Future<bool> hasShownFor(String versionName) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_shownVersionKey) == versionName;
    } catch (_) {
      return false;
    }
  }

  /// 记下已经自动提示过的版本号。
  static Future<void> markShown(String versionName) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_shownVersionKey, versionName);
    } catch (_) {
      // 存不上最多导致下次启动再弹一次，不影响功能
    }
  }

  /// 兼容保留：记录最近一次「成功检查」的时间，设置页/排查用。
  ///
  /// 2026-11-16 起**不再作为是否检查的门槛** —— 启动每次都查，
  /// 是否弹窗改由 [hasShownFor] 按版本号决定。
  static Future<void> markChecked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_lastCheckKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      // 存不上不影响本次检查
    }
  }

  /// 最近一次检查时间（毫秒），没有则 0。仅供排查显示。
  static Future<int> lastCheckedAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(_lastCheckKey) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// 记下「用户点了稍后、但还没更新」的版本号。
  ///
  /// 先改信号再落盘：红点要立刻亮，不能等一次 IO。
  static Future<void> markPending(String versionName) async {
    pending.value = versionName;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_pendingVersionKey, versionName);
    } catch (_) {
      // 存不上最多是入口少一个标记，不影响更新本身
    }
  }

  /// 待更新版本号。空串表示没有（已是最新、或从没点过稍后）。
  static Future<String> pendingVersion() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_pendingVersionKey) ?? '';
    } catch (_) {
      return '';
    }
  }

  /// 已经是最新、或用户装完新版后清掉标记。
  static Future<void> clearPending() async {
    pending.value = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_pendingVersionKey);
    } catch (_) {
      // 同上
    }
  }

  /// 冷启动时把盘里的待更新版本号灌进 [pending]。
  ///
  /// 必须在 `runApp` 之前调：晚一步，第一帧画出来的齿轮和「关于」行
  /// 就是没有红点的，等 IO 回来再补一次亮起，看着像闪了一下。
  static Future<void> bootstrap() async {
    pending.value = await pendingVersion();
  }
}
