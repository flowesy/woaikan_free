import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/api_client.dart';
import 'parse_models.dart';
import 'parse_util.dart';

/// 发布解析的请求层。
///
/// 两步：
///  1. GET /parse/api —— 后端从 env 的清单里**随机返回一个** API 地址
///  2. GET {api}{link} —— App 用用户自己的网络直接请求第三方解析
///
/// 后端不参与第 2 步：不请求、不下载、不转码。解析失败时用户再点一次，
/// 后端会随机给另一个 API —— 能不能用到好的，看运气（需求方定的口径）。
class ParseApi {
  ParseApi._();

  static const Duration _timeout = Duration(seconds: 20);

  /// 第一步：找后端要一个 API 地址。
  static Future<String> fetchApi() async {
    final data = await ApiClient.get('/parse/api');
    final api = data?['api']?.toString() ?? '';
    if (api.isEmpty) {
      throw ParseException('解析服务暂不可用');
    }
    if (!api.startsWith('https://')) {
      throw ParseException('解析地址不安全，已取消');
    }
    return api;
  }

  /// 第二步：拼链接并请求第三方解析。
  ///
  /// [text] 是用户粘贴的整段口令，里面可能带汉字、符号、emoji。
  /// 先抠出 https 链接，再直接拼到 API 后面 —— 不做 URL 编码：
  /// 参考的解析 API 都是 `?url=` + 明文链接这种拼接方式。
  static Future<ParsedMedia> resolve(String api, String text) async {
    final link = extractLink(text);
    if (link == null) {
      throw ParseException('没有找到链接，请复制完整的分享口令');
    }

    final uri = Uri.parse('$api$link');
    final client = http.Client();
    try {
      final resp = await client.get(uri).timeout(_timeout);
      if (resp.statusCode != 200) {
        throw ParseException('解析失败（${resp.statusCode}），再点一次试试');
      }
      final body = utf8.decode(resp.bodyBytes, allowMalformed: true);
      return parseResponse(
        body,
        fallbackTitle: extractTitleFromText(text),
      );
    } on TimeoutException {
      throw ParseException('解析超时，再点一次试试');
    } on ParseException {
      rethrow;
    } catch (e) {
      throw ParseException('解析失败，再点一次试试');
    } finally {
      client.close();
    }
  }

  /// 一步到位：拿 API + 解析。给 UI 一个简单入口。
  static Future<ParsedMedia> resolveText(String text) async {
    final api = await fetchApi();
    return resolve(api, text);
  }
}
