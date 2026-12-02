/// 新消息提醒：顶部横幅 + 提示音。
///
/// 口径（2026-11-21 晚定，推翻当天早些时候的「只在前台」）：
///  - **只要 App 在运行就提醒**，不再看前台/后台。后台收到时声音照响；
///    横幅画在看不见的窗口里，所以**不启动自动收起**，等回到前台再开始计时，
///    用户切回来正好看见（见 [_pendingVisible]）。
///  - 唯一的例外：**App 可见且正停在该会话里**不提醒——你正在看这个人，
///    还弹一条横幅纯属打扰。App 在后台时上次停在哪个会话不算理由。
///  - 自己发出去的消息不提醒。多设备同步时发送者这一端也会收到同一条推送
///    （服务端刻意不区分发起连接，靠客户端按 id 幂等），不挡住就会自己提醒自己。
///  - 同一个人 5 秒内连发多条，只提醒一次；声音只播一遍。
///  - 声音资源固定为 `assets/sounds/chat_incoming.mp3`，换声音换同名文件即可。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import '../../widgets/avatar_image.dart';
import '../auth/auth_store.dart';
import 'chat_db.dart';
import 'chat_models.dart';
import 'chat_ws.dart';

/// 一条待展示的提醒。
class ChatAlertData {
  const ChatAlertData({
    required this.conversationId,
    required this.preview,
    this.conversation,
    this.title,
  });

  final int conversationId;

  /// 「对方是谁」。本地库里查不到时为 null，横幅退回一句「新消息」。
  final ChatConversation? conversation;

  /// 一行摘要：文本取内容，图片显示 [图片]。
  final String preview;

  /// 直接指定标题。只有「试一下提醒」用得到，正常消息一律从会话对象取。
  final String? title;

  String get nickname {
    final t = title;
    if (t != null && t.isNotEmpty) return t;
    final n = conversation?.peer.nickname ?? '';
    return n.isEmpty ? '新消息' : n;
  }

  String get avatarUrl => conversation?.peer.avatarUrl ?? '';
}

class ChatAlert {
  ChatAlert._();
  static final ChatAlert instance = ChatAlert._();

  /// 开关存这三个键，设置页「消息通知」里的开关读写同一份。
  static const String kPrefBanner = 'wak.notify.chatBanner';
  static const String kPrefSound = 'wak.notify.chatSound';

  /// 底栏未读红点。**不控制收不收消息**，只控制数字画不画。
  static const String kPrefBadge = 'wak.notify.badge';

  /// 红点开关。用 ValueNotifier 而不是普通 bool：
  /// 设置页改完返回时底栏不会重建，必须靠它把变化推过去。
  final ValueNotifier<bool> badgeOn = ValueNotifier<bool>(true);

  /// 当前要展示的提醒。null = 收起。
  final ValueNotifier<ChatAlertData?> current =
      ValueNotifier<ChatAlertData?>(null);

  /// 用户此刻正停在哪个会话里。聊天页 initState 设置、dispose 清空。
  int? activeConversationId;

  bool bannerEnabled = true;
  bool soundEnabled = true;

  Timer? _hide;

  /// WS 订阅。`init()` 里装，单例活到进程结束，不需要取消。
  StreamSubscription<Map<String, dynamic>>? _sub;

  /// 后台收到、还没被用户看到的提醒。
  ///
  /// App 在后台时横幅画在看不见的窗口上，所以那时不启动自动收起，
  /// 挂在这里；一回到前台再开始 3.5 秒计时，用户切回来正好看到。
  bool _pendingVisible = false;

  /// 同一会话的合并窗口。
  int? _lastConvId;
  DateTime? _lastAt;
  static const Duration _mergeWindow = Duration(seconds: 5);

  /// 横幅停留时长。
  static const Duration _visibleFor = Duration(milliseconds: 3500);

  AudioPlayer? _player;

  /// 提示音开关（静态，供测试关闭）。
  ///
  /// Widget / golden 测试里没有 just_audio 的平台实现，创建播放器会抛
  /// `MissingPluginException(disposeAllPlayers)`。与 `ChatWs.enabled`
  /// 同一套做法：测试在 setUpAll 里置 false。
  static bool audioEnabled = true;

