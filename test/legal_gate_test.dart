import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:woaikan/features/legal/legal_doc_page.dart';
import 'package:woaikan/features/legal/legal_gate.dart';
import 'package:woaikan/features/legal/legal_store.dart';
import 'package:woaikan/features/legal/legal_text.dart';

/// 首启协议闸门的回归测试。
///
/// 这一层要防的是「弹框做了但没拦住」——它属于合规硬要求，
/// 失效的方式都很安静：child 照常构建、首页照常发请求，界面上看不出来。
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    LegalStore.resetForTest();
    PrivacyGate.enabled = true;
    await LegalStore.bootstrap();
  });

  /// 复刻真实结构：闸门挂在 `MaterialApp.builder`，它在 Navigator 外面。
  Widget host({Key? key}) => MaterialApp(
        key: key,
        builder: (context, child) =>
            PrivacyGate(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(body: Center(child: Text('首页内容'))),
      );

  testWidgets('未同意时卡片出现，首页不构建', (tester) async {
    await tester.pumpWidget(host());
    await tester.pump();

    expect(find.text('首页内容'), findsNothing);
    expect(find.text('个人信息保护提示'), findsOneWidget);
    expect(find.text('同意并继续'), findsOneWidget);
    expect(find.text('不同意'), findsOneWidget);
  });

  testWidgets('点同意后进首页，并把版本落盘', (tester) async {
    await tester.pumpWidget(host());
    await tester.pump();

    await tester.tap(find.text('同意并继续'));
    await tester.pump();
    await tester.pump();

    expect(find.text('首页内容'), findsOneWidget);
    expect(find.text('个人信息保护提示'), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('legal.accepted.version'), LegalStore.version);
  });

  testWidgets('协议改版（版本号落后）后重新拦截', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('同意并继续'));
    await tester.pump();
    expect(find.text('首页内容'), findsOneWidget);

    // 卸载整棵树，避免沿用上一条用例里已经放行的 State。
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    // 模拟「正文有实质变更、常量 +1」：磁盘里记的是低一个版本。
    SharedPreferences.setMockInitialValues(<String, Object>{
      'legal.accepted.version': LegalStore.version - 1,
    });
    LegalStore.resetForTest();
    await LegalStore.bootstrap();
    expect(LegalStore.accepted, isFalse);

    await tester.pumpWidget(host(key: UniqueKey()));
    await tester.pump();
    expect(find.text('个人信息保护提示'), findsOneWidget);
    expect(find.text('首页内容'), findsNothing);
  });

  testWidgets('正文页：日期与章节都在，文档内部章节不出现', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: LegalDocPage(doc: kPrivacyDoc)),
    );
    await tester.pump();

    expect(find.textContaining('2026 年 12 月 1 日'), findsOneWidget);
    expect(find.text('一、我们收集哪些信息'), findsOneWidget);
    // 这两节是写给我们自己看的（规格、落地清单），不该出现在 App 里
    expect(find.textContaining('与实现的对应关系'), findsNothing);
    expect(find.textContaining('落地清单'), findsNothing);
  });
}
