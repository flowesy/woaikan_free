import 'package:flutter/services.dart';

/// QQ 登录返回的最小凭据集。
///
/// 注意：这里的 [openid] **只是客户端自报的**，不能作为登录依据。
/// 服务端会拿 [accessToken] 用 AppKey 再向 QQ 复核一次并自己取 openid，
/// 两边不一致时服务端直接拒绝。见 `GoAiKanHd/internal/usr/qq.go`。
class QqToken {
  const QqToken({
    required this.accessToken,
    required this.openid,
    required this.expiresIn,
  });

  final String accessToken;
  final String openid;

  /// QQ 侧的 access_token 有效期（秒），仅用于日志与排查，不参与业务判断。
  final int expiresIn;

  static QqToken? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final String token = (raw['accessToken'] as String?) ?? '';
    final String openid = (raw['openid'] as String?) ?? '';
    if (token.isEmpty || openid.isEmpty) return null;
    return QqToken(
      accessToken: token,
      openid: openid,
      expiresIn: (raw['expiresIn'] as num?)?.toInt() ?? 0,
    );
  }
}

/// QQ 授权失败原因，直接对应原生侧的 error code。
enum QqAuthFailure {
  /// 用户在 QQ 授权页点了取消。
  cancelled,

  /// 手机上没装 QQ / TIM。
  notInstalled,

  /// 上一次授权还没结束就再点了一次。
  busy,

  /// QQ 侧返回错误（未授权、版本过低、网络等）。
  qqError,

  /// 回调回来了但没带 access_token / openid。
  noToken,

  /// SDK 初始化或调用直接抛异常（多半是 AppID、scheme、jar 配置问题）。
  sdkError,

  /// 返回体解析失败。
  parseFailed,

  /// 等太久没回调（授权页卡住、QQ 被杀、结果没转回来）。
  timeout,

  /// 其它未归类错误。
  unknown,
}

class QqAuthException implements Exception {
  const QqAuthException(this.failure, this.message, [this.detail]);

  final QqAuthFailure failure;
  final String message;
  final Object? detail;

  /// 用户主动取消不该弹错误提示，由调用方判断后静默。
  bool get isCancelled => failure == QqAuthFailure.cancelled;

  @override
  String toString() => 'QqAuthException($failure): $message';
}

/// QQ 互联登录的原生通道。
///
/// 为什么没有纯 Dart 实现：QQ 互联的移动应用只提供 Android SDK，
/// Web 端 OAuth 只对「网站应用」开放，移动应用走不了。
class QqAuth {
  const QqAuth._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.woaikan/qq_auth',
  );

  /// 一次授权最多等多久。
  ///
  /// 原生侧也有兜底（`QqAuth.kt` 的 `PENDING_TIMEOUT_MS` = 60 秒，比这里短）：
  /// 这里管「用户看到什么」，原生管「能不能重来」。必须原生更短，
  /// 否则用户超时后再点还会被 BUSY 挡一次。
  static const Duration loginTimeout = Duration(seconds: 75);

  /// 手机上是否装了 QQ 或 TIM。
  ///
  /// 没装时按需求定「提示未安装 QQ」，不降级到网页授权。
  static Future<bool> isInstalled() async {
    try {
      return (await _channel.invokeMethod<bool>('isInstalled')) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 拉起 QQ 授权。成功返回凭据；取消或失败抛 [QqAuthException]。
  static Future<QqToken> login() async {
    try {
      final Object? raw = await _channel
          .invokeMethod<Object?>('login')
          .timeout(
            loginTimeout,
            onTimeout: () => throw const QqAuthException(
              QqAuthFailure.timeout,
              'QQ 授权超时了，请重试',
            ),
          );
      final QqToken? token = QqToken.fromMap(raw);
      if (token == null) {
        throw const QqAuthException(QqAuthFailure.noToken, '没有拿到 QQ 授权信息，请重试');
      }
      return token;
    } on PlatformException catch (e) {
      throw QqAuthException(
        _mapCode(e.code),
        e.message ?? 'QQ 授权失败',
        e.details,
      );
    } on MissingPluginException {
      throw const QqAuthException(
        QqAuthFailure.sdkError,
        '当前版本不支持 QQ 登录，请更新 App',
      );
    }
  }

  /// 取一次「孤儿结果」：授权完成时如果页面被重建，结果会暂存在原生侧。
  /// 进登录页时调一次即可，平时返回 null。
  static Future<QqToken?> consumePending() async {
    try {
      return QqToken.fromMap(
        await _channel.invokeMethod<Object?>('consumePending'),
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static QqAuthFailure _mapCode(String code) {
    switch (code) {
      case 'CANCELLED':
        return QqAuthFailure.cancelled;
      case 'BUSY':
        return QqAuthFailure.busy;
      case 'QQ_ERROR':
        return QqAuthFailure.qqError;
      case 'NO_TOKEN':
        return QqAuthFailure.noToken;
      case 'SDK_ERROR':
        return QqAuthFailure.sdkError;
      case 'PARSE_FAILED':
        return QqAuthFailure.parseFailed;
      default:
        return QqAuthFailure.unknown;
    }
  }
}