  /// 载入开关，并自己订阅 WS 推送。挂在 MainShell 启动时调用一次。
  ///
  /// **订阅放在这里而不是外壳里**：外壳少接一根线，就少一种「红点会变、
  /// 横幅不弹」的故障。2026-11-21 真机就出过这个现象，所以把触发点收进来。
  ///
  /// **订阅必须是第一件事**：之前写成「先 await 读 SharedPreferences，
  /// 再订阅」，那次读取一旦卡住，订阅就永远不建立，比原问题更隐蔽。
  ///
  /// **不在这里创建播放器**：播放器要等第一条消息真到了才建。
  /// 一是启动时不必占资源，二是测试环境没有平台实现，提前建会炸。
  Future<void> init() async {
    _wire();
    try {
      final prefs = await SharedPreferences.getInstance();
      bannerEnabled = prefs.getBool(kPrefBanner) ?? true;
      soundEnabled = prefs.getBool(kPrefSound) ?? true;
      badgeOn.value = prefs.getBool(kPrefBadge) ?? true;
    } catch (_) {
      // 读不到就用默认值（都开）
    }
  }

  void _wire() {
    if (_sub != null) return;
    _sub = ChatWs.instance.frames.listen((f) {
      unawaited(handleFrame(f));
    });
    appForeground.addListener(_onForegroundChanged);
  }

  /// 回到前台：后台攒下的那条提醒现在才让用户看到，计时从这一刻算。
  void _onForegroundChanged() {
    if (!appForeground.value) return;
    if (!_pendingVisible) return;
    if (current.value == null) {
      _pendingVisible = false;
      return;
    }
    _pendingVisible = false;
    _hide?.cancel();
    _hide = Timer(_visibleFor, dismiss);
  }

  /// 设置页改完开关后回写内存，避免要等重启才生效。
  void applyPrefs({bool? banner, bool? sound, bool? badge}) {
    if (banner != null) bannerEnabled = banner;
    if (sound != null) soundEnabled = sound;
    if (badge != null) badgeOn.value = badge;
  }

  /// 处理一帧 WS 推送。只认 `msg`。
  ///
  /// 顺序有讲究：**先挂横幅，再去查昵称头像**。2026-11-21 之前是「先 await
  /// 本地库查会话，再挂横幅」，真机上横幅一次都没出现过 —— 一旦那次查询慢或
  /// 卡住，横幅就永远不出现，而底栏红点照常变，看起来像「提醒功能没做」。
  Future<void> handleFrame(Map<String, dynamic> f) async {
    // 懒挂载：即便 init() 还没跑完（甚至没被调用），提醒这条路也能工作。
    _wire();
    if (f['type']?.toString() != 'msg') return;
    final raw = f['message'];
    if (raw is! Map) return;
    final msg = raw.cast<String, dynamic>();

    final senderId = (msg['senderId'] as num?)?.toInt() ?? 0;
    final convId = (msg['conversationId'] as num?)?.toInt() ?? 0;
    final cid = msg['clientMsgId']?.toString() ?? '';
    final myId = AuthStore.instance.user?.id ?? 0;

    if (convId <= 0) {
      _skip('帧里没有 conversationId');
      return;
    }
    if (senderId > 0 && senderId == myId) {
      // 自己发的（多设备同步会把自己那条推回来）。下面那个 clientMsgId
      // 只用于日志定位，判断依据仍然是 senderId。
      _skip('自己发的 cid=$cid');
      return;
    }
    if (convId == activeConversationId && appForeground.value) {
      // 只有「App 可见、而且正停在这个会话里」才不打扰。
      // App 在后台时你上次停在哪个会话不算理由——那时你根本没在看。
      _skip('正停在该会话 conv=$convId');
      return;
    }
    if (!bannerEnabled && !soundEnabled) {
      _skip('横幅与提示音都关了');
      return;
    }
    if (_isMerged(convId)) {
      _skip('5 秒内同一会话已经提醒过 conv=$convId');
      return;
    }

    final type = msg['msgType']?.toString() ?? 'text';
    final preview = type == 'image'
        ? '[图片]'
        : (msg['content']?.toString() ?? '').replaceAll('\n', ' ').trim();

    _markAlerted(convId);

    if (bannerEnabled) {
      _hide?.cancel();
      current.value = ChatAlertData(
        conversationId: convId,
        preview: preview.isEmpty ? '发来一条消息' : preview,
      );
      // 后台不启动自动收起：横幅此刻不可见，等回前台再计时。
      if (appForeground.value) {
        _hide = Timer(_visibleFor, dismiss);
      } else {
        _pendingVisible = true;
      }
    }
    if (soundEnabled) unawaited(_play());

    // 昵称与头像属于「锦上添花」，查到再补上；查不到就显示「新消息」。
    final conv = await _findConversation(convId);
    if (conv == null) return;
    final cur = current.value;
    if (cur == null || cur.conversationId != convId) return;
    current.value = ChatAlertData(
      conversationId: convId,
      conversation: conv,
      preview: cur.preview,
    );
  }

  /// 不提醒的原因打到 logcat（tag `flutter`），真机上一条命令就能定位。
  void _skip(String why) => debugPrint('[chat] 本次不提醒：$why');

