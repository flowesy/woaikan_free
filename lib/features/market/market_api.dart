import 'dart:async';
import 'dart:typed_data';

import '../../core/api_client.dart';
import '../upload/upload_api.dart';
import 'product_cache.dart';

/// 商城：商品、订单、地址、提现。
///
/// 与后端的约定（`internal/market`）：
/// - 价格单位是**爱看点**，不是钱。100 点 = 1 元只是提现口径，界面上不换算成大数字。
/// - 钱在买家确认收货前由平台托管，所以「卖家已处理」不等于「已到账」。
/// - 每笔订单只含一件商品（不做购物车），商品信息是下单那一刻的快照。

/// 商品。
class MarketProduct {
  const MarketProduct({
    required this.id,
    required this.sellerId,
    this.sellerName = '',
    this.sellerAvatar = '',
    this.title = '',
    this.description = '',
    this.itemType = 'physical',
    this.pricePoints = 0,
    this.originPoints = 0,
    this.coverUrl = '',
    this.coverWidth = 0,
    this.coverHeight = 0,
    this.stock = 0,
    this.soldCount = 0,
    this.status = 'on',
    this.reviewNote = '',
    this.createdAt = '',
    this.images = const [],
  });

  final int id;
  final int sellerId;
  final String sellerName;
  final String sellerAvatar;
  final String title;
  final String description;

  /// physical = 实物（要地址），virtual = 虚拟（不要地址）。
  final String itemType;
  final int pricePoints;
  final int originPoints;
  final String coverUrl;
  final int coverWidth;
  final int coverHeight;
  final int stock;
  final int soldCount;
  final String status;
  /// 驳回理由，只有卖家本人拿到的详情/列表里才有值。
  final String reviewNote;
  final String createdAt;
  final List<MarketImage> images;

  bool get isVirtual => itemType == 'virtual';
  bool get isOn => status == 'on';
  bool get soldOut => stock <= 0;

  /// 封面宽高比。没有就退回 1:1，列表不跳版靠它。
  double get aspectRatio {
    if (coverWidth > 0 && coverHeight > 0) {
      return coverWidth / coverHeight;
    }
    return 1;
  }

