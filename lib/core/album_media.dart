import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:photo_manager/photo_manager.dart';

/// 相册访问的三种状态。
///
/// `partial` 是 Android 14+ 的「仅允许访问部分照片」。它不是错误，
/// 页面照常能进，只是列表残缺 —— 所以单独一个值，不并入 denied。
enum AlbumAccess { full, partial, denied }

/// 选出来的图片：始终以字节形式在内存里流转。
///
/// 为什么不传文件路径：裁剪页要用 `instantiateImageCodec` 解码，
/// 上传又要 `PUT` 字节流，两处都需要 bytes。中间落一份临时文件
/// 只会多出「什么时候清理」这个麻烦，而且 0 压缩方案下文件可能 20 MB，
/// 写盘再读一遍纯属浪费。
class PickedImage {
  const PickedImage(this.bytes, this.ext);

  final Uint8List bytes;
  final String ext;

  int get size => bytes.lengthInBytes;
}

/// 相册里选中的一段视频：只要地址和文件名，元数据交给原生探测。
///
/// 故意不带字节与文件路径：视频动辄上百 MB，任何一步「先读出来」
/// 都会把内存或磁盘拖下水。
class PickedVideoAsset {
  const PickedVideoAsset({required this.uri, required this.name});

  /// MediaStore 的 `content://` 地址，原生通道可直接流式读取。
  final String uri;

  /// DISPLAY_NAME，例如 `VID_20260101_120000.mp4`。用来校验扩展名。
  final String name;
}

/// 一张「还没读字节」的本地图片来源。
///
/// 为什么不在选完的那一刻就把字节读出来：一条图文最多 9 张、单张 20MB，
/// 9 份全拿在手里就是 180MB，中低端机直接 OOM。
/// 这里只记「去哪儿拿」，轮到它上传时再读、读完立刻落盘、立刻丢引用，
/// 内存里任何时刻都只有一张。
class ImageSource {
  const ImageSource._({this.asset, this.filePath});

  factory ImageSource.ofAsset(AssetEntity asset) => ImageSource._(asset: asset);

  factory ImageSource.ofFile(String path) => ImageSource._(filePath: path);

  /// 相册里的那张（走 photo_manager）。
  final AssetEntity? asset;

  /// 系统文件选择器给的真实路径（走 file_picker）。
  final String? filePath;

  /// 读原图字节。读不出来返回 null，调用方跳过这一张即可。
  Future<PickedImage?> read() async {
    final a = asset;
    if (a != null) return AlbumMedia.fromAsset(a);

    final p = filePath;
    if (p == null) return null;
    final bytes = await File(p).readAsBytes();
    if (bytes.isEmpty) return null;
    return PickedImage(bytes, AlbumMedia.extOf(p));
  }
}

/// 相册底层能力：权限、相册列表、分页、零权限降级。
///
/// 这里不画任何界面，也不做业务判断；UI 都在 `features/picker/`。
/// 按项目的板块归属规则，不画界面的能力放 `core/`。
class AlbumMedia {
  AlbumMedia._();

