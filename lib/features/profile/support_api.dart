import '../../core/api_client.dart';

/// 客服名片。只三个字段：点进去开私信要 `id`，列表要显示人和头像。
class SupportAdmin {
  const SupportAdmin({
    required this.id,
    required this.nickname,
    this.avatarUrl = '',
  });

  final int id;
  final String nickname;
  final String avatarUrl;

  factory SupportAdmin.fromJson(Map<String, dynamic> j) => SupportAdmin(
        id: (j['id'] as num?)?.toInt() ?? 0,
        nickname: (j['nickname'] ?? '') as String,
        avatarUrl: (j['avatarUrl'] ?? '') as String,
      );
}

/// 客服与反馈用到的接口。
///
/// 只有一个：管理员列表。邮箱和群链接是写死的常量，不走接口——
/// 项目还在开发期，为它们加一个配置接口不划算（见协作规则 §五之三）。
class SupportApi {
  SupportApi._();

  /// 管理员列表。失败直接抛给调用方，页面据此整块不显示。
  ///
  /// 顺手把 `id <= 0` 或没昵称的脏数据滤掉：这类行点进去开不了会话，
  /// 显示出来只是给用户一个点不动的条目。
  static Future<List<SupportAdmin>> admins() async {
    final d = await ApiClient.get('/usr/admins');
    final list = (d?['admins'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => SupportAdmin.fromJson(e.cast<String, dynamic>()))
        .where((a) => a.id > 0 && a.nickname.isNotEmpty)
        .toList(growable: false);
  }
}
