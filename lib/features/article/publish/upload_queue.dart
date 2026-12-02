import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/api_client.dart';
import '../article_api.dart';
import 'native_video.dart';

/// 一件待上传的媒体。
///
/// 两种来源二选一：
///  - [path] 有值：图片 / 封面 / 配乐，是本机真实文件，Dart 侧流式 PUT
///  - [uri]  有值：视频，是 SAF 给的 content:// 地址，走原生流式 PUT（不复制）
///
/// 为什么视频不能也用 path：content:// 是系统给的一个句柄，不是文件路径，
/// `File(path)` 打不开它。要转成路径就得先复制进 cache，
/// 200MB 的视频白占 200MB 磁盘 —— 这正是这一版要消掉的东西。
class UploadTask {
  UploadTask({
    required this.kind,
    this.path = '',
    this.uri = '',
    required this.ext,
    required this.size,
    this.blockId = 0,
    this.width = 0,
    this.height = 0,
    this.durationMs = 0,
    this.label = '',
  });

  final String kind; // image / video / audio / cover
  final String path;
  final String uri;
  final String ext;
  final int size;

  /// 媒体块对应的块号；封面为 0（封面不挂块）。
  final int blockId;
  final int width;
  final int height;
  final int durationMs;

  /// 给用户看的名字，比如「第 3 张图」。错误提示里用它指认。
  final String label;

  int mediaId = 0;
  double progress = 0;
  String error = '';

  bool get done => mediaId > 0;

  bool get isStreamed => uri.isNotEmpty;
}

/// 上传队列。
///
/// 三条规矩：
///  1. 并发数固定 3。手机上行带宽是固定的，开 9 个并发只会互相抢带宽，
///     总时间不变，还更费电更热。
///  2. 单件失败重试 3 次，仍失败就记下来，**不中断其他件**。
///  3. 进度按字节算而不是按件数——9 张里有一张 18MB、其余 2MB 时，
///     按件数算会卡在 88% 很久，用户会以为卡死。
class UploadQueue {
  UploadQueue({required this.articleId, required this.tasks});

  final int articleId;
  final List<UploadTask> tasks;

  final ValueNotifier<double> progress = ValueNotifier<double>(0);

  /// 已发出的字节数 / 总字节数。全屏进度要用它算剩余时间。
  int sentBytes = 0;
  int get totalBytes => tasks.fold(0, (s, t) => s + t.size);

  bool get allDone => tasks.every((t) => t.done);

  List<UploadTask> get failedTasks =>
      tasks.where((t) => !t.done && t.error.isNotEmpty).toList();

  void dispose() => progress.dispose();

  /// 跑完整队列。已经在跑的任务不会重复跑（done 的会被跳过）。
  Future<void> run({int concurrency = 3}) async {
    final pending = tasks.where((t) => !t.done).toList();
    if (pending.isEmpty) {
      progress.value = 1;
      return;
    }

    var cursor = 0;

    Future<void> worker() async {
      while (true) {
        if (cursor >= pending.length) return;
        final task = pending[cursor++];
        await _uploadOne(task);
      }
    }

    final n = concurrency.clamp(1, pending.length);
    await Future.wait(List.generate(n, (_) => worker()));
    _recalc();
  }

  /// 只重跑失败那几件。
  Future<void> retryFailed() async {
    for (final t in failedTasks) {
      t.error = '';
      t.progress = 0;
    }
    await run();
  }

  Future<void> _uploadOne(UploadTask task) async {
    Object? lastError;

    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        final ticket = await ArticleApi.ticket(
          articleId: articleId,
          kind: task.kind,
          ext: task.ext,
          size: task.size,
          blockId: task.blockId,
        );

        void onProgress(double p) {
          task.progress = p;
          _recalc();
        }

        if (task.isStreamed) {
          // 视频：从 SAF 的流直接写进 COS，中间不落文件。
          await NativeVideo.put(
            uri: task.uri,
            putUrl: ticket.putUrl,
            headers: ticket.headers,
            // 票上的大小才是 COS 认可的长度；SAF 报上来的值只用于提前拦截。
            size: task.size,
            onProgress: onProgress,
          );
        } else {
          await ArticleApi.putFile(
            ticket,
            File(task.path),
            onProgress: onProgress,
          );
        }

        await ArticleApi.commit(
          articleId: articleId,
          mediaId: ticket.mediaId,
          width: task.width,
          height: task.height,
          durationMs: task.durationMs,
        );

        task.mediaId = ticket.mediaId;
        task.progress = 1;
        task.error = '';
        _recalc();
        return;
      } catch (e) {
        lastError = e;
        task.progress = 0;
        // 网络类错误稍等再试，避免把弱网瞬间打成一堆失败。
        if (attempt < 3) {
          await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
        }
      }
    }

    task.error = lastError is ApiException
        ? lastError.message
        : (lastError is FormatException
            ? lastError.message
            : '上传失败，请重试');
    _recalc();
  }

  void _recalc() {
    var total = 0;
    var done = 0.0;
    for (final t in tasks) {
      total += t.size;
      done += t.size * (t.done ? 1.0 : t.progress.clamp(0.0, 1.0));
    }
    sentBytes = done.round();
    progress.value = total <= 0 ? 1 : (done / total).clamp(0.0, 1.0);
  }
}
