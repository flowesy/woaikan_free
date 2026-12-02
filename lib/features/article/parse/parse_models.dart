/// 发布解析的数据模型。
///
/// 解析全在 App 端完成：从后端拿一个 API 地址 → 拼上从分享口令里抠出的
/// https 链接 → 请求 → 从返回里认出图片/视频地址。
///
/// 后端不解析、不下载、不转码（需求方 2026-11-16 定的口径）。
library;

/// 归一化后的解析结果。
class ParsedMedia {
  const ParsedMedia({
    required this.kind,
    required this.title,
    this.videoUrl = '',
    this.imageUrls = const [],
    this.raw = '',
  });

  /// image_text = 图文（多张图），video = 单个视频。
  final String kind;
  bool get isImage => kind == 'image_text';
  bool get isVideo => kind == 'video';

  /// 从解析结果或分享口令里抠出来的标题，自动填到发布页标题框。
  final String title;

  final String videoUrl;
  final List<String> imageUrls;

  /// 第三方原始返回，仅用于排查「为什么没认出媒体」。
  final String raw;

  int get imageCount => imageUrls.length;
}

/// 解析失败的可展示错误。
class ParseException implements Exception {
  ParseException(this.message);
  final String message;

  @override
  String toString() => message;
}
