/// 从分享口令里抠链接、从第三方返回里认媒体。
///
/// 抖音/快手分享的是一整段带汉字的口令，比如：
/// 「8.72 复制打开抖音，看看【XXX的作品】https://v.douyin.com/abcd/ 」
/// 我们要的只有里面那段 https。
library;

import 'dart:convert';

import 'parse_models.dart';

/// 从任意文本里抠出第一个 https 链接。
///
/// 只认 https（需求方给的 API 全是 https，且 Android 9+ 默认禁明文流量）。
/// 边界：中文、空格、常见的中文标点都算链接结束；URL 里的 `?&=` 保留。
String? extractLink(String text) {
  // 非贪婪匹配到第一个分隔符为止。中文和中文标点、空白都会截断。
  final re = RegExp(r'https:\/\/[^\s\u4e00-\u9fa5\u3000-\u303f\uff00-\uffef，。！？；：、【】（）]+');
  final m = re.firstMatch(text);
  if (m == null) return null;
  var link = m.group(0)!;
  // 尾部可能粘一个英文标点（复制时被加上去的），去掉。
  while (link.isNotEmpty && _tailPunct.contains(link.substring(link.length - 1))) {
    link = link.substring(0, link.length - 1);
  }
  return link.isEmpty ? null : link;
}

const String _tailPunct = '.,;:!?)]}\u201d\u2019';

/// 从口令里抠标题：优先取【】之间的文字（抖音口令常见格式）。
String extractTitleFromText(String text) {
  final m = RegExp(r'【([^】]{1,60})】').firstMatch(text);
  if (m == null) return '';
  return m.group(1)!.trim();
}

/// 从第三方返回里认出媒体。
///
/// 兼容三种返回：
///  1. 纯文本 URL（纯视频）
///  2. JSON 里常见字段（照搬 Node 参考项目的候选键思路）
///  3. JSON 里嵌套的数组（如 data.images[0].url）
ParsedMedia parseResponse(String body, {String fallbackTitle = ''}) {
  final raw = body.trim();
  if (raw.isEmpty) throw ParseException('解析返回为空');

  // 1) 纯文本 URL
  if (raw.startsWith('https://') && !raw.startsWith('{')) {
    return ParsedMedia(kind: 'video', title: fallbackTitle, videoUrl: raw, raw: raw);
  }

  Map<String, dynamic> data;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw ParseException('解析返回的格式认不出来');
    }
    data = decoded;
  } on FormatException {
    throw ParseException('解析返回的不是有效数据');
  }

  // 有些接口把真正内容包在 data 里，解开一层（只解一层，避免套娃误判）。
  final inner = data['data'];
  if (inner is Map<String, dynamic>) {
    data = {...data, ...inner};
  }

  final video = _findVideo(data);
  final images = _findImages(data);
  final title = _findTitle(data).isNotEmpty
      ? _findTitle(data)
      : fallbackTitle;

  if (video.isNotEmpty) {
    return ParsedMedia(
      kind: 'video',
      title: title,
      videoUrl: video,
      raw: raw,
    );
  }
  if (images.isNotEmpty) {
    return ParsedMedia(
      kind: 'image_text',
      title: title,
      imageUrls: images.take(9).toList(), // 超过 9 张只留前 9（需求方定的）
      raw: raw,
    );
  }
  throw ParseException('没有认出图片或视频，换一次解析试试');
}

const List<String> _videoKeys = [
  'video', 'play', 'playUrl', 'playurl', 'videoUrl', 'url',
  'downloadUrl', 'playAddr', 'play_addr',
];

const List<String> _imageKeys = [
  'images', 'imageList', 'imageUrls', 'imgUrls', 'picList',
  'urls', 'urlList', 'photo', 'photos',
];

const List<String> _titleKeys = ['title', 'desc', 'text', 'maid', 'caption'];

String _findVideo(Map<String, dynamic> data) {
  for (final key in _videoKeys) {
    final v = _pickStringByKey(data, key);
    if (v.isNotEmpty && v.startsWith('https://')) return v;
  }
  return '';
}

List<String> _findImages(Map<String, dynamic> data) {
  for (final key in _imageKeys) {
    final v = data[key];
    if (v == null) continue;
    final urls = <String>[];
    if (v is List) {
      for (final item in v) {
        final u = _urlFrom(item);
        if (u.isNotEmpty) urls.add(u);
      }
    } else {
      final u = _urlFrom(v);
      if (u.isNotEmpty) urls.add(u);
    }
    if (urls.isNotEmpty) return urls.toSet().toList();
  }
  return const [];
}

String _findTitle(Map<String, dynamic> data) {
  for (final key in _titleKeys) {
    final v = _pickStringByKey(data, key);
    if (v.isNotEmpty) return v.length > 80 ? v.substring(0, 80) : v;
  }
  return '';
}

/// 按 key 找字符串，大小写不敏感（第三方字段名忽大忽小）。
String _pickStringByKey(Map<String, dynamic> data, String key) {
  final lower = key.toLowerCase();
  for (final entry in data.entries) {
    if (entry.key.toLowerCase() == lower) {
      if (entry.value is String) return entry.value as String;
    }
  }
  return '';
}

/// 一个图片项可能是 URL 字符串，也可能是 `{url: ...}` / `{urlList:[...]}`。
String _urlFrom(dynamic item) {
  if (item is String) return item.startsWith('https://') ? item : '';
  if (item is Map<String, dynamic>) {
    for (final key in ['url', 'urlList', 'urls', 'src', 'path']) {
      final v = item[key];
      if (v is String && v.startsWith('https://')) return v;
      if (v is List && v.isNotEmpty && v.first is String) {
        final s = v.first as String;
        if (s.startsWith('https://')) return s;
      }
    }
  }
  return '';
}
