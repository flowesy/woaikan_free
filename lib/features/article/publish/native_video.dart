import 'package:flutter/services.dart';

import '../../../core/api_client.dart';

/// SAF 选出来的一段视频。
///
/// 它只是一张「取件单」：`uri` 是系统给的 content:// 地址，
/// 文件本体还在原来的位置（相册、QQ 下载目录、SD 卡都行），
/// 我们不复制、不缓存、不读进内存。
class PickedVideoFile {
  const PickedVideoFile({
    required this.uri,
    required this.name,
    required this.size,
    required this.mime,
  });

  final String uri;
  final String name;
  final int size;
  final String mime;

  /// 名字里的原始扩展名（小写、不带点），可能为空。
  ///
  /// 必须原样返回、不能在这里「纠错」：如果用户选了 `.avi`，
  /// 我们要能看出来并拒绝，而不是把它悄悄当成 mp4 传上去 ——
  /// 那样服务端会存成一个打不开的帖子，谁也不知道问题出在哪。
  String get rawExt {
    final i = name.lastIndexOf('.');
    if (i <= 0 || i >= name.length - 1) return '';
    return name.substring(i + 1).toLowerCase();
  }

  /// 按 MIME 反推扩展名，只在文件名没有扩展名时兜底。
  String get mimeExt {
    switch (mime) {
      case 'video/quicktime':
        return 'mov';
      case 'video/x-matroska':
        return 'mkv';
      case 'video/mp4':
        return 'mp4';
      default:
        return '';
    }
  }
}

/// 视频元数据 + 自动截出来的封面。
class VideoProbe {
  const VideoProbe({
    required this.width,
    required this.height,
    required this.durationMs,
    required this.coverPath,
    required this.coverWidth,
    required this.coverHeight,
    this.size = 0,
  });

  final int width;
  final int height;
  final int durationMs;

  /// 文件字节数。相册选的视频没有路径，由原生问 ContentResolver 拿；
  /// 0 表示取不到，上层按「未知大小」放行，服务端还有一道校验。
  final int size;

  /// 封面文件路径。截不出来时为空串，发布时封面留空即可。
  final String coverPath;
  final int coverWidth;
  final int coverHeight;
}

/// 视频的原生通道：SAF 选择 + 流式上传。
///
/// 两条通道分工：
///  - `com.example.woaikan/saf`     选文件（ACTION_OPEN_DOCUMENT）、把字节直接 PUT 出去
///  - `com.example.woaikan/thumbnail` 读元数据、截封面（MediaMetadataRetriever）
///
/// 为什么上传要放原生做：Dart 的 `File.openRead()` 只能读文件路径，
/// 而 SAF 给的是 content:// uri，要读它就必须先复制成文件 —— 那正是
/// 我们想省掉的那一份空间。原生侧 `contentResolver.openInputStream(uri)`
/// 可以直接从 SAF 流式读，边读边写进 socket，磁盘上不多一个字节。
class NativeVideo {
  NativeVideo._();

  static const MethodChannel _saf = MethodChannel('com.example.woaikan/saf');
  static const MethodChannel _thumb = MethodChannel('com.example.woaikan/thumbnail');

  /// 服务端白名单与本表必须一致（`UPLOAD_ALLOWED_VIDEO`）。
  static const Set<String> supportedExt = {'mp4', 'mov', 'm4v', 'mkv'};

  static int _seq = 0;
  static bool _handlerReady = false;
  static final Map<String, void Function(double)> _pending =
      <String, void Function(double)>{};

  /// 进度是原生「主动推」上来的，所以通道要双向：Dart 侧也得挂一个 handler。
  static void _ensureHandler() {
    if (_handlerReady) return;
    _handlerReady = true;
    _saf.setMethodCallHandler((call) async {
      if (call.method != 'progress') return null;
      final raw = call.arguments;
      if (raw is! Map) return null;
      final token = raw['token']?.toString() ?? '';
      final cb = _pending[token];
      if (cb == null) return null;
      final total = (raw['total'] as num?)?.toDouble() ?? 0;
      final sent = (raw['sent'] as num?)?.toDouble() ?? 0;
      cb(total <= 0 ? 0 : (sent / total).clamp(0.0, 1.0));
      return null;
    });
  }

