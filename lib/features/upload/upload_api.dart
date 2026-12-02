import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/api_client.dart';
import '../auth/auth_models.dart';

/// 服务端签发的一次性上传票。
///
/// key 由服务端生成（含日期目录 + UUID），客户端不能自己指定路径。
class UploadTicket {
  const UploadTicket({
    required this.key,
    required this.putUrl,
    required this.headers,
    required this.publicUrl,
    required this.expiresIn,
  });

  final String key;
  final String putUrl;
  final Map<String, String> headers;
  final String publicUrl;
  final int expiresIn;

  factory UploadTicket.fromJson(Map<String, dynamic> json) {
    return UploadTicket(
      key: json['key']?.toString() ?? '',
      putUrl: json['putUrl']?.toString() ?? '',
      headers: (json['headers'] as Map<String, dynamic>? ?? const {}).map(
        (k, v) => MapEntry(k, v.toString()),
      ),
      publicUrl: json['publicUrl']?.toString() ?? '',
      expiresIn: (json['expiresIn'] as num?)?.toInt() ?? 60,
    );
  }
}

/// 上传接口。
///
/// 链路：服务端签票 → 客户端 PUT 到 COS 原生域名 → 服务端确认落库。
/// **文件不经过 Go 服务器**，服务器带宽不承担上传流量。
class UploadApi {
  UploadApi._();

  /// 图片类上传票有效期 60 秒（.env 的 UPLOAD_TICKET_TTL_IMAGE）。
  /// 票是在「选完图、裁完图之后」才申请的，翻相册的时间不计入。
  static Future<UploadTicket> avatarTicket({
    required String ext,
    required int size,
  }) async {
    final data = await ApiClient.post('/upload/avatar/ticket', {
      'ext': ext,
      'size': size,
    });
    return UploadTicket.fromJson(data ?? const {});
  }

  /// 直传 COS。
  ///
  /// 刻意不走 ApiClient：它会自动挂 `Authorization: Bearer ...`，
  /// 而 COS 校验的是 URL 里的 q-signature，多一个鉴权头只会添乱。
  /// 签名串里只签了方法与路径，所以这里必须原样带上服务端返回的 headers。
  static Future<void> putObject(UploadTicket ticket, Uint8List bytes) async {
    final res = await http
        .put(Uri.parse(ticket.putUrl), headers: ticket.headers, body: bytes)
        .timeout(const Duration(seconds: 120));

    // COS 的 PUT 成功是 200；部分区域/版本返回 204，两者都算成功。
    if (res.statusCode != 200 && res.statusCode != 204) {
      throw ApiException(
        'COS_PUT_FAILED',
        '图片上传失败（${res.statusCode}），请重试',
        res.statusCode,
      );
    }
  }

  /// 确认上传并落库。返回更新后的完整用户资料。
  static Future<AppUser> avatarCommit(String key) async {
    final data = await ApiClient.post('/upload/avatar/commit', {'key': key});
    return AppUser.fromJson(data ?? const {});
  }

  /// 换头像的完整三步，串在这里给 AuthStore 调。
  static Future<AppUser> uploadAvatar({
    required String ext,
    required Uint8List bytes,
  }) async {
    final ticket = await avatarTicket(ext: ext, size: bytes.lengthInBytes);
    await putObject(ticket, bytes);
    return avatarCommit(ticket.key);
  }

  /// 个人主页背景图上传。
  ///
  /// 与头像完全同一条链路（签票 → 直传 → commit），只换一组接口：
  /// 服务端需要用不同的落库字段，但校验规则一模一样。
  /// 背景图**不做 App 侧裁剪**：显示时按 16:9 cover 裁切，
  /// 上传原图即可；头像才必须裁成 1:1。
  static Future<AppUser> uploadCover({
    required String ext,
    required Uint8List bytes,
  }) async {
    final data = await ApiClient.post('/upload/cover/ticket', {
      'ext': ext,
      'size': bytes.lengthInBytes,
    });
    final ticket = UploadTicket.fromJson(data ?? const {});
    await putObject(ticket, bytes);
    final committed = await ApiClient.post('/upload/cover/commit', {
      'key': ticket.key,
    });
    return AppUser.fromJson(committed ?? const {});
  }
}
