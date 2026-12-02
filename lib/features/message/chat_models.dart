/// 私信的数据模型。
///
/// 字段与服务端一一对应，只多两个本地字段：
/// - [ChatMessage.localState] 发出去了没有（sent / sending / failed）
/// - [ChatMessage.localPath] 自己发的图片在手机上的原路径，用于秒显
class ChatPeer {
  const ChatPeer({
    required this.id,
    required this.nickname,
    required this.avatarUrl,
    required this.memberCode,
  });

  final int id;
  final String nickname;
  final String avatarUrl;
  final int memberCode;

  factory ChatPeer.fromJson(Map<String, dynamic> j) => ChatPeer(
        id: (j['id'] as num?)?.toInt() ?? 0,
        nickname: j['nickname']?.toString() ?? '',
        avatarUrl: j['avatarUrl']?.toString() ?? '',
        memberCode: (j['memberCode'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toRow() => {
        'peer_id': id,
        'peer_nickname': nickname,
        'peer_avatar': avatarUrl,
      };

  factory ChatPeer.fromRow(Map<String, dynamic> r) => ChatPeer(
        id: (r['peer_id'] as num?)?.toInt() ?? 0,
        nickname: r['peer_nickname']?.toString() ?? '',
        avatarUrl: r['peer_avatar']?.toString() ?? '',
        memberCode: 0,
      );
}

/// 黑名单里的一行。
///
/// 字段复用 [ChatPeer]：服务端返回的就是「对方 id + 昵称 + 头像 + 会员码」，
/// 与私信对端完全同构，没必要再定义一遍四个一样的字段。
class ChatBlocked {
  const ChatBlocked({required this.peer, required this.blockedAt});

  final ChatPeer peer;

  /// 拉黑时间，已转本地时区。解析不出来就是不显示，不影响列表。
  final DateTime? blockedAt;

  factory ChatBlocked.fromJson(Map<String, dynamic> j) => ChatBlocked(
        peer: ChatPeer.fromJson(j),
        blockedAt:
            DateTime.tryParse(j['blockedAt']?.toString() ?? '')?.toLocal(),
      );
}

/// 会话列表的一行。
class ChatConversation {
  const ChatConversation({
    required this.id,
    required this.peer,
    this.lastMsgId = 0,
    this.preview = '',
    this.lastMsgAt = '',
    this.unread = 0,
  });

  final int id;
  final ChatPeer peer;
  final int lastMsgId;
  final String preview;
  final String lastMsgAt;
  final int unread;

  factory ChatConversation.fromJson(Map<String, dynamic> j) => ChatConversation(
        id: (j['id'] as num?)?.toInt() ?? 0,
        peer: ChatPeer.fromJson(
            (j['peer'] as Map?)?.cast<String, dynamic>() ?? const {}),
        lastMsgId: (j['lastMsgId'] as num?)?.toInt() ?? 0,
        preview: j['preview']?.toString() ?? '',
        lastMsgAt: j['lastMsgAt']?.toString() ?? '',
        unread: (j['unread'] as num?)?.toInt() ?? 0,
      );

  ChatConversation copyWith({int? unread, String? preview, int? lastMsgId, String? lastMsgAt}) =>
      ChatConversation(
        id: id,
        peer: peer,
        lastMsgId: lastMsgId ?? this.lastMsgId,
        preview: preview ?? this.preview,
        lastMsgAt: lastMsgAt ?? this.lastMsgAt,
        unread: unread ?? this.unread,
      );

  Map<String, dynamic> toRow() => {
        'id': id,
        'peer_id': peer.id,
        'peer_nickname': peer.nickname,
        'peer_avatar': peer.avatarUrl,
        'last_msg_id': lastMsgId,
        'preview': preview,
        'last_msg_at': lastMsgAt,
        'unread': unread,
      };

  factory ChatConversation.fromRow(Map<String, dynamic> r) => ChatConversation(
        id: (r['id'] as num?)?.toInt() ?? 0,
        peer: ChatPeer.fromRow(r),
        lastMsgId: (r['last_msg_id'] as num?)?.toInt() ?? 0,
        preview: r['preview']?.toString() ?? '',
        lastMsgAt: r['last_msg_at']?.toString() ?? '',
        unread: (r['unread'] as num?)?.toInt() ?? 0,
      );
}

/// 一条消息。
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.msgType,
    this.content = '',
    this.url = '',
    this.width = 0,
    this.height = 0,
    this.clientMsgId = '',
    this.status = 'normal',
    this.createdAt = '',
    this.localState = 'sent',
    this.localPath = '',
  });

