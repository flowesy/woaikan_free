import 'package:flutter/material.dart';

import '../app/theme.dart';

/// 能让 `@[用户ID]` 在输入框里显示成 `@昵称` 的文本控制器。
///
/// 为什么底层存 ID 而不是昵称：昵称会改、会重名，标记里的数字永远指向同一个人
/// （服务端 `mentionPattern` 就是这么解析的）。但用户不该看见 `@[12]`，所以：
///
/// 1. **画**：`buildTextSpan` 把标记替换成蓝色的 `@昵称`；
/// 2. **删**：标记是**一个整体**，按一次退格整段消失，不会留下 `@[1`；
/// 3. **光标**：不许停在标记内部，落点自动吸到标记末尾——因为屏幕上的
///    `@小明` 比真实的 `@[12]` 短，停在内部会看到光标插在字缝里。
///
/// 三件事必须成套，少一件就露馅。
class MentionEditingController extends TextEditingController {
  MentionEditingController({super.text});

  /// uid → 昵称。选人之后写进来。
  ///
  /// 不持久化：发布与评论都是新写，没有「打开旧内容再编辑」的入口，
  /// 页面关掉这个 controller 一起没了，映射也没有存在意义。
  final Map<int, String> mentions = <int, String>{};

  static final _pattern = RegExp(r'@\[(\d{1,19})\]');

  /// 标记后面跟的那个空格也算标记的一部分——否则用户按退格先删空格、
  /// 再按一次才删 @，感受是「点两下才删掉一个昵称」。
  static const _tail = ' ';

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = value.text;
    final matches = _pattern.allMatches(text);

    // 没有标记就完全交给父类：中文输入法的拼音下划线、选区高亮这些
    // 细节都不用自己操心，绝大多数输入走的都是这条路。
    if (matches.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final base = style ?? const TextStyle();
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(_plain(text.substring(cursor, m.start), cursor, base));
      }
      final uid = int.tryParse(m.group(1) ?? '');
      final name = uid == null ? null : mentions[uid];
      spans.add(
        TextSpan(
          text: '@${name ?? '用户'}',
          style: base.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(_plain(text.substring(cursor), cursor, base));
    }
    return TextSpan(style: base, children: spans);
  }

  /// 普通文字段。落在输入法组合区里的那段加下划线，与原生输入框一致。
  TextSpan _plain(String s, int start, TextStyle base) {
    final c = value.composing;
    final inComposing = c.isValid &&
        !c.isCollapsed &&
        start < c.end &&
        start + s.length > c.start;
    return TextSpan(
      text: s,
      style: inComposing
          ? base.copyWith(decoration: TextDecoration.underline)
          : base,
    );
  }

  /// 把 `@[uid] ` 插到光标处，光标落到标记后面的空格之后。
  void insertMention(int uid, String nickname) {
    mentions[uid] = nickname;
    final token = '@[$uid]$_tail';
    final text = value.text;
    final sel = selection;
    final start = sel.start >= 0 ? sel.start : text.length;
    final end = sel.end >= 0 ? sel.end : text.length;
    final next = text.replaceRange(start, end, token);
    value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
  }

  /// 显示长度：`@[12]` 按 `@昵称` 算。
  ///
  /// 评论有 500 字上限。按真实字符算的话，用户选了 3 个字的 @ 却被告知
  /// 占了 6 个字，会觉得这个功能在偷他的字数。
  int get displayLength {
    final text = value.text;
    var len = 0;
    var cursor = 0;
    for (final m in _pattern.allMatches(text)) {
      len += text.substring(cursor, m.start).runes.length;
      final uid = int.tryParse(m.group(1) ?? '');
      final name = uid == null ? null : mentions[uid];
      len += '@${name ?? '用户'}'.runes.length;
      cursor = m.end;
    }
    len += text.substring(cursor).runes.length;
    return len;
  }

  @override
  set value(TextEditingValue newValue) {
    super.value = _sanitize(newValue);
  }

  TextEditingValue _sanitize(TextEditingValue next) {
    final prev = value.text;
    final cur = next.text;

    // 1) 退格 / Delete 删掉一个字符，而且正好落在一个 @ 整体里 → 整段删。
    //    这是「点一下删除，整个昵称消失」的落点。
    if (cur.length == prev.length - 1) {
      final del = _singleDeletePos(prev, cur);
      if (del >= 0) {
        for (final a in _atoms(prev)) {
          if (a.start <= del && del < a.end) {
            final text = prev.substring(0, a.start) + prev.substring(a.end);
            final off = a.start < text.length ? a.start : text.length;
            return TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: off),
            );
          }
        }
      }
    }

    // 2) 其它删除方式（选中一段再删、粘贴覆盖）会留下 `@[12` 这种半截，
    //    整段清掉，不让它变成露在屏幕上的乱码。
    final cleaned = _dropBroken(cur);
    if (cleaned != cur) {
      return TextEditingValue(
        text: cleaned,
        selection: TextSelection.collapsed(offset: cleaned.length),
      );
    }

    // 3) 光标吸到标记外。范围选择（拖动选一段）不动，用户想选就让他选。
    final sel = next.selection;
    if (sel.isValid && sel.isCollapsed) {
      for (final a in _atoms(cur)) {
        if (sel.baseOffset > a.start && sel.baseOffset < a.end) {
          return next.copyWith(
            selection: TextSelection.collapsed(offset: a.end),
          );
        }
      }
    }
    return next;
  }

  /// 所有 @ 整体的区间（标记本身 + 紧跟的一个空格）。
  List<({int start, int end})> _atoms(String text) {
    final out = <({int start, int end})>[];
    for (final m in _pattern.allMatches(text)) {
      var end = m.end;
      if (end < text.length && text[end] == _tail) end += 1;
      out.add((start: m.start, end: end));
    }
    return out;
  }

  /// 单字符删除发生在 prev 的哪个下标；不是单字符删除返回 -1。
  int _singleDeletePos(String prev, String cur) {
    var p = 0;
    while (p < cur.length && prev[p] == cur[p]) {
      p++;
    }
    // 删除位置之后的文本必须完全一致，否则不是「删一个字符」。
    if (prev.substring(p + 1) != cur.substring(p)) return -1;
    return p;
  }

  /// 清掉断成半截的标记：从 `@[` 删到下一个 `@` 之前（没有就删到末尾）。
  String _dropBroken(String text) {
    var i = text.indexOf('@[');
    if (i < 0) return text;

    final buf = StringBuffer();
    var cursor = 0;
    while (i >= 0) {
      final m = _pattern.matchAsPrefix(text, i);
      if (m != null) {
        buf.write(text.substring(cursor, m.end));
        cursor = m.end;
        i = text.indexOf('@[', cursor);
      } else {
        buf.write(text.substring(cursor, i));
        final next = text.indexOf('@', i + 1);
        cursor = next < 0 ? text.length : next;
        i = next;
      }
    }
    buf.write(text.substring(cursor));
    return buf.toString();
  }
}
