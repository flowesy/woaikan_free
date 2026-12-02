import '../../core/api_client.dart';
import 'chat_models.dart';

/// 私信 HTTP 接口。
///
/// 只承担「列表 / 历史 / 签票 / 拉黑」这类一次性请求。
/// 消息收发与撤回走 WebSocket（见 chat_ws.dart）——WS 断了才会回落到这里的 send/recall。
class ChatApi {
  /// 会话列表。before 传上一页最后一条的 lastMsgId。
  static Future<List<ChatConversation>> conversations({
    int before = 0,
    int limit = 20,
  }) async {
    final q = StringBuffer('/chat/conversations?limit=$limit');
    if (before > 0) q.write('&before=$before');
    final data = await ApiClient.get(q.toString());
    final list = (data?['conversations'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => ChatConversation.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  /// 打开与某人的会话，幂等：已存在返回旧的。
  static Future<ChatConversation> open(int peerId) async {
    final data = await ApiClient.post('/chat/conversations', {'peerId': peerId});
    final j = (data?['conversation'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ChatConversation.fromJson(j);
  }

  /// 消息。before 上翻历史，after 拉增量，两者互斥。
  static Future<List<ChatMessage>> messages(
    int convId, {
    int before = 0,
    int after = 0,
    int limit = 30,
  }) async {
    final q = StringBuffer('/chat/conversations/$convId/messages?limit=$limit');
    if (after > 0) {
      q.write('&after=$after');
    } else if (before > 0) {
      q.write('&before=$before');
    }
    final data = await ApiClient.get(q.toString());
    final list = (data?['messages'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => ChatMessage.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  static Future<int> unread() async {
    final data = await ApiClient.get('/chat/unread');
    return (data?['unread'] as num?)?.toInt() ?? 0;
  }

  static Future<void> read(int convId) async {
    await ApiClient.post('/chat/conversations/$convId/read', const {});
  }

  static Future<void> delete(int convId) async {
    await ApiClient.post('/chat/conversations/$convId/delete', const {});
  }

  static Future<ChatMessage> recall(int msgId) async {
    final data = await ApiClient.post('/chat/messages/$msgId/recall', const {});
    final j = (data?['message'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ChatMessage.fromJson(j);
  }

  /// HTTP 发消息。只在 WebSocket 没连上时用，正常路径走 WS。
  static Future<ChatMessage> send({
    required int conversationId,
    required String msgType,
    String content = '',
    String objectKey = '',
    int width = 0,
    int height = 0,
    String clientMsgId = '',
  }) async {
    final data = await ApiClient.post('/chat/messages', {
      'conversationId': conversationId,
      'msgType': msgType,
      'content': content,
      'objectKey': objectKey,
      'width': width,
      'height': height,
      'clientMsgId': clientMsgId,
    });
    final j = (data?['message'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ChatMessage.fromJson(j);
  }

  static Future<void> block(int userId) async {
    await ApiClient.post('/chat/users/$userId/block', const {});
  }

  static Future<void> unblock(int userId) async {
    await ApiClient.post('/chat/users/$userId/unblock', const {});
  }

  /// 我拉黑的人。一次取完，服务端上限 500 条，不分页。
  ///
  /// 只返回「我拉黑的」方向：被谁拉黑不告诉本人，那是用来报复的信息。
  static Future<List<ChatBlocked>> blocks() async {
    final data = await ApiClient.get('/chat/blocks');
    final list = (data?['blocks'] as List?) ?? const [];
    return list
        .whereType<Map>()
        .map((e) => ChatBlocked.fromJson(e.cast<String, dynamic>()))
        .toList();
  }

  /// 图片上传票。目录由服务端 CHAT_UPLOAD_DIR 决定，客户端不关心。
  static Future<ChatTicket> ticket({required String ext, required int size}) async {
    final data = await ApiClient.post('/chat/media/ticket', {'ext': ext, 'size': size});
    return ChatTicket.fromJson(data ?? const {});
  }
}
