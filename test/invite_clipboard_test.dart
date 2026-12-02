import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/core/invite_pending.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var calls = 0;

  setUp(() {
    calls = 0;
    InvitePending.debugResetClipboardGuard();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  void mockClipboard(List<String?> values) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      calls++;
      final i = calls - 1 < values.length ? calls - 1 : values.length - 1;
      final text = values[i];
      return text == null
          ? <String, dynamic>{}
          : <String, dynamic>{'text': text};
    });
  }

  test('第一次读不到时允许第二次，成功后缓存不再读', () async {
    mockClipboard([null, 'aikan:invite:10105']);

    expect(await InvitePending.readClipboardCode(), isNull);
    expect(calls, 1);

    expect(await InvitePending.readClipboardCode(), '10105');
    expect(calls, 2);

    // 已缓存：不再触发系统剪贴板提示。
    expect(await InvitePending.readClipboardCode(), '10105');
    expect(calls, 2);
  });

  test('两次都失败后本次启动不再读', () async {
    mockClipboard([null, '普通文本']);

    expect(await InvitePending.readClipboardCode(), isNull);
    expect(await InvitePending.readClipboardCode(), isNull);
    expect(calls, 2);

    expect(await InvitePending.readClipboardCode(), isNull);
    expect(calls, 2, reason: '第三次必须直接返回，不能再调平台通道');
  });

  test('只认 aikan:invite: 前缀，其它文本不算邀请码', () async {
    mockClipboard(['https://share.example.com/i/10105']);
    expect(await InvitePending.readClipboardCode(), isNull);
  });

  test('前缀对但码不是 1–9 位数字，同样忽略', () async {
    mockClipboard(['aikan:invite:abc']);
    expect(await InvitePending.readClipboardCode(), isNull);
  });
}
