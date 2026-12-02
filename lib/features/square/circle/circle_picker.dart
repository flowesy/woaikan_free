import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/feed_snapshot.dart';
import '../../../core/todo.dart';
import '../../auth/auth_store.dart';
import 'circle_api.dart';
import 'circle_icon.dart';
import 'circle_models.dart';

/// 弹出小圈子选择面板，返回用户选中的那个；取消返回 null。
///
/// 做成面板而不是整页：发帖页的正文还在下面，用户选完要立刻回去接着写，
/// 跳整页会让人有「离开编辑」的感觉。
Future<CircleInfo?> showCirclePicker(BuildContext context) {
  return showModalBottomSheet<CircleInfo>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    showDragHandle: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => const _CirclePickerSheet(),
  );
}

class _CirclePickerSheet extends StatefulWidget {
  const _CirclePickerSheet();

  @override
  State<_CirclePickerSheet> createState() => _CirclePickerSheetState();
}

class _CirclePickerSheetState extends State<_CirclePickerSheet> {
  CircleListData? _data;
  String _error = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 1) 先用已有数据把列表铺出来：内存缓存 → 磁盘快照。
    //    这一步不发网络，点开就是满的，不会再先看一个转圈。
    //    （2026-11-23：以前每次打开都现拉 /circle/list，用户觉得「反应慢」。）
    final memo = CircleApi.memo;
    if (memo != null) {
      _apply(memo);
    } else {
      final snap = await FeedSnapshot.read(kCircleSnapshotKey);
      if (snap != null && mounted) {
        final cached = _decode(snap.body);
        if (cached != null) _apply(cached);
      }
    }

    // 2) 再静默刷新一次，并回写快照供下次冷启动用。
    try {
      final data = await CircleApi.list(force: true);
      if (!mounted) return;
      _apply(data);
      if (data.raw.isNotEmpty) {
        unawaited(FeedSnapshot.write(kCircleSnapshotKey, data.raw));
      }
    } catch (_) {
      if (!mounted) return;
      // 已经有内容就保持现状；一点内容都没有才报错。
      if (_data == null) {
        setState(() {
          _loading = false;
          _error = '加载失败，检查网络后重试';
        });
      }
    }
  }

  void _apply(CircleListData data) {
    if (!mounted) return;
    setState(() {
      _data = data;
      _loading = false;
      _error = '';
    });
  }

  CircleListData? _decode(String body) {
    try {
      final map = jsonDecode(body);
      if (map is! Map<String, dynamic>) return null;
      return CircleListData.fromJson(map, raw: body);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.72;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '选择小圈子',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded,
                      size: 20, color: AppColors.textTertiary),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '帖子只能归一个小圈子，选好之后再发布',
                style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
              ),
            ),
          ),
          Flexible(child: _body()),
          SizedBox(height: MediaQuery.paddingOf(context).bottom + 12),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    }
    if (_error.isNotEmpty || _data == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error.isEmpty ? '没有可选的小圈子' : _error,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
            TextButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }

    final groups = _data!.grouped;
    final isAdmin = AuthStore.instance.user?.role == 'admin';
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      shrinkWrap: true,
      children: [
        for (final g in groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 2),
            child: Text(
              g.title,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: AppColors.textTertiary,
              ),
            ),
          ),
          for (final c in g.items) _tile(c, isAdmin),
        ],
      ],
    );
  }

  /// 受限圈子对所有角色**可见**，但只有管理员能选。
  ///
  /// 判定只看 `post_role`（2026-11-20 起）：admin = 仅管理员，其余含空串
  /// = 所有人。**不再看分组**——「官方发布」只是归类，后台把任意一个圈
  /// 设成 admin，这里就会灰掉。
  ///
  /// 看得见是为了让人知道这个圈在哪；点不动必须有明确说法
  /// （灰掉 + 锁标 + 点击提示），否则会被当成卡住。
  /// 服务端 `CreateDraft` 也会硬拦（403 CIRCLE_OFFICIAL_ONLY），
  /// 这里只是别让人白填一遍正文。
  Widget _tile(CircleInfo c, bool isAdmin) {
    final locked = c.postAdminOnly && !isAdmin;
    final cell = CircleCell(
      circle: c,
      iconSize: 40,
      // 面板本身是白底，再叠白卡看不出边界，用扁平样式。
      flat: true,
      trailing: locked ? _lockTag() : null,
      onTap: locked
          ? () => showTodo(context, '该圈子仅官方账号可发布')
          : () => Navigator.of(context).pop(c),
    );
    return locked ? Opacity(opacity: 0.45, child: cell) : cell;
  }

  Widget _lockTag() {
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F2F5),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline_rounded, size: 11, color: AppColors.textTertiary),
          SizedBox(width: 3),
          Text(
            '仅官方',
            style: TextStyle(fontSize: 10.5, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }
}