  final int id;
  final int conversationId;
  final int senderId;

  /// text / image
  final String msgType;
  final String content;

  /// 图片地址，服务端拼好的完整 URL。
  final String url;
  final int width;
  final int height;
  final String clientMsgId;

  /// normal / recalled
  final String status;
  final String createdAt;

  /// sent / sending / failed（本地字段）
  final String localState;

  /// 自己发的图片在手机上的原路径（本地字段）
  final String localPath;

  bool get isImage => msgType == 'image';
  bool get isRecalled => status == 'recalled';
  bool get failed => localState == 'failed';
  bool get sending => localState == 'sending';

  DateTime? get time => DateTime.tryParse(createdAt)?.toLocal();

  ChatMessage copyWith({
    int? id,
    String? content,
    String? url,
    String? status,
    String? localState,
    String? localPath,
  }) =>
      ChatMessage(
        id: id ?? this.id,
        conversationId: conversationId,
        senderId: senderId,
        msgType: msgType,
        content: content ?? this.content,
        url: url ?? this.url,
        width: width,
        height: height,
        clientMsgId: clientMsgId,
        status: status ?? this.status,
        createdAt: createdAt,
        localState: localState ?? this.localState,
        localPath: localPath ?? this.localPath,
      );

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: (j['id'] as num?)?.toInt() ?? 0,
        conversationId: (j['conversationId'] as num?)?.toInt() ?? 0,
        senderId: (j['senderId'] as num?)?.toInt() ?? 0,
        msgType: j['msgType']?.toString() ?? 'text',
        content: j['content']?.toString() ?? '',
        url: j['url']?.toString() ?? '',
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
        clientMsgId: j['clientMsgId']?.toString() ?? '',
        status: j['status']?.toString() ?? 'normal',
        createdAt: j['createdAt']?.toString() ?? '',
      );

  Map<String, dynamic> toRow() => {
        'id': id,
        'conversation_id': conversationId,
        'sender_id': senderId,
        'msg_type': msgType,
        'content': content,
        'url': url,
        'width': width,
        'height': height,
        'client_msg_id': clientMsgId,
        'status': status,
        'created_at': createdAt,
        'local_state': localState,
        'local_path': localPath,
      };

  factory ChatMessage.fromRow(Map<String, dynamic> r) => ChatMessage(
        id: (r['id'] as num?)?.toInt() ?? 0,
        conversationId: (r['conversation_id'] as num?)?.toInt() ?? 0,
        senderId: (r['sender_id'] as num?)?.toInt() ?? 0,
        msgType: r['msg_type']?.toString() ?? 'text',
        content: r['content']?.toString() ?? '',
        url: r['url']?.toString() ?? '',
        width: (r['width'] as num?)?.toInt() ?? 0,
        height: (r['height'] as num?)?.toInt() ?? 0,
        clientMsgId: r['client_msg_id']?.toString() ?? '',
        status: r['status']?.toString() ?? 'normal',
        createdAt: r['created_at']?.toString() ?? '',
        localState: r['local_state']?.toString() ?? 'sent',
        localPath: r['local_path']?.toString() ?? '',
      );
}

/// 上传票。
class ChatTicket {
  const ChatTicket({
    required this.key,
    required this.putUrl,
    required this.headers,
  });

  final String key;
  final String putUrl;
  final Map<String, String> headers;

  factory ChatTicket.fromJson(Map<String, dynamic> j) {
    final raw = (j['headers'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ChatTicket(
      key: j['key']?.toString() ?? '',
      putUrl: j['putUrl']?.toString() ?? '',
      headers: raw.map((k, v) => MapEntry(k, v.toString())),
    );
  }
}
