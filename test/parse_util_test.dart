import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/features/article/parse/parse_models.dart';
import 'package:woaikan/features/article/parse/parse_util.dart';

void main() {
  test('从抖音口令抠出 https 链接，忽略汉字符号', () {
    final text = '8.72 复制打开抖音，看看【小明的作品】https://v.douyin.com/abc123/ 嘿嘿';
    expect(extractLink(text), 'https://v.douyin.com/abc123/');
  });

  test('从快手口令抠链接', () {
    final text = '【快手】我在快手发现一个视频 https://v.kuaishou.com/xyz 快来看';
    expect(extractLink(text), 'https://v.kuaishou.com/xyz');
  });

  test('没有链接时返回 null', () {
    expect(extractLink('这是一段没有链接的口令'), isNull);
  });

  test('抠标题', () {
    expect(extractTitleFromText('看看【小明的作品】https://x'), '小明的作品');
  });

  test('解析纯文本视频 URL', () {
    final r = parseResponse('https://cdn.example.com/a.mp4');
    expect(r.isVideo, true);
    expect(r.videoUrl, 'https://cdn.example.com/a.mp4');
  });

  test('解析 JSON 视频', () {
    final r = parseResponse('{"code":0,"data":{"playUrl":"https://x/y.mp4","title":"标题"}}');
    expect(r.isVideo, true);
    expect(r.title, '标题');
  });

  test('解析 JSON 图片，超过 9 张只取 9 张', () {
    final urls = List.generate(12, (i) => '"https://x/img$i.jpg"').join(',');
    final r = parseResponse('{"images":[$urls]}');
    expect(r.isImage, true);
    expect(r.imageCount, 9);
  });

  test('认不出媒体时抛异常', () {
    expect(() => parseResponse('{"foo":"bar"}'), throwsA(isA<ParseException>()));
  });
}