  factory MarketProduct.fromJson(Map<String, dynamic> j) {
    final raw = j['images'];
    return MarketProduct(
      id: (j['id'] as num?)?.toInt() ?? 0,
      sellerId: (j['sellerId'] as num?)?.toInt() ?? 0,
      sellerName: j['sellerName'] as String? ?? '',
      sellerAvatar: j['sellerAvatar'] as String? ?? '',
      title: j['title'] as String? ?? '',
      description: j['description'] as String? ?? '',
      itemType: j['itemType'] as String? ?? 'physical',
      pricePoints: (j['pricePoints'] as num?)?.toInt() ?? 0,
      originPoints: (j['originPoints'] as num?)?.toInt() ?? 0,
      coverUrl: j['coverUrl'] as String? ?? '',
      coverWidth: (j['coverWidth'] as num?)?.toInt() ?? 0,
      coverHeight: (j['coverHeight'] as num?)?.toInt() ?? 0,
      stock: (j['stock'] as num?)?.toInt() ?? 0,
      soldCount: (j['soldCount'] as num?)?.toInt() ?? 0,
      status: j['status'] as String? ?? 'on',
      reviewNote: j['reviewNote'] as String? ?? '',
      createdAt: j['createdAt'] as String? ?? '',
      images: raw is List
          ? raw
              .whereType<Map>()
              .map((e) => MarketImage.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }
}

class MarketImage {
  const MarketImage({this.url = '', this.width = 0, this.height = 0});

  final String url;
  final int width;
  final int height;

  factory MarketImage.fromJson(Map<String, dynamic> j) => MarketImage(
        url: j['url'] as String? ?? '',
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'key': url,
        'width': width,
        'height': height,
      };
}

/// 订单。
class MarketOrder {
  const MarketOrder({
    required this.id,
    this.orderNo = '',
    this.buyerId = 0,
    this.buyerName = '',
    this.buyerAvatar = '',
    this.sellerId = 0,
    this.sellerName = '',
    this.sellerAvatar = '',
    this.productId = 0,
    this.title = '',
    this.coverUrl = '',
    this.itemType = 'physical',
    this.unitPoints = 0,
    this.quantity = 1,
    this.totalPoints = 0,
    this.feePoints = 0,
    this.sellerPoints = 0,
    this.status = 'paid',
    this.addrName = '',
    this.addrPhone = '',
    this.addrDetail = '',
    this.createdAt = '',
    this.handledAt = '',
    this.autoConfirmAt = '',
    this.doneAt = '',
    this.closedAt = '',
  });

  final int id;
  final String orderNo;
  final int buyerId;
  final String buyerName;
  final String buyerAvatar;
  final int sellerId;
  final String sellerName;
  final String sellerAvatar;
  final int productId;
  final String title;
  final String coverUrl;
  final String itemType;
  final int unitPoints;
  final int quantity;
  final int totalPoints;
  final int feePoints;
  final int sellerPoints;

  /// paid / processing / done / cancelled / refunding / refunded
  final String status;
  final String addrName;
  final String addrPhone;
  final String addrDetail;
  final String createdAt;
  final String handledAt;
  final String autoConfirmAt;
  final String doneAt;
  final String closedAt;

  bool get isVirtual => itemType == 'virtual';

  /// 状态文案。托管中 / 待确认 这几个词要和文档一致，别在页面里各写一套。
  String statusText(bool asSeller) {
    switch (status) {
      case 'paid':
        return asSeller ? '待你处理' : '等待卖家处理';
      case 'processing':
        return asSeller ? '等待买家确认' : '待确认收货';
      case 'done':
        return '已完成';
      case 'cancelled':
        return '已取消（已退款）';
      case 'refunding':
        return '退款处理中';
      case 'refunded':
        return '已退款';
    }
    return status;
  }

  /// 钱现在在哪。买家最关心这个，所以单独一句。
  String get escrowText {
    switch (status) {
      case 'paid':
      case 'processing':
      case 'refunding':
        return '爱看点由平台托管中';
      case 'done':
        return '已转给卖家';
      case 'cancelled':
      case 'refunded':
        return '已原路退回买家';
    }
    return '';
  }

  factory MarketOrder.fromJson(Map<String, dynamic> j) => MarketOrder(
        id: (j['id'] as num?)?.toInt() ?? 0,
        orderNo: j['orderNo'] as String? ?? '',
        buyerId: (j['buyerId'] as num?)?.toInt() ?? 0,
        buyerName: j['buyerName'] as String? ?? '',
        buyerAvatar: j['buyerAvatar'] as String? ?? '',
        sellerId: (j['sellerId'] as num?)?.toInt() ?? 0,
        sellerName: j['sellerName'] as String? ?? '',
        sellerAvatar: j['sellerAvatar'] as String? ?? '',
        productId: (j['productId'] as num?)?.toInt() ?? 0,
        title: j['title'] as String? ?? '',
        coverUrl: j['coverUrl'] as String? ?? '',
        itemType: j['itemType'] as String? ?? 'physical',
        unitPoints: (j['unitPoints'] as num?)?.toInt() ?? 0,
        quantity: (j['quantity'] as num?)?.toInt() ?? 1,
        totalPoints: (j['totalPoints'] as num?)?.toInt() ?? 0,
        feePoints: (j['feePoints'] as num?)?.toInt() ?? 0,
        sellerPoints: (j['sellerPoints'] as num?)?.toInt() ?? 0,
        status: j['status'] as String? ?? 'paid',
        addrName: j['addrName'] as String? ?? '',
        addrPhone: j['addrPhone'] as String? ?? '',
        addrDetail: j['addrDetail'] as String? ?? '',
        createdAt: j['createdAt'] as String? ?? '',
        handledAt: j['handledAt'] as String? ?? '',
        autoConfirmAt: j['autoConfirmAt'] as String? ?? '',
        doneAt: j['doneAt'] as String? ?? '',
        closedAt: j['closedAt'] as String? ?? '',
      );
}

/// 收货地址。
class MarketAddress {
  const MarketAddress({
    this.id = 0,
    this.name = '',
    this.phone = '',
    this.detail = '',
    this.isDefault = false,
  });

  final int id;
  final String name;
  final String phone;
  final String detail;
  final bool isDefault;

  String get oneLine => '$name $phone\n$detail';
  bool get isUsable => name.isNotEmpty && phone.isNotEmpty && detail.isNotEmpty;

  factory MarketAddress.fromJson(Map<String, dynamic> j) => MarketAddress(
        id: (j['id'] as num?)?.toInt() ?? 0,
        name: j['name'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        detail: j['detail'] as String? ?? '',
        isDefault: j['isDefault'] == true,
      );
}

/// 提现记录。
class MarketWithdrawal {
  const MarketWithdrawal({
    this.id = 0,
    this.points = 0,
    this.yuan = '',
    this.account = '',
    this.status = 'pending',
    this.adminNote = '',
    this.createdAt = '',
  });

  final int id;
  final int points;
  final String yuan;
  final String account;
  final String status;
  final String adminNote;
  final String createdAt;

  String get statusText {
    switch (status) {
      case 'pending':
        return '审核中';
      case 'approved':
        return '已打款';
      case 'rejected':
        return '已驳回';
    }
    return status;
  }

  factory MarketWithdrawal.fromJson(Map<String, dynamic> j) => MarketWithdrawal(
        id: (j['id'] as num?)?.toInt() ?? 0,
        points: (j['points'] as num?)?.toInt() ?? 0,
        yuan: j['yuan'] as String? ?? '',
        account: j['account'] as String? ?? '',
        status: j['status'] as String? ?? 'pending',
        adminNote: j['adminNote'] as String? ?? '',
        createdAt: j['createdAt'] as String? ?? '',
      );
}

/// 商城配置（抽成 / 提现门槛 / 汇率），只读，改在后台。
class MarketSettings {
  const MarketSettings({
    this.withdrawMinPoints = 1000,
    this.pointsPerYuan = 100,
  });

  final int withdrawMinPoints;
  final int pointsPerYuan;

  factory MarketSettings.fromJson(Map<String, dynamic> j) => MarketSettings(
        withdrawMinPoints: (j['withdrawMinPoints'] as num?)?.toInt() ?? 1000,
        pointsPerYuan: (j['withdrawPointsPerYuan'] as num?)?.toInt() ?? 100,
      );
}

class MarketApi {
  MarketApi._();

  static List<MarketProduct> _products(Map<String, dynamic>? d) {
    final raw = d?['items'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => MarketProduct.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// 商城列表。[type] 为空表示全部。
  static Future<List<MarketProduct>> list({
    String type = '',
    int cursor = 0,
    int limit = 20,
  }) async {
    final q = StringBuffer('/market/products?limit=$limit');
    if (type.isNotEmpty) q.write('&type=$type');
    if (cursor > 0) q.write('&cursor=$cursor');
    try {
      final data = await ApiClient.get(q.toString());
      // 只有公共列表的第一页进快照；翻页不写，否则缓存的是「第 3 页」
      // 却按第一页读，用户会看到半截列表。
      if (cursor == 0) unawaited(ProductCache.writeList(type, data));
      return _products(data);
    } catch (_) {
      if (cursor == 0) {
        final cached = await ProductCache.readList(type);
        if (cached != null) return _products(cached);
      }
      rethrow;
    }
  }

  static Future<MarketProduct> detail(int id) async {
    final d = await ApiClient.get('/market/product/$id');
    return MarketProduct.fromJson(d ?? const {});
  }

  /// 发布。images 里的 key 是上传后拿到的 object_key。
  static Future<MarketProduct> publish({
    required String title,
    required String description,
    required String itemType,
    required int pricePoints,
    required int stock,
    required List<MarketImage> images,
  }) async {
    final d = await ApiClient.post('/market/products', {
      'title': title,
      'description': description,
      'itemType': itemType,
      'pricePoints': pricePoints,
      'stock': stock,
      'images': images.map((e) => e.toJson()).toList(),
    });
    return MarketProduct.fromJson(d ?? const {});
  }

  static Future<List<MarketProduct>> myProducts({
    int cursor = 0,
    String status = '',
  }) async {
    final q = StringBuffer('/market/my/products?limit=20');
    if (cursor > 0) q.write('&cursor=$cursor');
    if (status.isNotEmpty) q.write('&status=$status');
    return _products(await ApiClient.get(q.toString()));
  }

  /// 驳回后修改重提。images 为空 = 保留原图（服务端不回滚图片）。
  static Future<MarketProduct> revise({
    required int id,
    required String title,
    required String description,
    required String itemType,
    required int pricePoints,
    int originPoints = 0,
    required int stock,
    List<MarketImage> images = const [],
  }) async {
    final d = await ApiClient.post('/market/product/$id/revise', {
      'title': title,
      'description': description,
      'itemType': itemType,
      'pricePoints': pricePoints,
      'originPoints': originPoints,
      'stock': stock,
      'images': images.map((e) => e.toJson()).toList(),
    });
    return MarketProduct.fromJson(d ?? const {});
  }

  static Future<void> setStatus(int id, String status) async {
    await ApiClient.post('/market/product/$id/status', {'status': status});
  }

  static Future<void> remove(int id) async {
    await ApiClient.delete('/market/product/$id');
  }

  /// 下单。实物不传 addressId 时后端用默认地址，没有就报「需要收货地址」。
  static Future<MarketOrder> placeOrder({
    required int productId,
    int quantity = 1,
    int addressId = 0,
  }) async {
    final d = await ApiClient.post('/market/orders', {
      'productId': productId,
      'quantity': quantity,
      'addressId': addressId,
    });
    return MarketOrder.fromJson(d ?? const {});
  }

  static Future<List<MarketOrder>> orders({
    String role = 'buy',
    int cursor = 0,
  }) async {
    final q = StringBuffer('/market/orders?role=$role&limit=20');
    if (cursor > 0) q.write('&cursor=$cursor');
    final d = await ApiClient.get(q.toString());
    final raw = d?['items'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => MarketOrder.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static Future<MarketOrder> order(int id) async {
    final d = await ApiClient.get('/market/order/$id');
    return MarketOrder.fromJson(d ?? const {});
  }

  static Future<void> handle(int id) async {
    await ApiClient.post('/market/order/$id/handle', const {});
  }

  static Future<void> confirm(int id) async {
    await ApiClient.post('/market/order/$id/confirm', const {});
  }

  static Future<void> cancel(int id) async {
    await ApiClient.post('/market/order/$id/cancel', const {});
  }

  static Future<void> applyRefund(int id, String reason) async {
    await ApiClient.post('/market/order/$id/refund', {'reason': reason});
  }

  static Future<List<MarketAddress>> addresses() async {
    final d = await ApiClient.get('/market/addresses');
    final raw = d?['items'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => MarketAddress.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static Future<int> saveAddress(MarketAddress a) async {
    final d = await ApiClient.post('/market/addresses', {
      'id': a.id,
      'name': a.name,
      'phone': a.phone,
      'detail': a.detail,
      'isDefault': a.isDefault,
    });
    return (d?['id'] as num?)?.toInt() ?? 0;
  }

  static Future<void> deleteAddress(int id) async {
    await ApiClient.delete('/market/address/$id');
  }

  static Future<List<MarketWithdrawal>> withdrawals() async {
    final d = await ApiClient.get('/market/withdrawals');
    final raw = d?['items'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => MarketWithdrawal.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static Future<MarketWithdrawal> applyWithdraw(int points, String account) async {
    final d = await ApiClient.post('/market/withdrawals', {
      'points': points,
      'account': account,
    });
    return MarketWithdrawal.fromJson(d ?? const {});
  }

  /// 配置：提现门槛、汇率、抽成。
  ///
  /// 从服务端读而不是写死在客户端：门槛在后台随时改，
  /// 写死的话用户会看到「至少 1000」然后填 900 被拒。
  /// 商品图上传：签票 → 直传 COS → 返回 object_key。
  ///
  /// 不复用头像/文章两条通道：头像那条会把 key 记进「待提交头像」，
  /// 文章那条要求文章已经存在——商品图在商品创建之前就要传完。
  static Future<String> uploadImage(Uint8List bytes, String ext) async {
    final d = await ApiClient.post('/market/image/ticket', {
      'ext': ext,
      'size': bytes.lengthInBytes,
    });
    final ticket = UploadTicket.fromJson(d ?? const {});
    await UploadApi.putObject(ticket, bytes);
    return ticket.key;
  }

  static Future<MarketSettings> config() async {
    final d = await ApiClient.get('/market/config');
    return MarketSettings.fromJson(d ?? const {});
  }
}
