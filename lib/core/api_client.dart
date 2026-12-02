import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

// 地址常量统一在 lib/api_config.dart，本文件只做 HTTP 调用。
import '../api_config.dart';

/// 接口错误。message 直接来自服务端，已经是可展示的中文。
class ApiException implements Exception {
  ApiException(this.code, this.message, this.status);

  final String code;
  final String message;
  final int status;

  bool get isUnauthorized => status == 401;

  @override
  String toString() => message;
}

/// 极简 HTTP 客户端。
///
/// 只做了三件事：拼地址、带 token、401 自动刷新一次。
/// 没有引入 dio —— 目前的需求用不上拦截器体系。
class ApiClient {
  ApiClient._();

  /// 由 AuthStore 注册，返回当前 access token。
  static Future<String?> Function()? tokenProvider;

  /// 由 AuthStore 注册，尝试刷新令牌。返回 true 表示可以重试。
  static Future<bool> Function()? refreshHandler;

  static const Duration _timeout = Duration(seconds: 15);

  /// 全进程共用一个 HTTP 客户端。
  ///
  /// 2026-11-23 修：此前是每次请求 `http.Client()` 新建一个、而且从不 close，
  /// 等于每个请求都重做一次 TCP + TLS 握手。手机上单个握手 300~800ms，
  /// 点开评论区要等 1 秒多、楼中楼更久，就是这么来的——不是数据库慢，
  /// 也不是索引问题（当时 article_comments 只有 10 行）。
  /// 共用一个客户端后连接会被复用，第二个请求起只剩纯 RTT。
  ///
  /// 不 close 是刻意的：它和进程同生命周期，关掉反而会让后续请求重建连接。
  static final http.Client _client = http.Client();

  static Future<Map<String, dynamic>?> get(
    String path, {
    bool allowRefresh = true,
  }) {
    return _send('GET', path, null, allowRefresh: allowRefresh);
  }

  static Future<Map<String, dynamic>?> post(
    String path,
    Map<String, dynamic> body, {
    bool allowRefresh = true,
  }) {
    return _send('POST', path, body, allowRefresh: allowRefresh);
  }

  /// 删除。目前只有「删自己的评论」在用。
  static Future<Map<String, dynamic>?> delete(
    String path, {
    bool allowRefresh = true,
  }) {
    return _send('DELETE', path, null, allowRefresh: allowRefresh);
  }

  static Future<Map<String, dynamic>?> _send(
    String method,
    String path,
    Map<String, dynamic>? body, {
    required bool allowRefresh,
    bool isRetry = false,
  }) async {
    final token = await tokenProvider?.call();
    final uri = Uri.parse(ApiConfig.baseUrl + path);

    final headers = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
      // 服务端用它归类「登录设备」
      'X-Device': Platform.isAndroid ? 'Android' : 'other',
      // 本机版本。服务端日志里能据此分辨「是哪个版本的 App 在报错」——
      // 没有它，只能靠用户口述「我装的是最新的」，而最新是哪一版没人知道。
      // 与后台概览的「App 线上版本」对不上时，说明用户装的是旧包。
      'X-Client-Version': '${ApiConfig.versionLabel}(${ApiConfig.versionCode})',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };

    http.Response res;
    try {
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) {
        request.body = jsonEncode(body);
      }
      final streamed = await _client.send(request).timeout(_timeout);
      res = await http.Response.fromStream(streamed);
    } on SocketException {
      throw ApiException('NETWORK', '网络连接失败，请检查网络后重试', 0);
    } on TimeoutException {
      throw ApiException('TIMEOUT', '请求超时，请稍后重试', 0);
    } on HttpException {
      throw ApiException('NETWORK', '网络异常，请稍后重试', 0);
    }

    // 401 先尝试刷新一次。刷新失败不在这里抛，交给调用方按未登录处理。
    if (res.statusCode == 401 && allowRefresh && !isRetry) {
      final refreshed = await refreshHandler?.call() ?? false;
      if (refreshed) {
        return _send(
          method,
          path,
          body,
          allowRefresh: allowRefresh,
          isRetry: true,
        );
      }
    }

    Map<String, dynamic> envelope;
    try {
      envelope = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException(
        'BAD_RESPONSE',
        '服务端返回异常（HTTP ${res.statusCode}）',
        res.statusCode,
      );
    }

    final code = envelope['code'] as String? ?? 'UNKNOWN';
    if (code == 'OK') {
      final data = envelope['data'];
      if (data == null) return null;
      return data as Map<String, dynamic>;
    }

    throw ApiException(
      code,
      envelope['message'] as String? ?? '请求失败',
      res.statusCode,
    );
  }
}
