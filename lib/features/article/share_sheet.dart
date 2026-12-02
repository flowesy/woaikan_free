import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api_config.dart';
import '../../app/theme.dart';
import '../../core/image_disk_cache.dart';
import '../../core/image_url.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/poster/poster_avatar.dart';
import '../../widgets/poster/poster_brand_block.dart';
import '../../widgets/poster/poster_preview_page.dart';
import '../../widgets/poster/poster_qr.dart';
import '../auth/auth_store.dart';
import 'article_models.dart';

/// 帖子分享面板：链接 + 海报。
///
/// 海报 750×1500，全部在客户端 Canvas 上画，后端零请求：
///   · 主图：图文用封面；视频用 coverUrl（截帧）；纯文字帖套文字卡的浅底大字；
///   · 文案：帖子标题；
///   · 底部：左 App logo + 「我爱看」+ 宣传语，右二维码（内容就是分享链接本身）。
///
/// 二维码与品牌块在 `lib/widgets/poster/` 里，邀请海报共用同一套——两张海报
/// 的码样式必须一模一样，各写一份必然走偏（2026-11-24 就因此把码角削掉了）。
///
/// 封面优先读磁盘缓存，命中就不下载；只有点「生成海报」才合成图并弹出
/// 全屏大图预览页，点预览页里的「保存到相册」才写相册——打开面板本身不发请求。
class ShareSheet {
  ShareSheet._();

  static const int posterWidth = 750;

  /// 2026-11-25：1334 → 1500。
  ///
  /// 二维码从 160 放大到 260（白卡 336），底部装不下了。主图、标题、作者行
  /// 一个都没动，只是把画布加长 166，让底部区从 282 变成 448，
  /// 336 的码卡放进去上下各留 56。**不要为了保持比例去压主图**：
  /// 主图是这条内容的脸，缩了就不像分享卡片了。
  static const int posterHeight = 1500;

  /// 私有帖子不给分享：别人本来就看不见，分享出去是 404。
  static bool canShare(ArticleItem item) => item.visibility != 'private';

  static Future<void> show(BuildContext context, ArticleItem item) async {
    if (!canShare(item)) {
      AppToast.show(context, '这条仅自己可见，无法分享', tone: AppToastTone.info);
      return;
    }

    // 带上分享者自己的会员码：对方从这个链接进来，注册后算作他的邀请。
    // 未登录（或没有会员码）时传 null，链接与以前一样。
    final inv = AuthStore.instance.user?.memberCode;
    final url = ApiConfig.sharePostUrl(item.id, inv: inv);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ShareBody(item: item, url: url),
    );
  }
}

class _ShareBody extends StatefulWidget {
  const _ShareBody({required this.item, required this.url});

  final ArticleItem item;
  final String url;

  @override
  State<_ShareBody> createState() => _ShareBodyState();
}

class _ShareBodyState extends State<_ShareBody> {
  bool _saving = false;