  /// 图片与视频各要一套权限（2026-11-18 起视频也走这条路）。
  ///
  /// Android 13+ 是两条独立权限（`READ_MEDIA_IMAGES` / `READ_MEDIA_VIDEO`），
  /// 分开请求，系统弹出来的文案才和用户正在做的事对得上：
  /// 选图时问「照片」，选视频时问「视频」。合并成 common 会弹
  /// 「照片和视频」，用户会以为自己被多要了一项权限。
  ///
  /// `mediaLocation: false` 不变：要了它就得在清单里多声明一条权限，
  /// 上架材料也要跟着改，而我们只用得到文件本身。
  static PermissionRequestOption _optionFor(AssetType kind) =>
      PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: kind == AssetType.video
              ? RequestType.video
              : RequestType.image,
          mediaLocation: false,
        ),
      );

  /// **必须显式传排序**。
  ///
  /// photo_manager 不传 filterOption 时，Android 端拼出来的查询只有
  /// `LIMIT 80 OFFSET 0`，没有任何 ORDER BY，MediaStore 就按扫描/插入顺序
  /// 返回 —— 表现为「最老的照片排在最上面」，用户会以为相册坏了。
  ///
  /// `createDate` 对应 MediaStore 的 DATE_ADDED（文件加入手机的时间），
  /// 与系统相册 App 的「按时间排序」口径一致；asc=false 即最新在最上。
  static final _imageFilter = FilterOptionGroup(
    orders: const <OrderOption>[
      OrderOption(type: OrderOptionType.createDate, asc: false),
    ],
  );

  /// 只读当前状态，不会弹系统框。
  static Future<AlbumAccess> currentAccess({
    AssetType kind = AssetType.image,
  }) async {
    final state = await PhotoManager.getPermissionState(
      requestOption: _optionFor(kind),
    );
    return _map(state);
  }

  /// 触发系统权限框。调用方必须先弹过自己的说明框。
  static Future<AlbumAccess> requestAccess({
    AssetType kind = AssetType.image,
  }) async {
    final state = await PhotoManager.requestPermissionExtend(
      requestOption: _optionFor(kind),
    );
    return _map(state);
  }

  static AlbumAccess _map(PermissionState state) {
    switch (state) {
      case PermissionState.authorized:
        return AlbumAccess.full;
      case PermissionState.limited:
        return AlbumAccess.partial;
      case PermissionState.denied:
      case PermissionState.restricted:
      case PermissionState.notDetermined:
        return AlbumAccess.denied;
    }
  }

  /// 跳系统应用详情页。这条路径 100% 有反应，是权限被拒后的兜底。
  static Future<void> openSettings() => PhotoManager.openSetting();

  /// Android 14+ 的「管理已允许的照片」。
  ///
  /// 注意：这个 API 在 Android 13 及以下是空实现，点了可能什么也不发生。
  /// 调用方必须自己加 loading、回来重读权限、状态没变就转 `openSettings`，
  /// 否则用户看到的是一个「死按钮」。
  static Future<void> managePartial({
    AssetType kind = AssetType.image,
  }) =>
      PhotoManager.presentLimited(
        type: kind == AssetType.video
            ? RequestType.video
            : RequestType.image,
      );

  /// 相册列表。空相册直接过滤掉，避免点进去一片空白。
  ///
  /// 读的是 MediaStore 的 BUCKET_ID（本质是文件所在目录），
  /// 不是系统相册 App 里的「逻辑相册」。用户如果问「我建的相册呢」：
  /// 得用文件管理真把图片移动进那个目录，光在相册 App 里分组没用。
  ///
  /// filterOption 会随 AssetPathEntity 一起传给分页查询，
  /// 所以这里传一次，后面每一页都是同一个时间倒序。
  static Future<List<AssetPathEntity>> albums({
    AssetType kind = AssetType.image,
  }) async {
    final list = await PhotoManager.getAssetPathList(
      type: kind == AssetType.video
          ? RequestType.video
          : RequestType.image,
      hasAll: true,
      filterOption: _imageFilter,
    );
    // photo_manager 3.x 的张数是异步的，不能同步读。
    // 空相册直接过滤掉，避免点进去一片空白。
    final out = <AssetPathEntity>[];
    for (final album in list) {
      if (await album.assetCountAsync > 0) out.add(album);
    }
    return out;
  }

  /// 「最近」= hasAll 生成的全量相册。每次进相册都从这里开始。
  static AssetPathEntity recentOf(List<AssetPathEntity> albums) =>
      albums.firstWhere((a) => a.isAll, orElse: () => albums.first);

  /// 分页取某一相册下的图片。每页 80 张，滚动到底部附近再取下一页。
  static Future<List<AssetEntity>> assets(AssetPathEntity album, int page) =>
      album.getAssetListPaged(page: page, size: 80);

  /// 相册页选中一张 → 读原图字节。
  ///
  /// 不做压缩、不缩放：需求方定的是「原图直传，落库多大就是多大」。
  /// 裁剪是用户在裁剪页里主动做的另一个动作，不属于压缩。
  static Future<PickedImage?> fromAsset(AssetEntity asset) async {
    final file = await asset.file;
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    return PickedImage(bytes, extOf(file.path));
  }

  /// 相册页选中一段视频 → 拿到 uri 与文件名。
  ///
  /// 不读字节、不复制到缓存：`getMediaUrl()` 返回的正是 MediaStore 的
  /// content uri，交给原生通道流式上传即可。200MB 的视频读进内存会 OOM，
  /// `originFile` 又会先复制一份到缓存目录，同样是几百 MB 的写盘。
  ///
  /// 文件名（`titleAsync`）要做扩展名校验：`.avi` 当成 mp4 传上去，
  /// 服务端会存成一个谁都放不出来的帖子。
  static Future<PickedVideoAsset?> fromVideoAsset(AssetEntity asset) async {
    final uri = await asset.getMediaUrl();
    if (uri == null || uri.isEmpty) return null;
    return PickedVideoAsset(uri: uri, name: await asset.titleAsync);
  }

  /// 降级入口：系统文件选择器（SAF），零权限也能用。
  ///
  /// **2026-11-18 起不再被任何页面调用**：需求方要求「发布图文和视频
  /// 强制使用相册权限，被拒就引导去设置」，不允许出现不弹权限的选择路径。
  /// 方法保留是因为它本身没坏，将来若要恢复降级可以直接接回去。
  ///
  /// 用 ACTION_OPEN_DOCUMENT 而不是 image/* 的 ACTION_GET_CONTENT，
  /// 后者在 Android 13+ 会被系统强制换成 Photo Picker，
  /// 那样就看不到自己建的文件夹了 —— 这正是自建相册页要解决的问题。
  ///
  /// 注意 `FileType.custom` 才是 ACTION_OPEN_DOCUMENT；`FileType.image`
  /// 走的是 GET_CONTENT，落到的正是我们要躲开的那个 Photo Picker。
  static Future<PickedImage?> pickSystemFile() async {
    final list = await pickSystemFiles(maxCount: 1);
    if (list.isEmpty) return null;
    return list.first.read();
  }

  /// 多选版本的降级入口。返回的是「取件单」，不占内存。
  ///
  /// file_picker 13 的 `pickFiles` 本身就在 Android 上固定 `allowMultiple: true`
  /// （见 android_file_picker 的 `_pickFilesInternal`），单选要用 `pickFile`。
  /// 这里用 custom + 扩展名，落到 `ACTION_OPEN_DOCUMENT`：
  /// 既躲开了 Photo Picker，也能一次选多张。
  static Future<List<ImageSource>> pickSystemFiles({int maxCount = 9}) async {
    // file_picker 13 的 pickFiles 直接返回 List<PlatformFile>，
    // 取消时是空列表而不是 null。
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
      // 0 压缩：需求方定的是原图直传，落库多大就是多大。
      compressionQuality: 0,
    );
    if (files.isEmpty) return const [];
    final out = <ImageSource>[];
    for (final f in files) {
      final p = f.path;
      if (p == null) continue;
      out.add(ImageSource.ofFile(p));
      if (out.length >= maxCount) break;
    }
    return out;
  }

  /// 从文件名取扩展名（小写、不带点）。
  ///
  /// 只认白名单里的四种，其余一律归成 jpg —— 服务端会按这个 ext
  /// 生成对象 key 和 Content-Type，不能让奇怪的扩展名混进去。
  static String extOf(String path) {
    final dot = path.lastIndexOf('.');
    if (dot < 0) return 'jpg';
    final ext = path.substring(dot + 1).toLowerCase();
    const allowed = {'jpg', 'jpeg', 'png', 'webp'};
    return allowed.contains(ext) ? ext : 'jpg';
  }
}
