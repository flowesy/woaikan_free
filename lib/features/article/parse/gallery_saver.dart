import 'package:flutter/services.dart';

/// 把 App 缓存里的文件登记到系统相册的 `DCIM/我爱看app/`。
///
/// 只搬登记、不重新下载：文件已经在 `cacheDir/wak_parse/` 里了。
/// 不需要存储权限（MediaStore scoped storage）。
class GallerySaver {
  GallerySaver._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.woaikan/gallery',
  );

  /// 保存一个文件到相册，返回系统里的地址；失败抛 [PlatformException]。
  static Future<String> save(String path, {required bool isVideo}) async {
    final result = await _channel.invokeMethod<String>('save', {
      'path': path,
      'type': isVideo ? 'video' : 'image',
    });
    return result ?? '';
  }
}
