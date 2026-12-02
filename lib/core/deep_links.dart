import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

import 'invite_pending.dart';

/// 深链入口。两类链接：
///
/// - `aikan://invite/{code}` / `aikan://open?code={code}` /
///   `https://share.example.com/i/{code}` → 邀请码交给 [InvitePending]。
/// - `aikan://post/{id}` / `https://share.example.com/post/{id}`
///   → 帖子编号交给 [pendingPost]，由 `MainShell` 挂载后跳转。
///
/// 为什么邀请需要它：直装 APK 没有安装来源，浏览器与 App 之间原本只有剪贴板
/// 一条通道。App Links / 自定义 scheme 能在「已经装了 App」时把码直接带进来，
/// 剪贴板只作为兜底，归因成功率才不依赖用户有没有点那一下。
///
/// 这里只解析、只落值，**不开页面**——深链可能在首帧之前就到了，
/// 那时还没有 Navigator 可用。
class DeepLinks {
  DeepLinks._();

  static final AppLinks _links = AppLinks();
  static StreamSubscription<Uri>? _sub;

  /// 深链要打开的帖子编号。`MainShell` 挂载后取走并清空。
  ///
  /// 用 [ValueNotifier] 而不是 Stream：冷启动这一次写入发生在任何订阅者
  /// 存在之前（[init] 跑在 `runApp` 之前），广播流会把它丢掉。
  static final ValueNotifier<int?> pendingPost = ValueNotifier<int?>(null);

  /// 在 `main()` 里调用一次。
  ///
  /// 冷启动用 `getInitialLink()` 取启动参数；热启动靠 `uriLinkStream`。
  /// 两者都失败不影响 App 启动，剪贴板兜底仍然在。
  static Future<void> init() async {
    try {
      final initial = await _links.getInitialLink();
      if (initial != null) _handle(initial);
    } catch (_) {
      // 部分机型/桌面端没有 initial link，忽略即可。
    }
    _sub ??= _links.uriLinkStream.listen(
      _handle,
      onError: (_) {
        // 流的错误不往上抛：深链失败最多是少一次归因、少开一页。
      },
    );
  }

  static void _handle(Uri uri) {
    // 帖子链接可能同时带着邀请码（`/post/31?inv=10299`），两件事都要做，
    // 所以这里不能像以前那样取到码就 return。
    final postId = postIdFromUri(uri);
    if (postId != null) pendingPost.value = postId;

    final code = codeFromUri(uri);
    if (code == null) return;
    unawaited(InvitePending.receiveLink(code));
  }

  /// 从 URI 里取邀请码。认不出返回 null。
  ///
  /// 支持四种写法：
  ///   · `aikan://invite/10105`
  ///   · `aikan://open?code=10105`
  ///   · `https://share.example.com/i/10105`
  ///   · `https://share.example.com/post/31?inv=10105`（分享帖子时顺带带码）
  ///
  /// 会员码从 10101 起是 5 位，靓号 1–4 位，所以只校验「纯数字且不超过 9 位」，
  /// 不能按 6 位硬校验（与 `InvitePage` 的手动输入保持同一口径）。
  static String? codeFromUri(Uri uri) {
    String? raw;

    if (uri.scheme == 'aikan') {
      if (uri.host == 'invite' && uri.pathSegments.isNotEmpty) {
        raw = uri.pathSegments.first;
      } else if (uri.host == 'open') {
        raw = uri.queryParameters['code'];
      }
    } else if ((uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host == 'share.example.com' &&
        uri.pathSegments.length >= 2) {
      final head = uri.pathSegments.first;
      if (head == 'i') {
        raw = uri.pathSegments[1];
      } else if (head == 'post') {
        raw = uri.queryParameters['inv'];
      }
    }

    final code = (raw ?? '').trim();
    if (!RegExp(r'^\d{1,9}$').hasMatch(code)) return null;
    return code;
  }

  /// 从 URI 里取要打开的帖子编号。认不出返回 null。
  ///
  /// 支持两种写法：
  ///   · `aikan://post/31`
  ///   · `https://share.example.com/post/31`
  ///
  /// 只认正整数：`aikan://post/` 这种缺编号的一律当没收到。
  static int? postIdFromUri(Uri uri) {
    String? raw;

    if (uri.scheme == 'aikan') {
      if (uri.host == 'post' && uri.pathSegments.isNotEmpty) {
        raw = uri.pathSegments.first;
      }
    } else if ((uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host == 'share.example.com' &&
        uri.pathSegments.length >= 2 &&
        uri.pathSegments.first == 'post') {
      raw = uri.pathSegments[1];
    }

    final id = int.tryParse((raw ?? '').trim());
    if (id == null || id <= 0) return null;
    return id;
  }
}
