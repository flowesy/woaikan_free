import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/avatar_image.dart';
import '../message/chat_api.dart';
import '../message/chat_models.dart';
import 'settings_widgets.dart';

/// 黑名单 · 二级页。
///
/// 2026-11-26 从「隐私设置」整页换过来：那个页的三项全是空壳，
/// 而拉黑这件事本来就有数据（私信页写入 `user_blacklist`），
/// 缺的只是一个能看见、能解除的地方。
///
/// 口径必须说清楚：**现在的拉黑只影响私信**（双方都发不出消息），
/// 不影响刷到彼此的帖子、也不影响搜索。文案里不许写「看不到你的动态」那种话，
/// 那是没实现的能力，写上去就成了欺骗。
class BlacklistPage extends StatefulWidget {
  const BlacklistPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const BlacklistPage());

  @override
  State<BlacklistPage> createState() => _BlacklistPageState();
}

class _BlacklistPageState extends State<BlacklistPage> {
  /// null = 正在加载。空列表才画空态。
  List<ChatBlocked>? _rows;
  String? _error;

  /// 正在解除的 id，用来把那一行的按钮变成「解除中」并防重复点。
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
    });
    try {
      final rows = await ChatApi.blocks();
      if (!mounted) return;
      setState(() => _rows = rows);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _rows = const [];
        _error = '加载失败，请检查网络后重试';
      });
    }
  }

  Future<void> _unblock(ChatBlocked b) async {
    if (_busy.contains(b.peer.id)) return;
    final name = b.peer.nickname.isEmpty ? '这位用户' : b.peer.nickname;
    final ok = await showAppConfirm(
      context,
      title: '解除拉黑',
      message: '解除后你和 $name 可以互相发私信。',
      confirmText: '解除',
      icon: Icons.lock_open_outlined,
    );
    if (!ok || !mounted) return;

    setState(() => _busy.add(b.peer.id));
    try {
      await ChatApi.unblock(b.peer.id);
      if (!mounted) return;
      setState(() => _rows = [..._rows!]..removeWhere((e) => e.peer.id == b.peer.id));
      AppToast.show(context, '已解除', tone: AppToastTone.success);
    } catch (_) {
      if (!mounted) return;
      AppToast.show(context, '解除失败，请重试', tone: AppToastTone.error);
    } finally {
      if (mounted) setState(() => _busy.remove(b.peer.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: '黑名单',
      children: [
        if (_rows == null)
          const Padding(
            padding: EdgeInsets.only(top: 60),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (_rows!.isEmpty)
          _empty()
        else
          SettingsCard(
            children: [for (final b in _rows!) _row(b)],
          ),
        if (_error != null)
          SettingsTextButton(label: '重新加载', onTap: _load),
        const SettingsNote(
          '拉黑只影响私信：拉黑后双方都发不出消息，解除后恢复。\n'
          '对方不会收到任何通知，也不会知道被你拉黑。',
        ),
      ],
    );
  }

  Widget _empty() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 56, 0, 0),
      child: Column(
        children: [
          Icon(
            Icons.shield_outlined,
            size: 46,
            color: AppColors.textTertiary.withValues(alpha: 0.55),
          ),
          const SizedBox(height: 12),
          Text(
            _error ?? '黑名单是空的',
            style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 6),
          const Text(
            '在私信里点右上角「···」可以拉黑对方',
            style: TextStyle(fontSize: 12.5, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _row(ChatBlocked b) {
    final name = b.peer.nickname.isEmpty ? '已注销用户' : b.peer.nickname;
    final busy = _busy.contains(b.peer.id);
    final date = _date(b.blockedAt);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
      child: Row(
        children: [
          // 同客服页：不能走 UserAvatar（「我的头像」单例），列表里是别人。
          AvatarImage(
            size: 38,
            url: b.peer.avatarUrl,
            name: name.characters.first,
            gradient: AppColors.brandGradient,
            textColor: Colors.white,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (b.peer.memberCode > 0) '会员码 ${b.peer.memberCode}',
                    if (date.isNotEmpty) '$date 拉黑',
                  ].join(' · '),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: busy ? null : () => _unblock(b),
            style: TextButton.styleFrom(
              minimumSize: const Size(56, 32),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              busy ? '解除中' : '解除',
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// `2026-11-26`。不引 intl —— 一个日期格式化不值得多一个包。
  static String _date(DateTime? t) {
    if (t == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)}';
  }
}
