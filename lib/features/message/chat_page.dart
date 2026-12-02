import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import '../../core/album_media.dart';
import '../../core/image_disk_cache.dart';
import '../../core/image_url.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/disk_image.dart';
import '../../widgets/avatar_image.dart';
import '../../widgets/image_viewer_page.dart';
import '../auth/auth_store.dart';
import '../picker/album_picker.dart';
import '../profile/profile_detail_page.dart';
import 'chat_alert.dart';
import 'chat_api.dart';
import 'chat_db.dart';
import 'chat_models.dart';
import 'chat_ws.dart';

/// 一对一聊天页。
///
/// 列表用 `ListView(reverse: true)`：新消息插 index 0 就直接贴在底部，
/// 不需要算 maxScrollExtent、不需要判断「用户是不是在看历史」、
/// 上翻加载更多也不用补偿滚动偏移。这一条省掉五处易错代码。
///
/// 消息主通道是 WebSocket。WS 没连上时，发消息回落到 HTTP POST 一次，
/// 这样即便某个网络环境拦了 WS，功能也不会完全不可用。
class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.conversation});

  final ChatConversation conversation;

  static Route<void> route(ChatConversation c) =>
      MaterialPageRoute(builder: (_) => ChatPage(conversation: c));

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();

  final List<ChatMessage> _msgs = [];
  final Map<String, Timer> _acks = {};

  StreamSubscription<Map<String, dynamic>>? _wsSub;
  bool _loading = true;
  bool _hasMore = true;
  bool _loadingMore = false;
  bool _uploading = false;

  int get _myId => AuthStore.instance.user?.id ?? 0;
  int get _convId => widget.conversation.id;
  ChatPeer get _peer => widget.conversation.peer;

  @override
  void initState() {
    super.initState();
    // 告诉全局提醒层「我正停在这个会话里」：这个会话的新消息不再弹横幅。
    ChatAlert.instance.activeConversationId = _convId;
    ChatAlert.instance.dismiss();
    _boot();
  }

  @override
  void dispose() {
    // 只清自己那一条，别把后来进来那个会话的标记抹掉。
    if (ChatAlert.instance.activeConversationId == _convId) {
      ChatAlert.instance.activeConversationId = null;
    }
    _wsSub?.cancel();
    for (final t in _acks.values) {
      t.cancel();
    }
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    // 直接从个人主页点「私信」进来时，消息页可能还没跑过，这里把库和连接都备好。
    final uid = _myId;
    if (uid > 0) await ChatDb.instance.open(uid);
    // 建目录要 await：cachedFileSync 靠建目录时存的同步引用，没建好会一律当「没缓存」。
    await ImageDiskCache.chat.prepare();
    ChatWs.instance.start();

    // 先读本地：有缓存就立刻显示，不等网络。
    final local = await ChatDb.instance.loadMessages(_convId, limit: 30);
    if (!mounted) return;
    if (local.isNotEmpty) {
      setState(() {
        _msgs
          ..clear()
          ..addAll(local);
        _loading = false;
      });
      _warmImages(local);
    }

    _wsSub = ChatWs.instance.frames.listen(_onFrame);
    await _refresh();
    if (mounted && _loading) setState(() => _loading = false);
    _markRead();
    _resendPending();
  }

  /// 拉最新一页并与本地合并。按 id 去重，本地临时消息（id 为负）保留。
  Future<void> _refresh() async {
    try {
      final server = await ChatApi.messages(_convId, limit: 30);
      if (!mounted) return;
      await ChatDb.instance.upsertMessages(server);

      // 服务端已经有这条 client_msg_id 了，本地那条 id 为负的「发送中」
      // 就是当年双写留下的孤儿：删掉它，否则重进会话又会被读回来变成两条。
      final serverCids = <String>{
        for (final m in server)
          if (m.clientMsgId.isNotEmpty) m.clientMsgId,
      };
      final map = <int, ChatMessage>{};
      for (final m in _msgs) {
        final orphan = m.id <= 0 &&
            m.clientMsgId.isNotEmpty &&
            serverCids.contains(m.clientMsgId);
        if (orphan) {
          await ChatDb.instance.deleteMessage(m.id);
          continue;
        }
        map[m.id] = m;
      }
      for (final m in server) {
        final old = map[m.id];
        map[m.id] = old == null ? m : m.copyWith(localPath: old.localPath);
      }
      final list = map.values.toList()..sort((a, b) => b.id.compareTo(a.id));
      setState(() {
        _msgs
          ..clear()
          ..addAll(list);
      });
      await ChatDb.instance.trim(_convId);
      _warmImages(server);
    } catch (_) {
      // 拉不到就继续用本地那份，不弹错——聊天页弹「网络错误」很打扰。
    }
  }

  Future<void> _loadMore() async {
    if (!_hasMore || _loadingMore || _msgs.isEmpty) return;
    final oldest = _msgs.last.id;
    if (oldest <= 0) return;
    setState(() => _loadingMore = true);
    try {
      final more = await ChatApi.messages(_convId, before: oldest, limit: 30);
      if (!mounted) return;
      if (more.isEmpty) {
        _hasMore = false;
      } else {
        await ChatDb.instance.upsertMessages(more);
        setState(() => _msgs.addAll(more));
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _onFrame(Map<String, dynamic> f) {
    final type = f['type']?.toString();
    final raw = (f['message'] as Map?)?.cast<String, dynamic>();

    switch (type) {
      case 'msg':
        if (raw == null) return;
        final m = ChatMessage.fromJson(raw);
        if (m.conversationId != _convId) return;
        _absorb(m);
      case 'recall':
        if (raw == null) return;
        final m = ChatMessage.fromJson(raw);
        if (m.conversationId != _convId) return;
        _absorb(m);
      case 'ack':
        if (raw == null) return;
        final m = ChatMessage.fromJson(raw);
        final cid = f['clientMsgId']?.toString() ?? m.clientMsgId;
        _acks.remove(cid)?.cancel();
        _absorb(m);
      case 'error':
        final cid = f['clientMsgId']?.toString() ?? '';
        if (cid.isNotEmpty) {
          _acks.remove(cid)?.cancel();
          _markFailed(cid);
        }
        final msg = f['message']?.toString();
        if (msg != null && msg.isNotEmpty && mounted) {
          AppToast.show(context, msg);
        }
    }
  }

  /// 聊天图片落到 `files/chat_img/`，与帖子图片分开，清理时能单独清。
  /// 不预热的话每次进会话都要重新走网络，弱网下一个空白框挂好几秒。
  ///
  /// ⚠️ 预热与显示**必须用同一个地址**（都过 [ImageUrl.chat]）。
  /// 以前两边都用原图：一张 5MB 的照片为了显示 900px 也要整张下，
  /// 超过 8MB 的还被缓存上限直接挡掉，于是「同一张图每次进来都重下」。
  void _warmImages(Iterable<ChatMessage> list) {
    final urls = list
        .where((m) => m.isImage && m.url.isNotEmpty)
        .map((m) => ImageUrl.chat(m.url))
        .toList();
    if (urls.isEmpty) return;
    unawaited(ImageDiskCache.chat.warm(urls));
  }

  /// 统一吸收一条消息（推送 / ack / HTTP 回复都走这里）。
  ///
  /// 2026-11-21 修「发一条变两条、其中一条永远转圈」：
  /// 服务端把 `msg` 帧推给双方（多设备同步），所以自己发完会**先收到自己那条的推送**，
  /// 随后才收到 ack。旧实现里推送按 id 找（找不到就 insert），
  /// ack 按 `client_msg_id` 找 —— 找到的却是刚插进来的那条真消息，
  /// 临时消息（id 为负、localState=sending）从头到尾没人替换，于是一直转圈。
  ///
  /// 现在只有一个入口，规则三条：
  ///  1. 有同 `client_msg_id` 的 sending 临时消息 → 替换它，保留本地图路径；
  ///  2. 有同 id 的真消息 → 就地更新；
  ///  3. 都没有 → 插到最前面。
  Future<void> _absorb(ChatMessage m) async {
    // 1) 自己刚发出去、还没落定的那条（id 为负、状态 sending）：就地替换
    var ti = -1;
    if (m.clientMsgId.isNotEmpty) {
      ti = _msgs.indexWhere((e) =>
          e.id <= 0 && e.localState == 'sending' && e.clientMsgId == m.clientMsgId);
    }

    if (ti >= 0) {
      final temp = _msgs[ti];
      final merged = m.copyWith(localPath: temp.localPath);
      // 删临时行 + 插真行在同一个事务里，库里不会留下两条
      await ChatDb.instance.replaceTemp(temp.id, merged);
      if (!mounted) return;
      setState(() {
        _msgs[ti] = merged;
        // 同一条真消息可能已经被推送插进来过（推送先于 ack 到达），去掉多余那份
        final keep = _msgs[ti];
        _msgs.removeWhere((e) => !identical(e, keep) && e.id == merged.id);
      });
      if (m.isImage) _warmImages([m]);
      return;
    }

    // 2) 已经在列表里的真消息：只更新，不再插一条
    final ri = m.id > 0 ? _msgs.indexWhere((e) => e.id == m.id) : -1;
    if (ri >= 0) {
      final merged = m.copyWith(localPath: _msgs[ri].localPath);
      await ChatDb.instance.upsertMessage(merged);
      if (!mounted) return;
      setState(() => _msgs[ri] = merged);
      if (m.isImage) _warmImages([m]);
      return;
    }

    // 3) 真正的新消息
    await ChatDb.instance.upsertMessage(m);
    if (!mounted) return;
    setState(() => _msgs.insert(0, m));
    _scrollToBottom();
    if (m.isImage) _warmImages([m]);
    // 正在看这个会话，来了新消息就直接标已读。
    if (m.senderId != _myId) _markRead();
  }

  /// 发送失败：只把本地那条临时消息标红，别去碰真正的服务端消息。
  Future<void> _markFailed(String cid) async {
    final i = _msgs.indexWhere((e) => e.id <= 0 && e.clientMsgId == cid);
    if (i < 0) return;
    final m = _msgs[i].copyWith(localState: 'failed');
    await ChatDb.instance.upsertMessage(m);
    if (mounted) setState(() => _msgs[i] = m);
  }

  // ---------- 发送 ----------

  ChatMessage _temp({
    required String msgType,
    String content = '',
    int width = 0,
    int height = 0,
    String localPath = '',
  }) {
    final now = DateTime.now();
    return ChatMessage(
      id: -now.microsecondsSinceEpoch,
      conversationId: _convId,
      senderId: _myId,
      msgType: msgType,
      content: content,
      width: width,
      height: height,
      clientMsgId: '${now.microsecondsSinceEpoch}$_myId',
      createdAt: now.toIso8601String(),
      localState: 'sending',
      localPath: localPath,
    );
  }

  Future<void> _sendText() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    final temp = _temp(msgType: 'text', content: text);
    setState(() => _msgs.insert(0, temp));
    await ChatDb.instance.upsertMessage(temp);
    _scrollToBottom();
    await _dispatch(temp);
  }

  /// 先把消息送出去：优先 WS，WS 没连上就 HTTP 兜底。
  ///
  /// 图片消息的 objectKey 临时存在 content 里——ChatMessage 只有 url 一个字段，
  /// 而 url 是拿来显示完整地址的，塞 key 会污染渲染逻辑。
  Future<void> _dispatch(ChatMessage m) async {
    final frame = <String, dynamic>{
      'type': 'send',
      'conversationId': _convId,
      'msgType': m.msgType,
      'content': m.msgType == 'image' ? '' : m.content,
      'objectKey': m.msgType == 'image' ? m.content : '',
      'width': m.width,
      'height': m.height,
      'clientMsgId': m.clientMsgId,
    };

    if (ChatWs.instance.send(frame)) {
      _acks[m.clientMsgId]?.cancel();
      _acks[m.clientMsgId] = Timer(const Duration(seconds: 8), () {
        _acks.remove(m.clientMsgId);
        _markFailed(m.clientMsgId);
      });
      return;
    }

    try {
      final real = await ChatApi.send(
        conversationId: _convId,
        msgType: m.msgType,
        content: m.msgType == 'image' ? '' : m.content,
        objectKey: m.msgType == 'image' ? m.content : '',
        width: m.width,
        height: m.height,
        clientMsgId: m.clientMsgId,
      );
      await _absorb(real);
    } catch (e) {
      await _markFailed(m.clientMsgId);
      if (mounted) AppToast.show(context, '发送失败，点击红色叹号重试');
    }
  }

  Future<void> _retry(ChatMessage m) async {
    final i = _msgs.indexWhere((e) => e.id == m.id);
    if (i < 0) return;
    final retry = m.copyWith(localState: 'sending');
    await ChatDb.instance.upsertMessage(retry);
    if (mounted) setState(() => _msgs[i] = retry);
    await _dispatch(retry);
  }

  /// App 重启前没发出去的消息，进会话时补发一次。
  Future<void> _resendPending() async {
    final list = await ChatDb.instance.pending();
    for (final m in list) {
      if (m.conversationId != _convId) continue;
      await _dispatch(m);
    }
  }

  /// 一次最多发几张。与发帖对齐（2026-11-21 定）。
  static const int _maxImages = 9;

  /// 私信发图：**和发帖完全同一个入口**——整页自建相册，不是系统文件选择器。
  ///
  /// 2026-11-21 两次踩错：先用了 `ImagePicker(gallery, maxWidth: 1920, quality: 88)`
  /// （相册选择器 + 偷偷压一道），又换成 `ACTION_OPEN_DOCUMENT` 系统文件选择器
  /// （弹的是「最近/安全分享」那种系统页，没有九宫格、不能浏览相册）。
  /// 现在统一走 [AlbumPicker.pickImages]：顶部居中「最近」、左上「取消」、
  /// 走系统相册权限、缩略图网格、横滑多选，和发帖一模一样。
  ///
  /// **图片不压缩、不裁剪**：`ImageSource.read()` 给的就是原图字节。
  Future<void> _pickImage() async {
    if (_uploading) return;
    final sources = await AlbumPicker.pickImages(context, maxCount: _maxImages);
    if (sources.isEmpty) return;
    if (!mounted) return;

    setState(() => _uploading = true);
    var failed = 0;
    try {
      // 串行：一张一张读、传、丢引用。9 张原图同时进内存必然 OOM。
      for (final source in sources) {
        try {
          await _uploadOneImage(source);
        } catch (_) {
          failed++;
        }
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
    if (failed > 0 && mounted) {
      AppToast.show(context, failed == sources.length
          ? '图片发送失败，请重试'
          : '有 $failed 张图片发送失败');
    }
  }

  /// 单张：读原图字节 → 签票 → 直传 COS → 插气泡 → 走 WS 发送。
  Future<void> _uploadOneImage(ImageSource source) async {
    final picked = await source.read();
    if (picked == null || picked.size <= 0) return;

    // ext 已由 AlbumMedia.extOf 归一化成 jpg/jpeg/png/webp，与后端白名单一致
    final ticket = await ChatApi.ticket(ext: picked.ext, size: picked.size);
    final res = await http.put(
      Uri.parse(ticket.putUrl),
      headers: ticket.headers,
      body: picked.bytes,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('上传失败 ${res.statusCode}');
    }

    // 本地留一份临时文件：气泡先读本地，不用等 CDN 回来。
    final dim = await _decodeSize(picked.bytes);
    final localPath = await _cacheLocal(picked);

    final temp = _temp(
      msgType: 'image',
      content: ticket.key,
      width: dim?.$1 ?? 0,
      height: dim?.$2 ?? 0,
      localPath: localPath,
    );
    if (mounted) setState(() => _msgs.insert(0, temp));
    await ChatDb.instance.upsertMessage(temp);
    _scrollToBottom();
    await _dispatch(temp);
  }

  /// 只解码文件头拿宽高，不做整图渲染。宽高要随消息发给对方，
  /// 否则对方那边只能按正方形猜，长图会被裁掉一半。
  Future<(int, int)?> _decodeSize(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (w <= 0 || h <= 0) return null;
      return (w, h);
    } catch (_) {
      return null;
    }
  }

  /// 把原图字节落成临时文件，供气泡本地预览用；落盘失败不影响发送。
  Future<String> _cacheLocal(PickedImage picked) async {
    try {
      final dir = await getTemporaryDirectory();
      final f = File(
        '${dir.path}/wak_chat_${DateTime.now().microsecondsSinceEpoch}.${picked.ext}',
      );
      await f.writeAsBytes(picked.bytes, flush: false);
      return f.path;
    } catch (_) {
      return '';
    }
  }

  Future<void> _markRead() async {
    if (!mounted) return;
    if (ChatWs.instance.send({'type': 'read', 'conversationId': _convId})) {
      chatUnreadTick.value++;
      return;
    }
    try {
      await ChatApi.read(_convId);
      chatUnreadTick.value++;
    } catch (_) {}
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(0,
          duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
    });
  }

  Future<void> _recall(ChatMessage m) async {
    if (m.id <= 0) return;
    final t = m.time;
    if (t != null && DateTime.now().difference(t).inMinutes >= 2) {
      AppToast.show(context, '超过 2 分钟的消息不能撤回');
      return;
    }
    try {
      if (ChatWs.instance.send({'type': 'recall', 'messageId': m.id})) {
        return; // 结果由 recall 帧推回来
      }
      final real = await ChatApi.recall(m.id);
      await _absorb(real);
    } catch (_) {
      if (mounted) AppToast.show(context, '撤回失败，请重试');
    }
  }

  Future<void> _more() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_peer.nickname),
        content: const Text('拉黑后双方都发不出消息。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('拉黑', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ChatApi.block(_peer.id);
      if (!mounted) return;
      await ChatApi.delete(_convId);
      if (!mounted) return;
      await ChatDb.instance.removeConversation(_convId);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) AppToast.show(context, '操作失败，请重试');
    }
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 0,
        title: InkWell(
          onTap: () => Navigator.of(context)
              .push(ProfileDetailPage.route(_peer.id)),
          child: Row(
            children: [
              AvatarImage(
                url: _peer.avatarUrl,
                size: 30,
                name: _peer.nickname,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _peer.nickname,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.more_horiz, size: 22),
            onPressed: _more,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _list()),
          _composer(),
        ],
      ),
    );
  }

  Widget _list() {
    if (_loading && _msgs.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_msgs.isEmpty) {
      return Center(
        child: Text(
          '还没有消息，打个招呼吧',
          style: TextStyle(fontSize: 13, color: AppColors.textTertiary),
        ),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.pixels >= n.metrics.maxScrollExtent - 160) _loadMore();
        return false;
      },
      child: ListView.builder(
        controller: _scroll,
        reverse: true,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        itemCount: _msgs.length,
        itemBuilder: (_, i) => _bubble(_msgs[i], i),
      ),
    );
  }

  Widget _bubble(ChatMessage m, int index) {
    final mine = m.senderId == _myId;
    final older = index + 1 < _msgs.length ? _msgs[index + 1] : null;
    final showTime = _needTime(m, older);

    return Column(
      crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (showTime) _timeLabel(m),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!mine) ...[
                AvatarImage(
                  url: _peer.avatarUrl,
                  size: 26,
                  name: _peer.nickname,
                ),
                const SizedBox(width: 6),
              ],
              if (mine) _status(m),
              Flexible(child: _content(m, mine)),
              if (mine) const SizedBox(width: 6),
              if (!mine) const SizedBox(width: 6),
            ],
          ),
        ),
      ],
    );
  }

  bool _needTime(ChatMessage m, ChatMessage? older) {
    final t = m.time;
    if (t == null) return false;
    if (older == null) return true;
    final p = older.time;
    if (p == null) return true;
    return t.difference(p).inMinutes.abs() >= 5;
  }

  Widget _timeLabel(ChatMessage m) {
    final t = m.time;
    if (t == null) return const SizedBox.shrink();
    final now = DateTime.now();
    String text;
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      text = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    } else {
      text = '${t.month}月${t.day}日 '
          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Text(text,
            style: TextStyle(fontSize: 11, color: AppColors.textTertiary)),
      ),
    );
  }

  Widget _status(ChatMessage m) {
    if (m.sending) {
      return const Padding(
        padding: EdgeInsets.only(right: 6),
        child: SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 1.5),
        ),
      );
    }
    if (m.failed) {
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: GestureDetector(
          onTap: () => _retry(m),
          child: const Icon(Icons.error_outline,
              size: 18, color: AppColors.danger),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _content(ChatMessage m, bool mine) {
    if (m.isRecalled) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          mine ? '你撤回了一条消息' : '对方撤回了一条消息',
          style: TextStyle(fontSize: 12, color: AppColors.textTertiary),
        ),
      );
    }

    if (m.isImage) {
      return GestureDetector(
        onTap: () => _openImage(m),
        onLongPress: mine ? () => _recall(m) : null,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: _image(m),
        ),
      );
    }

    return GestureDetector(
      onLongPress: mine ? () => _recall(m) : null,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.68,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: mine ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(14),
            topRight: const Radius.circular(14),
            bottomLeft: Radius.circular(mine ? 14 : 4),
            bottomRight: Radius.circular(mine ? 4 : 14),
          ),
        ),
        child: Text(
          m.content,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.35,
            color: mine ? Colors.white : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _image(ChatMessage m) {
    final maxW = MediaQuery.sizeOf(context).width * 0.55;
    double w = maxW;
    double h = maxW;
    if (m.width > 0 && m.height > 0) {
      h = (w * m.height / m.width).clamp(maxW * 0.55, maxW * 1.5);
    }

    // 自己刚发的图，先读本地文件，秒出，不用等 CDN。
    final local = m.localPath;
    if (local.isNotEmpty && File(local).existsSync()) {
      return Image.file(
        File(local),
        width: w,
        height: h,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => _remote(m, w, h),
      );
    }
    return _remote(m, w, h);
  }

  Widget _remote(ChatMessage m, double w, double h) {
    if (m.url.isEmpty) {
      return Container(
        width: w,
        height: h,
        color: const Color(0xFFF3F1F9),
        alignment: Alignment.center,
        child: const Icon(Icons.image_outlined, color: Color(0xFFB4B2A9)),
      );
    }
    return AppImage(
      // 900 宽 webp：气泡最大也就屏宽 55%，下原图纯属浪费。
      // 点击看大图走 original()，这里只负责聊天里看得清。
      url: ImageUrl.chat(m.url),
      width: w,
      height: h,
      fit: BoxFit.cover,
      radius: 12,
      diskCache: ImageDiskCache.chat.cachedFileSync,
    );
  }

  /// 点图片看大图：把本会话的图片按「旧 → 新」一起传进去，可左右翻。
  /// 自己刚发的图优先读本地临时文件，不用等 CDN。
  void _openImage(ChatMessage m) {
    final list =
        _msgs.where((e) => e.isImage && !e.isRecalled).toList().reversed.toList();
    if (list.isEmpty) return;
    final i = list.indexWhere((e) => e.id == m.id);
    Navigator.of(context).push(
      ImageViewerPage.route(
        items: [
          // 放大看大图用原图：缩略图放到全屏会糊。
          for (final e in list)
            ViewerItem(url: ImageUrl.original(e.url), localPath: e.localPath),
        ],
        index: i < 0 ? 0 : i,
      ),
    );
  }

  Widget _composer() {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + bottom),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            icon: _uploading
                ? const SizedBox(
                    width: 18, height: 18,
                    child: CircularProgressIndicator(strokeWidth: 1.6))
                : const Icon(Icons.image_outlined, size: 24),
            color: AppColors.textSecondary,
            onPressed: _uploading ? null : _pickImage,
          ),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(maxHeight: 110),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F7),
                borderRadius: BorderRadius.circular(18),
              ),
              child: TextField(
                controller: _input,
                focusNode: _focus,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.newline,
                style: const TextStyle(fontSize: 14.5),
                decoration: const InputDecoration(
                  hintText: '发消息…',
                  hintStyle: TextStyle(fontSize: 14, color: AppColors.textTertiary),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          ListenableBuilder(
            listenable: _input,
            builder: (context, child) {
              final has = _input.text.trim().isNotEmpty;
              return GestureDetector(
                onTap: has ? _sendText : null,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: has ? AppColors.primary : const Color(0xFFE9E7F2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.arrow_upward_rounded,
                      size: 20, color: has ? Colors.white : AppColors.textTertiary),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