  /// 点「保存海报」时才读封面：先查磁盘缓存（详情页预热过就没有网络请求），
  /// 没有才下载一次。**打开面板本身不发任何请求。**
  /// 图加载失败不拦海报：退化成「浅底 + 大字」，链接照常能复制。
  Future<ui.Image?> _loadCover() async {
    final item = widget.item;
    if (item.coverUrl.isEmpty) return null;
    try {
      final file = _cachedCover(item.coverUrl);
      Uint8List bytes;
      if (file != null && await file.exists()) {
        bytes = await file.readAsBytes();
      } else {
        bytes = await _download(item.coverUrl);
      }
      final codec = await ui.instantiateImageCodec(bytes);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }

  File? _cachedCover(String url) {
    // key 必须和 AppImage 显示时一致：都过 ImageUrl.detail，
    // 否则详情页明明预热过，这里还是命中不了。
    return ImageDiskCache.instance.cachedFileSync(ImageUrl.detail(url));
  }

  Future<Uint8List> _download(String url) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(ImageUrl.detail(url)));
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final chunks = <List<int>>[];
      await for (final chunk in res) {
        chunks.add(chunk);
      }
      final total = chunks.fold<int>(0, (n, b) => n + b.length);
      final out = Uint8List(total);
      var off = 0;
      for (final c in chunks) {
        out.setRange(off, off + c.length, c);
        off += c.length;
      }
      return out;
    } finally {
      client.close();
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.url));
    if (mounted) {
      AppToast.show(context, '链接已复制', tone: AppToastTone.success);
    }
  }

  /// 点「生成海报」先合成图，再推一个全屏预览页让用户看清。
  /// 真正写相册的动作在预览页里点「保存到相册」时才发生。
  Future<void> _openPoster() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final cover = await _loadCover();
      final bytes = await _buildPoster(widget.item, widget.url, cover);
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        PosterPreviewPage.route(
          bytes: bytes,
          fileName: 'poster_${widget.item.id}',
        ),
      );
    } catch (_) {
      if (mounted) {
        AppToast.show(context, '海报生成失败，请重试', tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: bottom),
      duration: const Duration(milliseconds: 180),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text('分享', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.page,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                widget.url,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.content_copy_outlined, size: 17),
                    label: const Text('复制链接'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.divider),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _saving ? null : _openPoster,
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.image_outlined, size: 17),
                    label: Text(_saving ? '生成中' : '生成海报'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 把海报画成 PNG。主图区按 cover 比例裁切铺满，纯文字帖套文字卡浅底大字。
Future<Uint8List> _buildPoster(
  ArticleItem item,
  String url,
  ui.Image? cover,
) async {
  const w = ShareSheet.posterWidth;
  const h = ShareSheet.posterHeight;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);

  // 整张底
  canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = AppColors.page);

  const imageTop = 56.0;
  // 780 而不是 830：底部要给「头像 + 昵称 + 会员码 + 圈子」那行腾位置。
  const imageH = 780.0;
  final isText = item.coverUrl.isEmpty && item.mediaCount == 0 && !item.isVideo;

  if (!isText && cover != null) {
    // cover 裁切铺满主图区（centerCrop），不拉伸变形。
    final srcRatio = cover.width / cover.height;
    final dstRatio = w / imageH;
    Rect src;
    if (srcRatio > dstRatio) {
      final sw = cover.height * dstRatio;
      src = Rect.fromLTWH((cover.width - sw) / 2, 0, sw, cover.height.toDouble());
    } else {
      final sh = cover.width / dstRatio;
      src = Rect.fromLTWH(0, (cover.height - sh) / 2, cover.width.toDouble(), sh);
    }
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(
      const Rect.fromLTWH(32, imageTop, w - 64, imageH),
      const Radius.circular(24),
    ));
    canvas.drawImageRect(
      cover,
      src,
      const Rect.fromLTWH(32, imageTop, w - 64, imageH),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
  } else {
    // 纯文字帖（或封面加载失败）：套文字卡那套浅底 + 大字标题。
    final (bg, fg) = _palette(item.id);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(32, imageTop, w - 64, imageH),
        const Radius.circular(24),
      ),
      Paint()..color = bg,
    );
    _drawBigTitle(canvas, item.title, fg);
  }

  // 标题（有图时才画在下面；纯文字帖已画在色块里）
  // 2026-11-25：34px/3 行收到 30px/2 行，把位置让给作者行。
  // 海报是引流素材，标题只负责「勾起好奇」，截断一条尾巴换来作者身份是值的。
  if (!(isText || cover == null)) {
    final tp = TextPainter(
      text: TextSpan(
        text: item.title,
        style: const TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
          height: 1.35,
        ),
      ),
      maxLines: 2,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: w - 64);
    tp.paint(canvas, const Offset(32, 886));
  }

  // 标题上方的金色短线：整张海报唯一的装饰，作用是把「图」与「文」切开，
  // 同时把金色系（会员码胶囊）提前引出来。
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(32, 864, 32, 3),
      const Radius.circular(1.5),
    ),
    Paint()..color = AppColors.gold,
  );

  // 作者行：头像 + 昵称 + 会员码胶囊 + 圈子胶囊（右对齐）。
  // 替代原来那句「来看看我在「我爱看」看到的这一条」——那句话谁都能写，
  // 作者是谁只有这条内容知道。
  final avatar = await PosterAvatar.load(item.authorAvatar);
  _drawAuthorRow(canvas, item, avatar);

  // 底部分隔线
  canvas.drawLine(
    const Offset(32, 1052),
    const Offset(w - 32, 1052),
    Paint()..color = AppColors.divider,
  );

  // 左下品牌块：logo + 「我爱看」+ 「年轻人的社区」。
  // 与右下 336 的码卡垂直居中对齐（卡 1108–1444，中心 1276；块 96 高 → 1228）。
  await PosterBrandBlock.paint(canvas, left: 32, top: 1228);

  // 右下二维码：白色圆角卡 + 方块码，内容就是分享链接本身。
  // 尺寸与留白规则全在 PosterQr 里，这里不再出现任何数字。
  await PosterQr.paint(
    canvas,
    data: url,
    left: w.toDouble() - 32 - PosterQr.cardSize,
    top: 1108,
  );

  final picture = rec.endRecording();
  final image = await picture.toImage(w, h);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  return byteData!.buffer.asUint8List();
}

