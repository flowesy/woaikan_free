import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../api_config.dart';
import '../../core/api_client.dart';

/// 私信 WebSocket 长连接（全 App 一条）。
///
/// 三件事：连接（带 Authorization 头）、每 20 秒心跳、断开后指数退避重连。
/// 重连成功后由调用方补拉一次——那一步不在这里做，因为补拉要按当前打开的会话决定。
///
/// 只推不收业务逻辑：收到的每一帧原样丢给 [frames]，由聊天页决定怎么处理。
class ChatWs {
  ChatWs._();
  static final ChatWs instance = ChatWs._();

  WebSocketChannel? _ch;
  StreamSubscription<dynamic>? _sub;
  Timer? _ping;
  Timer? _retry;
  int _attempt = 0;
  bool _want = false;

  final _frames = StreamController<Map<String, dynamic>>.broadcast();
  final _status = ValueNotifier<bool>(false);

  Stream<Map<String, dynamic>> get frames => _frames.stream;

  /// 连接状态，聊天页顶部据此显示「连接中…」。
  ValueListenable<bool> get connected => _status;

  String get _url {
    var host = ApiConfig.host;
    if (host.startsWith('https://')) {
      host = 'wss://${host.substring(8)}';
    } else if (host.startsWith('http://')) {
      host = 'ws://${host.substring(7)}';
    }
    return '$host/api/v1/chat/ws';
  }

  /// 单元 / Widget 测试里置 false：测试环境没有真实网络，
  /// 连接失败会留下一个一直 pending 的重连定时器，把整个测试挂住。
  static bool enabled = true;

  /// 断线后重新连上的回调。
  ///
  /// 重连只把管道接上，**不会补数据**：断线那几分钟里对方发的消息
  /// 服务端已经推过了，不会重推。所以必须由这一层通知上层去拉一次。
  /// 2026-11-21 之前这里只留了注释、没人注册，等于断线即丢消息。
  void Function()? onReconnected;

  /// 登录后调用。重复调用安全。
  void start() {
    if (!enabled) return;
    _want = true;
    _attempt = 0;
    _connect();
  }

  /// 退出登录或 App 退到后台时调用，不再重连。
  void stop() {
    _want = false;
    _retry?.cancel();
    _retry = null;
    _teardown();
  }

  /// 发一帧。连接不在时返回 false，调用方决定是否走 HTTP 兜底。
  bool send(Map<String, dynamic> frame) {
    final ch = _ch;
    if (ch == null) return false;
    try {
      ch.sink.add(jsonEncode(frame));
      return true;
    } catch (_) {
      _drop();
      return false;
    }
  }

  Future<void> _connect() async {
    if (!_want || _ch != null) return;

    final token = await ApiClient.tokenProvider?.call();
    if (token == null || token.isEmpty) {
      _schedule();
      return;
    }

    try {
      final ch = IOWebSocketChannel.connect(
        Uri.parse(_url),
        headers: {'Authorization': 'Bearer $token'},
      );
      await ch.ready;
      if (!_want) {
        ch.sink.close();
        return;
      }
      // _attempt > 0 说明前面失败过几轮，这次属于「重连」而不是首次连接。
      final wasReconnect = _attempt > 0;
      _ch = ch;
      _attempt = 0;
      _status.value = true;
      _sub = ch.stream.listen(
        _onData,
        onDone: _drop,
        onError: (_) => _drop(),
        cancelOnError: true,
      );
      _ping?.cancel();
      _ping = Timer.periodic(const Duration(seconds: 20), (_) {
        send({'type': 'ping'});
      });
      if (wasReconnect) {
        try {
          onReconnected?.call();
        } catch (_) {
          // 上层回调抛异常不能把连接搞断
        }
      }
    } catch (_) {
      _schedule();
    }
  }

  void _onData(dynamic raw) {
    if (raw is! String) return;
    try {
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        _frames.add(map);
      }
    } catch (_) {
      // 脏帧直接丢，不能让一条坏数据把连接搞断。
    }
  }

  /// 连接断了：清干净再排下一次重连。
  void _drop() {
    _teardown();
    _schedule();
  }

  void _teardown() {
    final ch = _ch;
    _ch = null;
    _sub?.cancel();
    _sub = null;
    _ping?.cancel();
    _ping = null;
    _status.value = false;
    if (ch != null) {
      try {
        ch.sink.close();
      } catch (_) {}
    }
  }

  void _schedule() {
    if (!_want) return;
    _retry?.cancel();
    // 1 → 2 → 4 → 8 → 16 → 30 封顶。网络切换时下一次几乎立刻能连上，
    // 所以不需要额外做「检测到网络恢复就立刻重试」。
    const steps = [1, 2, 4, 8, 16, 30];
    final sec = steps[_attempt.clamp(0, steps.length - 1)];
    _attempt++;
    _retry = Timer(Duration(seconds: sec), _connect);
  }
}
