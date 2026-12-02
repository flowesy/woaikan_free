import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../features/profile/profile_detail_page.dart';

/// 把正文里的 `@[用户ID]` 画成蓝色昵称，点一下进对方主页。
///
/// 只给**评论**用。详情页正文那边是 `SelectableText`（要能选中复制），
/// 自己管 recognizer 的生命周期，不走这个组件。
///
/// 没有标记时退化成普通 `Text`，不建任何 recognizer，零额外开销。
class MentionText extends StatefulWidget {
  const MentionText(
    this.text, {
    super.key,
    required this.mentions,
    this.style,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  });

  final String text;

  /// uid → 昵称。服务端随评论下发；查不到的人不会出现在里面。
  final Map<int, String> mentions;

  final TextStyle? style;
  final int? maxLines;
  final TextOverflow overflow;

  @override
  State<MentionText> createState() => _MentionTextState();
}

class _MentionTextState extends State<MentionText> {
  static final _pattern = RegExp(r'@\[(\d{1,19})\]');

  /// 每次 build 都重新建一批，旧的当场释放——顶层函数式写法会在反复
  /// rebuild 里攒下几十个 recognizer，那是实打实的内存泄漏。
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  void _clear() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final matches = _pattern.allMatches(text).toList();
    if (matches.isEmpty) {
      return Text(
        text,
        style: widget.style,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      );
    }

    _clear();

    final base = widget.style ?? const TextStyle();
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final uid = int.tryParse(m.group(1) ?? '') ?? 0;
      final name = widget.mentions[uid];
      if (name == null || name.isEmpty) {
        // 服务端没认这个 @（没关注 / 人已注销）：当普通文字，不装作能点。
        spans.add(const TextSpan(text: '@用户'));
      } else {
        final r = TapGestureRecognizer()
          ..onTap = () {
            Navigator.of(context).push(ProfileDetailPage.route(uid));
          };
        _recognizers.add(r);
        spans.add(
          TextSpan(
            text: '@$name',
            recognizer: r,
            style: const TextStyle(
              color: AppColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(
      TextSpan(style: base, children: spans),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }
}