  Future<ChatConversation?> _findConversation(int convId) async {
    try {
      final list = await ChatDb.instance.loadConversations();
      for (final c in list) {
        if (c.id == convId) return c;
      }
    } catch (_) {
      // 本地库没打开或读失败：横幅照样出，只是没有头像昵称
    }
    return null;
  }

  /// 同会话 5 秒内只提醒一次（只读判断，不改状态）。
  bool _isMerged(int convId) {
    final last = _lastAt;
    if (_lastConvId != convId || last == null) return false;
    return DateTime.now().difference(last) < _mergeWindow;
  }

  /// 真提醒过一次才记账。之前是先记账再判断，横幅被关掉时
  /// 紧接着那条也会被一起吞掉。
  void _markAlerted(int convId) {
    _lastConvId = convId;
    _lastAt = DateTime.now();
  }

  Future<void> _play() async {
    if (!audioEnabled) return;
    final p = await _ensurePlayer();
    if (p == null) return;
    try {
      await p.seek(Duration.zero);
      await p.play();
    } catch (_) {
      // 播放失败静默：提示音不是关键路径
    }
  }

  /// 首次播放才建播放器并加载资源；之后复用同一个实例。
  Future<AudioPlayer?> _ensurePlayer() async {
    final cached = _player;
    if (cached != null) return cached;
    try {
      // handleInterruptions: false —— 不申请音频焦点，只在别人的音乐上叠一声。
      // 默认行为会让正在放歌的用户被我们打断，为一个提示音不值当。
      final p = AudioPlayer(handleInterruptions: false);
      await p.setAsset('assets/sounds/chat_incoming.mp3');
      await p.setVolume(0.5);
      _player = p;
      return p;
    } catch (_) {
      // 音频不可用不影响文字提醒
      return null;
    }
  }

  void dismiss() {
    _hide?.cancel();
    _hide = null;
    _pendingVisible = false;
    current.value = null;
  }

  /// 用户点了横幅：收起并进会话。
  void consume() => dismiss();

  /// 设置页「试一下提醒」：本地造一条，不走网络、不走 WS。
  ///
  /// 返回 false 表示两个开关都关着，什么都没发生（调用方据此提示用户）。
  /// 它的价值是把「不弹」拆成两半：点它能弹 = 代码没问题，问题在链路；
  /// 点它也不弹 = 代码问题。以后不用再靠两台手机排除。
  bool preview() {
    _wire();
    if (!bannerEnabled && !soundEnabled) return false;
    if (bannerEnabled) {
      _hide?.cancel();
      current.value = const ChatAlertData(
        conversationId: -1,
        preview: '这是一条测试提醒，点一下就能进会话',
        title: '小爱看',
      );
      if (appForeground.value) {
        _hide = Timer(_visibleFor, dismiss);
      } else {
        _pendingVisible = true;
      }
    }
    if (soundEnabled) unawaited(_play());
    return true;
  }
}

/// 顶部横幅。挂在 MainShell 的 Stack 里，永远在页面之上。
class ChatAlertBanner extends StatefulWidget {
  const ChatAlertBanner({super.key, required this.onOpen});

  /// 点横幅进会话。会话对象可能为 null（本地库查不到），由调用方兜底。
  final void Function(ChatAlertData data) onOpen;

  @override
  State<ChatAlertBanner> createState() => _ChatAlertBannerState();
}

class _ChatAlertBannerState extends State<ChatAlertBanner> {
  ChatAlertData? _last;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    ChatAlert.instance.current.addListener(_onChange);
  }

  @override
  void dispose() {
    ChatAlert.instance.current.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    final v = ChatAlert.instance.current.value;
    if (v != null) _last = v;
    if (!mounted) return;
    setState(() => _visible = v != null);
  }

  @override
  Widget build(BuildContext context) {
    final data = _last;
    return IgnorePointer(
      ignoring: !_visible,
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : const Offset(0, -1.1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: _visible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: data == null ? const SizedBox.shrink() : _card(context, data),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, ChatAlertData data) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          elevation: 6,
          shadowColor: Colors.black.withValues(alpha: 0.12),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => widget.onOpen(data),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  _avatar(data),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          data.nickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          data.preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: ChatAlert.instance.dismiss,
                    behavior: HitTestBehavior.opaque,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(
                        Icons.close,
                        size: 16,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _avatar(ChatAlertData data) {
    // 这里必须是「别人的头像」那套（AvatarImage）：UserAvatar 渲染的是
    // 全 App 唯一的「自己头像」槽，拿它画对方头像会把自己头像顶掉。
    return AvatarImage(
      url: data.avatarUrl,
      size: 36,
      name: data.nickname,
    );
  }
}