  /// 打开系统文件选择器。用户取消返回 null。
  static Future<PickedVideoFile?> pick() async {
    _ensureHandler();
    try {
      final data = await _saf.invokeMapMethod<String, Object?>('pick');
      if (data == null) return null;
      final uri = data['uri']?.toString() ?? '';
      if (uri.isEmpty) return null;
      return PickedVideoFile(
        uri: uri,
        name: data['name']?.toString() ?? '',
        size: (data['size'] as num?)?.toInt() ?? 0,
        mime: data['mime']?.toString() ?? '',
      );
    } on PlatformException catch (e) {
      if (e.code == 'BUSY') return null;
      throw ApiException('PICK_FAILED', e.message ?? '打不开文件选择器', 0);
    }
  }

  /// 读宽高/时长并截封面。失败不抛异常，返回全 0（封面留空也能发）。
  static Future<VideoProbe> probe(String uri, {required String outDir}) async {
    try {
      final data = await _thumb.invokeMapMethod<String, Object?>('probe', {
        'uri': uri,
        'timeMs': 500,
        'maxWidth': 1280,
        'outDir': outDir,
      });
      if (data == null) return _emptyProbe;
      return VideoProbe(
        width: (data['width'] as num?)?.toInt() ?? 0,
        height: (data['height'] as num?)?.toInt() ?? 0,
        durationMs: (data['durationMs'] as num?)?.toInt() ?? 0,
        size: (data['size'] as num?)?.toInt() ?? 0,
        coverPath: data['coverPath']?.toString() ?? '',
        coverWidth: (data['coverWidth'] as num?)?.toInt() ?? 0,
        coverHeight: (data['coverHeight'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return _emptyProbe;
    }
  }

  static const VideoProbe _emptyProbe = VideoProbe(
    width: 0,
    height: 0,
    durationMs: 0,
    coverPath: '',
    coverWidth: 0,
    coverHeight: 0,
  );

  /// 从 SAF uri 直接流式 PUT 到 COS，全程不落盘复制。
  ///
  /// [size] 必须是票上的大小：COS 按 `Content-Length` 校验，
  /// 和实际字节数差一个字节都会在收完之后失败，而不是传之前失败。
  static Future<void> put({
    required String uri,
    required String putUrl,
    required Map<String, String> headers,
    required int size,
    required void Function(double) onProgress,
  }) async {
    _ensureHandler();
    final token = 'u${_seq++}';
    _pending[token] = onProgress;
    try {
      // 用 dynamic 而不是 void：原生侧返回 true，`invokeMethod<void>` 会做一次
      // 类型转换，没必要在这上面赌一次运行期行为。
      await _saf.invokeMethod<dynamic>('put', {
        'uri': uri,
        'putUrl': putUrl,
        'headers': headers,
        'size': size,
        'token': token,
      });
    } on PlatformException catch (e) {
      throw ApiException(_code(e), _message(e), 0);
    } finally {
      _pending.remove(token);
    }
  }

  static String _code(PlatformException e) {
    if (e.code.startsWith('HTTP_')) return 'COS_PUT_FAILED';
    if (e.code == 'PUT_FAILED') return 'COS_PUT_FAILED';
    return e.code;
  }

  static String _message(PlatformException e) {
    final code = e.code;
    if (code == 'HTTP_403' || code == 'HTTP_400') {
      // 预签名 URL 有有效期（视频 120 秒），排队排太久就会过期，
      // 重试会重新签票，所以这里让用户看到「重试」而不是「网络不好」。
      return '上传凭证已失效，请重试';
    }
    if (code.startsWith('HTTP_')) return '对象存储返回 ${code.substring(5)}，请重试';
    return e.message ?? '上传失败，请重试';
  }
}
