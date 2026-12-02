import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/app_signals.dart';
import '../../app/theme.dart';
import '../../widgets/app_toast.dart';
import '../message/chat_db.dart';

/// 存储空间：按用途分组列出各类缓存，逐项清理，另有两条「一键」。
///
/// 三条边界写死在这里，改之前先想清楚：
/// 1. **清空所有缓存不含聊天图片**——聊天图片属于聊天内容，清掉会让之前
///    聊过天的图全空白，和「清缓存」的预期相反。
/// 2. **两个一键都不碰登录令牌**——令牌在 shared_preferences，清了等于强制登出。
/// 3. **清空聊天记录会连带聊天图片**——记录没了留着图也没意义。
class StoragePage extends StatefulWidget {
  const StoragePage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const StoragePage());

  /// 目录字节数。存储空间页与设置页「存储空间」行共用（见 [imageGroupBytes]）。
  static Future<int> dirSizeOf(String dir) async {
    try {
      final d = Directory(dir);
      if (!await d.exists()) return 0;
      var total = 0;
      await for (final e in d.list(recursive: true, followLinks: false)) {
        if (e is File) {
          try {
            total += await e.length();
          } catch (_) {}
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// 图片组六项之和——设置页「存储空间」行的显示口径。
  ///
  /// 2026-11-28 前 settings_page 自己只算 img/circle/feed 三个目录，
  /// 与本页的清单漂移（少聊天图片、商品图、主页背景、我的头像，多 feed）。
  /// 现在清单收敛在这里，**别处不要再自己扫目录**。
  static Future<int> imageGroupBytes() async {
    final root = (await getApplicationSupportDirectory()).path;
    const dirs = ['chat_img', 'img', 'avatar', 'circle', 'cover', 'product'];
    var sum = 0;
    for (final d in dirs) {
      sum += await dirSizeOf('$root/$d');
    }
    return sum;
  }

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _Item {
  _Item(this.title, this.note, this.dir,
      {this.inAll = true, this.isDb = false});

  final String title;
  final String note;
  final String dir;

  /// 这一项是数据库文件（聊天记录），不是目录：体积取 `ChatDb.sizeBytes()`，
  /// 清理走 `_clearChat()`。2026-11-21 加——之前聊天记录只在合计里，
  /// 列表里根本看不到条目，用户以为「没有清私信的入口」。
  final bool isDb;

  /// 是否参与「清空所有缓存」。聊天图片为 false。
  final bool inAll;

  int bytes = 0;
}

class _StoragePageState extends State<StoragePage> {
  final List<_Item> _images = [];
  final List<_Item> _data = [];
  int _chatBytes = 0;
  bool _loading = true;
  bool _busy = false;
  String _root = '';

  String get _chatImgDir => '$_root/chat_img';

  @override
  void initState() {
    super.initState();
    _calc();
  }

  Future<void> _calc() async {
    _root = (await getApplicationSupportDirectory()).path;

    _images
      ..clear()
      ..add(_Item('聊天图片', '清后查看时重新下载', '$_root/chat_img', inAll: false))
      ..add(_Item('帖子图片', '封面、正文图、别人的头像', '$_root/img'))
      // 2026-11-28 修正：这个目录是「我的头像」（文件名带 uid），
      // 不是别人的头像——别人的头像缩略在 img/ 里。清掉会闪一下，
      // 所以不参与「清空所有缓存」（与设置页注释的承诺对齐）。
      ..add(_Item('我的头像', '清后进「我的」页重新下载，会闪一下', '$_root/avatar',
          inAll: false))
      ..add(_Item('圈子图片', '图标与顶部大图', '$_root/circle'))
      ..add(_Item('个人主页背景', '个人主页的横幅', '$_root/cover'))
      ..add(_Item('商品图片', '商城封面与详情图', '$_root/product'));

    _data
      ..clear()
      ..add(_Item('聊天记录（私信）', '本地会话与消息，清后联机重拉', '',
          inAll: false, isDb: true))
      ..add(_Item('首页快照', '清后断网看不到旧内容', '$_root/feed'))
      ..add(_Item('商品资料', '公共商城列表快照，清后重新拉取', '$_root/product_data'))
      ..add(_Item('安装包', '已下载的更新包', '$_root/update'));

    _chatBytes = await ChatDb.instance.sizeBytes();
    for (final it in [..._images, ..._data]) {
      it.bytes = it.isDb ? _chatBytes : await _dirSize(it.dir);
    }

    if (mounted) setState(() => _loading = false);
  }

  Future<int> _dirSize(String dir) async => StoragePage.dirSizeOf(dir);

  Future<void> _clearDir(String dir) async {
    try {
      final d = Directory(dir);
      if (!await d.exists()) return;
      await for (final e in d.list(followLinks: false)) {
        try {
          await e.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  int get _allCacheBytes =>
      [..._images, ..._data].where((e) => e.inAll).fold(0, (s, e) => s + e.bytes);

  /// 合计 = 所有条目之和。不要再额外加 `_chatBytes`：
  /// 聊天记录已经是一条条目，加了就是重复计算。
  int get _totalBytes =>
      [..._images, ..._data].fold(0, (s, e) => s + e.bytes);

  int get _chatImgBytes =>
      _images.where((e) => !e.inAll).fold(0, (s, e) => s + e.bytes);

  /// 图片组六项之和（含聊天图片与我的头像），顶部构成行用。
  int get _imageGroupBytes =>
      _images.fold(0, (s, e) => s + e.bytes);

  /// 数据组里除聊天记录以外的部分（快照、商品资料、安装包）。
  int get _otherDataBytes =>
      _data.where((e) => !e.isDb).fold(0, (s, e) => s + e.bytes);

  Future<void> _clearOne(_Item it) async {
    if (_busy) return;
    if (it.isDb) {
      // 聊天记录不是目录，走那条带二次确认和「未发送」警告的专用流程
      await _clearChat();
      return;
    }
    setState(() => _busy = true);
    final before = it.bytes;
    await _clearDir(it.dir);
    // 磁盘删了但 Flutter 的内存图片缓存还在，不清会「看起来没变」。
    PaintingBinding.instance.imageCache.clear();
    it.bytes = await _dirSize(it.dir);
    if (!mounted) return;
    setState(() => _busy = false);
    AppToast.show(
      context,
      before > 0 ? '已释放 ${_fmt(before - it.bytes)}' : '已清理',
      tone: AppToastTone.success,
    );
  }

  Future<void> _clearAllCache() async {
    if (_busy) return;
    final total = _allCacheBytes;
    final ok = await _confirm(
      '清空所有缓存',
      '将清理图片与数据缓存，合计 ${_fmt(total)}。\n'
      '聊天记录、聊天图片、我的头像不受影响。',
    );
    if (!ok) return;

    setState(() => _busy = true);
    for (final it in [..._images, ..._data].where((e) => e.inAll)) {
      await _clearDir(it.dir);
    }
    PaintingBinding.instance.imageCache.clear();
    await _calc();
    if (!mounted) return;
    setState(() => _busy = false);
    AppToast.show(context, '已释放 ${_fmt(total)}', tone: AppToastTone.success);
  }

  Future<void> _clearChat() async {
    if (_busy) return;
    final pending = await ChatDb.instance.pending();
    final total = _chatBytes + _chatImgBytes;

    final tip = StringBuffer('将删除本地聊天记录与聊天图片，合计 ${_fmt(total)}。\n')
      ..write('清除后需要联网重新加载，历史记录不会丢失（服务器仍有）。');
    if (pending.isNotEmpty) {
      tip.write('\n\n⚠ 有 ${pending.length} 条消息未发送成功，清除后会丢失。');
    }

    if (!await _confirm('清空聊天记录', tip.toString())) return;

    setState(() => _busy = true);
    await ChatDb.instance.clearAll();
    await _clearDir(_chatImgDir);
    PaintingBinding.instance.imageCache.clear();
    chatCacheCleared.value++;
    await _calc();
    if (!mounted) return;
    setState(() => _busy = false);
    AppToast.show(context, '已清空聊天记录', tone: AppToastTone.success);
  }

  Future<bool> _confirm(String title, String content) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 16)),
        content: Text(content, style: const TextStyle(fontSize: 13, height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    return ok == true;
  }

  String _fmt(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.settingsPage,
      appBar: AppBar(
        backgroundColor: AppColors.settingsPage,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text('存储空间',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                _totalCard(),
                const SizedBox(height: 18),
                _group('图片', _images),
                const SizedBox(height: 18),
                _group('数据', _data),
                const SizedBox(height: 20),
                _buttons(),
                const SizedBox(height: 14),
                Text(
                  '清空记录不会删除你发过的内容，只清掉手机上的副本。\n'
                  '登录令牌与账号信息不在清理范围。',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.6,
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _totalCard() {
    // 2026-11-28 加构成行：只有总数时，用户分不清「大的是图片还是记录」，
    // 也没有全局预算这条线——先让人看到构成，再谈要不要清。
    return Column(
      children: [
        const SizedBox(height: 10),
        Text(
          _fmt(_totalBytes),
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '缓存与聊天记录合计',
          style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
        ),
        const SizedBox(height: 10),
        Text(
          '图片 ${_fmt(_imageGroupBytes)} · 聊天记录 ${_fmt(_chatBytes)} · '
          '其他数据 ${_fmt(_otherDataBytes)}',
          style: TextStyle(fontSize: 11, color: AppColors.textTertiary),
        ),
      ],
    );
  }

  Widget _group(String title, List<_Item> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(title,
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ),
        Container(
          decoration: BoxDecoration(
            color: AppColors.settingsCard,
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, indent: 14, color: Color(0xFFEDEDF0)),
                _row(items[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(_Item it) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.title,
                    style: const TextStyle(
                        fontSize: 13.5, color: AppColors.textPrimary)),
                const SizedBox(height: 3),
                Text(it.note,
                    style: TextStyle(
                        fontSize: 11, color: AppColors.textTertiary)),
              ],
            ),
          ),
          Text(_fmt(it.bytes),
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(width: 12),
          GestureDetector(
            onTap: _busy || it.bytes == 0 ? null : () => _clearOne(it),
            child: Text(
              '清理',
              style: TextStyle(
                fontSize: 12.5,
                color: it.bytes == 0 ? AppColors.textTertiary : AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buttons() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton(
            onPressed: _busy ? null : _clearAllCache,
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              side: const BorderSide(color: Color(0xFFE2E0EA)),
            ),
            child: const Text('清空所有缓存',
                style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary)),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 44,
          child: OutlinedButton(
            onPressed: _busy ? null : _clearChat,
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22)),
              side: const BorderSide(color: Color(0xFFF3C6CC)),
            ),
            child: const Text('清空聊天记录',
                style: TextStyle(fontSize: 13.5, color: AppColors.danger)),
          ),
        ),
      ],
    );
  }
}
