import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../app/theme.dart';
import '../../../widgets/app_sheet.dart';
import 'asset_tile.dart';

/// 相册切换底部弹层。
///
/// 显示封面 + 名字 + 张数，当前项打钩。空相册在 `AlbumMedia.albums()`
/// 里已经过滤掉，这里不会再出现「点进去空空如也」的项。
Future<AssetPathEntity?> showAlbumSheet(
  BuildContext context, {
  required List<AssetPathEntity> albums,
  required String currentId,
}) {
  return showAppSheet<AssetPathEntity>(
    context,
    title: '选择相册',
    child: Flexible(
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: albums.length,
        itemBuilder: (context, index) {
          final album = albums[index];
          final selected = album.id == currentId;
          return ListTile(
            onTap: () => Navigator.of(context).pop(album),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 48,
                height: 48,
                child: _AlbumCover(album: album),
              ),
            ),
            title: Text(
              // 系统给「全部照片」起的名字是 Recent，中文机上会冒英文。
              album.isAll ? '最近' : album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textPrimary,
              ),
            ),
            subtitle: FutureBuilder<int>(
              future: album.assetCountAsync,
              builder: (context, snapshot) => Text(
                '${snapshot.data ?? 0} 张',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            trailing: selected
                ? const Icon(
                    Icons.check_circle,
                    size: 20,
                    color: AppColors.primary,
                  )
                : null,
            selected: selected,
            selectedTileColor: AppColors.primary.withValues(alpha: 0.06),
          );
        },
      ),
    ),
  );
}

class _AlbumCover extends StatefulWidget {
  const _AlbumCover({required this.album});

  final AssetPathEntity album;

  @override
  State<_AlbumCover> createState() => _AlbumCoverState();
}

class _AlbumCoverState extends State<_AlbumCover> {
  late final Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Uint8List?> _load() async {
    final list = await widget.album.getAssetListPaged(page: 0, size: 1);
    if (list.isEmpty) return null;
    final hit = ThumbCache.read(list.first.id);
    if (hit != null) return hit;
    return list.first.thumbnailDataWithSize(const ThumbnailSize(160, 160));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return Container(
            color: AppColors.page,
            child: const Icon(
              Icons.folder_outlined,
              size: 22,
              color: AppColors.textTertiary,
            ),
          );
        }
        return Image.memory(data, fit: BoxFit.cover);
      },
    );
  }
}
