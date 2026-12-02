/// 账号模型。字段与服务端 `user` 对象一一对应。
///
/// 刻意没有 phone / email —— 那是「钥匙」的属性，属于 user_identities，
/// 不随账号资料返回。会员码是本项目独有的展示号码。
class AppUser {
  const AppUser({
    required this.id,
    required this.nickname,
    this.memberCode,
    this.isVanity = false,
    this.avatarUrl = '',
    this.coverUrl = '',
    this.bio = '',
    this.gender = 'unknown',
    this.birthday,
    this.role = 'user',
    this.vipExpireAt,
    this.createdAt,
    this.boundProviders = const <String>[],
    this.identities = const <BoundIdentity>[],
  });

  final int id;
  final String nickname;
  final int? memberCode;

  /// 是否靓号。由后台手工设置，客户端只用来显示「靓号」标识，
  /// 不做任何号码段判断——号码规则归后台。
  final bool isVanity;

  final String avatarUrl;

  /// 个人主页背景图完整 URL；空串表示未设置，界面用品牌渐变兜底。
  final String coverUrl;

  final String bio;
  final String gender;

  /// 生日，'yyyy-MM-dd'；null = 未填写。数据库是 DATE 列、允许 NULL。
  final String? birthday;
  final String role;
  final DateTime? vipExpireAt;
  final DateTime? createdAt;

  /// 已绑定的登录方式：email / qq / phone。
  ///
  /// 只有 `GET /usr/profile` 会返回，登录响应里是空数组。
  /// 设置页据此显示「已绑定」还是「未绑定」，不要在前端猜。
  final List<String> boundProviders;

  /// 绑定明细：脱敏值 + 绑定时间。
  ///
  /// 只有 `GET /usr/profile` 返回。注销页要显示「邮箱 a***@qq.com」，
  /// 光靠 provider 说不出绑的是哪一个。
  final List<BoundIdentity> identities;

  /// 某种登录方式是否已绑定。
  bool hasProvider(String provider) => boundProviders.contains(provider);

  /// 取某种登录方式的绑定明细，没绑返回 null。
  BoundIdentity? identityOf(String provider) {
    for (final it in identities) {
      if (it.provider == provider) return it;
    }
    return null;
  }

  bool get isVip => vipExpireAt != null && vipExpireAt!.isAfter(DateTime.now());

  /// 会员码展示。
  ///
  /// **原样显示，不补零**：号码由后台手工指定，设成 888 就显示 888，
  /// 补成 00888 会让用户以为号码变了。普通号本身就是 5 位（10100 起），
  /// 不需要对齐。
  String get memberCodeLabel => memberCode?.toString() ?? '—';

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: (json['id'] as num).toInt(),
      nickname: json['nickname'] as String? ?? '',
      memberCode: (json['memberCode'] as num?)?.toInt(),
      isVanity: json['isVanity'] as bool? ?? false,
      avatarUrl: json['avatarUrl'] as String? ?? '',
      coverUrl: json['coverUrl'] as String? ?? '',
      bio: json['bio'] as String? ?? '',
      gender: json['gender'] as String? ?? 'unknown',
      birthday: json['birthday'] as String?,
      role: json['role'] as String? ?? 'user',
      vipExpireAt: _parseTime(json['vipExpireAt']),
      createdAt: _parseTime(json['createdAt']),
      boundProviders:
          (json['boundProviders'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
      identities:
          (json['identities'] as List<dynamic>?)
              ?.map((e) => BoundIdentity.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const <BoundIdentity>[],
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'nickname': nickname,
    'memberCode': memberCode,
    'isVanity': isVanity,
    'avatarUrl': avatarUrl,
    'coverUrl': coverUrl,
    'bio': bio,
    'gender': gender,
    'birthday': birthday,
    'role': role,
    'vipExpireAt': vipExpireAt?.toIso8601String(),
    'createdAt': createdAt?.toIso8601String(),
    'boundProviders': boundProviders,
    'identities': identities.map((e) => e.toJson()).toList(),
  };

  static DateTime? _parseTime(dynamic v) {
    if (v == null) return null;
    return DateTime.tryParse(v.toString());
  }
}

/// 一条已绑定的登录方式。
///
/// `masked` 是服务端算好的脱敏值（a***@qq.com / 尾号1234 / 138****8000），
/// 客户端只负责显示，不做任何字符串处理——脱敏规则只有服务端一份。
class BoundIdentity {
  const BoundIdentity({
    required this.provider,
    required this.masked,
    this.boundAt,
  });

  final String provider;
  final String masked;
  final DateTime? boundAt;

  factory BoundIdentity.fromJson(Map<String, dynamic> json) => BoundIdentity(
    provider: json['provider'] as String? ?? '',
    masked: json['masked'] as String? ?? '',
    boundAt: AppUser._parseTime(json['boundAt']),
  );

  Map<String, dynamic> toJson() => {
    'provider': provider,
    'masked': masked,
    'boundAt': boundAt?.toIso8601String(),
  };
}

/// 登录结果。四种登录方式成功后结构完全相同，客户端只写一套解析。
class LoginResult {
  const LoginResult({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.isNewUser,
    required this.user,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final bool isNewUser;
  final AppUser user;

  factory LoginResult.fromJson(Map<String, dynamic> json) => LoginResult(
    accessToken: json['accessToken'] as String,
    refreshToken: json['refreshToken'] as String,
    expiresIn: (json['expiresIn'] as num?)?.toInt() ?? 7200,
    isNewUser: json['isNewUser'] as bool? ?? false,
    user: AppUser.fromJson(json['user'] as Map<String, dynamic>),
  );
}

/// 刷新令牌的返回。每次刷新都会换新的 refresh（轮换）。
class TokenPair {
  const TokenPair({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;

  factory TokenPair.fromJson(Map<String, dynamic> json) => TokenPair(
    accessToken: json['accessToken'] as String,
    refreshToken: json['refreshToken'] as String,
    expiresIn: (json['expiresIn'] as num?)?.toInt() ?? 7200,
  );
}

/// 发码结果。只给倒计时用，不含验证码。
class SendCodeResult {
  const SendCodeResult({required this.expiresIn, required this.cooldown});

  final int expiresIn;
  final int cooldown;

  /// 客户端**不解析**服务端可能回显的 devCode。
  /// 验证码必须由用户从邮件里自己抄，任何自动填都会让验证码形同虚设。
  /// 服务端那个开关叫 DEV_MODE，只由 .env 控制，正式环境为 false。
  factory SendCodeResult.fromJson(Map<String, dynamic> json) => SendCodeResult(
    expiresIn: (json['expiresIn'] as num?)?.toInt() ?? 300,
    cooldown: (json['cooldown'] as num?)?.toInt() ?? 60,
  );
}