/// 作者行：头像 32 → 昵称 26 → 会员码胶囊 →（右对齐）圈子胶囊。
///
/// 宽度从右往左分配：圈子先占位、会员码固定宽度，剩下的都给昵称。
/// 只有昵称允许截断——编号被省略就没有意义，圈子被省略会让人以为没归属。
///
/// 会员码两档：普通是浅金底 + 深金字 + 细金描边，靓号是实金底 + 深棕字。
/// 都压深一点，是因为海报底色是 `AppColors.page` 的浅灰，
/// 全用 App 内那种中性灰胶囊会显得像表单标签。
void _drawAuthorRow(Canvas canvas, ArticleItem item, ui.Image? avatar) {
  const left = 32.0;
  const right = 718.0;
  const rowTop = 980.0;
  const rowH = 34.0;
  const avatarSize = 32.0;
  final centerY = rowTop + rowH / 2;
  final name = item.authorName.isEmpty ? '匿名用户' : item.authorName;

  // 圈子：视频圈（99）不是给用户看的概念，不画。
  var circleW = 0.0;
  TextPainter? circleTp;
  if (item.circleId != 99 && item.circleName.isNotEmpty) {
    circleTp = TextPainter(
      text: TextSpan(
        text: '#${item.circleName}',
        style: const TextStyle(
          fontSize: 20,
          height: 1.0,
          color: AppColors.primary,
        ),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 200);
    circleW = circleTp.width + 28;
  }

  // 会员码：文案由 ArticleItem 拼好（「会员码 10105」），这里只负责画。
  var memberW = 0.0;
  TextPainter? memberTp;
  final memberLabel = item.authorMemberLabel;
  if (memberLabel != null) {
    memberTp = TextPainter(
      text: TextSpan(
        text: memberLabel,
        style: TextStyle(
          fontSize: 20,
          height: 1.0,
          fontWeight: item.authorIsVanity ? FontWeight.w600 : FontWeight.w500,
          color:
              item.authorIsVanity ? AppColors.goldInk : AppColors.goldOnSoft,
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    memberW = memberTp.width + 32;
  }

  // 头像（圆裁 / 首字圆两态由 PosterAvatar 统一处理，邀请海报也用它）
  PosterAvatar.paint(
    canvas,
    rect: Rect.fromLTWH(left, rowTop, avatarSize, avatarSize),
    name: name,
    image: avatar,
  );

  // 昵称：唯一可截断的元素
  const nameX = left + avatarSize + 12;
  final reserved =
      (circleW > 0 ? circleW + 16 : 0) + (memberW > 0 ? memberW + 12 : 0);
  final nameMaxW = (right - nameX - reserved).clamp(90.0, 420.0);
  final nameTp = TextPainter(
    text: TextSpan(
      text: name,
      style: const TextStyle(
        fontSize: 26,
        height: 1.0,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
      ),
    ),
    maxLines: 1,
    ellipsis: '…',
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: nameMaxW);
  nameTp.paint(canvas, Offset(nameX, centerY - nameTp.height / 2));

  // 会员码胶囊
  if (memberTp != null) {
    final x = nameX + nameTp.width + 12;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(x, rowTop, memberW, rowH),
      const Radius.circular(rowH / 2),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color =
            item.authorIsVanity ? AppColors.gold : AppColors.goldSoft,
    );
    if (!item.authorIsVanity) {
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = AppColors.goldLine,
      );
    }
    memberTp.paint(
      canvas,
      Offset(x + 16, centerY - memberTp.height / 2),
    );
  }

  // 圈子胶囊（右对齐）
  if (circleTp != null) {
    final x = right - circleW;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, rowTop, circleW, rowH),
        const Radius.circular(rowH / 2),
      ),
      Paint()..color = const Color(0xFFF3EFFE),
    );
    circleTp.paint(canvas, Offset(x + 14, centerY - circleTp.height / 2));
  }
}

void _drawBigTitle(Canvas canvas, String title, Color fg) {
  final text = title.isEmpty ? '无标题' : title;
  final n = text.runes.length;
  final size = n <= 6 ? 92.0 : n <= 12 ? 68.0 : n <= 20 ? 52.0 : 42.0;
  final maxLines = n <= 6 ? 2 : n <= 12 ? 3 : n <= 20 ? 4 : 6;
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: fg, height: 1.4),
    ),
    maxLines: maxLines,
    ellipsis: '…',
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: 750 - 64 - 56);
  tp.paint(canvas, Offset(60, 56 + (780 - tp.height) / 2));
}

(Color, Color) _palette(int id) {
  const p = [
    (Color(0xFFF2EDFE), Color(0xFF4A2E8F)),
    (Color(0xFFE7F4EE), Color(0xFF1F5C46)),
    (Color(0xFFFCF0E3), Color(0xFF7A4A15)),
    (Color(0xFFE9F0FC), Color(0xFF1E4A78)),
    (Color(0xFFFAEDF2), Color(0xFF7C2C49)),
  ];
  return p[id % p.length];
}
