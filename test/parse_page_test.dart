import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:woaikan/features/article/parse/parse_page.dart';

void main() {
  testWidgets('发布解析空态：标题、入口说明与主按钮都在', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ParsePage()));
    await tester.pump();

    expect(find.text('发布解析'), findsOneWidget);
    expect(find.text('图文、视频，粘贴一个链接就够'), findsOneWidget);
    expect(find.text('从剪贴板粘贴'), findsOneWidget);
    expect(find.text('开始解析'), findsOneWidget);
    expect(find.text('去发布'), findsNothing);
  });
}
