import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/core/deep_links.dart';

void main() {
  group('DeepLinks.codeFromUri', () {
    test('自定义 scheme：aikan://invite/{code}', () {
      expect(
        DeepLinks.codeFromUri(Uri.parse('aikan://invite/10105')),
        '10105',
      );
    });

    test('自定义 scheme：aikan://open?code={code}', () {
      expect(
        DeepLinks.codeFromUri(Uri.parse('aikan://open?code=10101')),
        '10101',
      );
    });

    test('App Link：https://share.example.com/i/{code}', () {
      expect(
        DeepLinks.codeFromUri(Uri.parse('https://share.example.com/i/10299')),
        '10299',
      );
    });

    test('短码与靓号都认：1–9 位纯数字', () {
      expect(DeepLinks.codeFromUri(Uri.parse('aikan://invite/1')), '1');
      expect(DeepLinks.codeFromUri(Uri.parse('aikan://invite/101010101')), '101010101');
    });

    /// 2026-11-26 改口径：以前这里断言「帖子链接里的 inv 不算邀请入口」。
    /// 那是帖子链接根本进不了 App 时的写法——码只能靠 H5 点下载写剪贴板带过去，
    /// App 侧再认一次纯属重复。
    ///
    /// 现在 `/post/{id}` 会走 App Links / `aikan://post` 直接进 App，
    /// 这条路径上**没有点击下载那一下**，剪贴板根本不会被写。
    /// 再忽略 `?inv=` 就等于把分享者白送出去，所以改成照认。
    /// 重复触发有 24h 窗口 + `uk_once` 兜着，最多多弹一次确认条。
    test('帖子分享链接里的 inv 参数也认（App 内直开时唯一归因通道）', () {
      expect(
        DeepLinks.codeFromUri(
          Uri.parse('https://share.example.com/post/12?inv=10105'),
        ),
        '10105',
      );
    });

    test('帖子链接没带码返回 null，不是空串', () {
      expect(
        DeepLinks.codeFromUri(Uri.parse('https://share.example.com/post/12')),
        isNull,
      );
    });

    test('非数字、超长、错误 host 一律返回 null', () {
      expect(DeepLinks.codeFromUri(Uri.parse('aikan://invite/abc')), isNull);
      expect(
        DeepLinks.codeFromUri(Uri.parse('aikan://invite/1234567890')),
        isNull,
      );
      expect(
        DeepLinks.codeFromUri(Uri.parse('https://share.example.com/p/10105')),
        isNull,
      );
      expect(
        DeepLinks.codeFromUri(Uri.parse('https://example.com/i/10105')),
        isNull,
      );
    });
  });

  group('DeepLinks.postIdFromUri', () {
    test('自定义 scheme：aikan://post/{id}', () {
      expect(DeepLinks.postIdFromUri(Uri.parse('aikan://post/31')), 31);
    });

    test('App Link：https://share.example.com/post/{id}', () {
      expect(
        DeepLinks.postIdFromUri(Uri.parse('https://share.example.com/post/31')),
        31,
      );
    });

    test('带邀请码时帖子编号照取（两件事要同时做）', () {
      expect(
        DeepLinks.postIdFromUri(
          Uri.parse('https://share.example.com/post/31?inv=10299'),
        ),
        31,
      );
    });

    test('缺编号 / 非数字 / 0 一律不认', () {
      expect(DeepLinks.postIdFromUri(Uri.parse('aikan://post/')), isNull);
      expect(DeepLinks.postIdFromUri(Uri.parse('aikan://post/abc')), isNull);
      expect(DeepLinks.postIdFromUri(Uri.parse('aikan://post/0')), isNull);
      expect(DeepLinks.postIdFromUri(Uri.parse('https://share.example.com/post')), isNull);
    });

    test('别的域名、别的路径不当帖子', () {
      expect(
        DeepLinks.postIdFromUri(Uri.parse('https://example.com/post/31')),
        isNull,
      );
      expect(
        DeepLinks.postIdFromUri(Uri.parse('https://share.example.com/i/10299')),
        isNull,
      );
      expect(
        DeepLinks.postIdFromUri(Uri.parse('aikan://invite/10299')),
        isNull,
      );
    });
  });
}
