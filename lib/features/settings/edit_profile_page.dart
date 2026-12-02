import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/api_client.dart';
import '../../core/profile_cover_cache.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/user_avatar.dart';
import '../auth/auth_store.dart';
import '../picker/album_picker.dart';
import 'settings_widgets.dart';

/// 编辑资料 · 设置页唯一的资料修改入口。
///
/// 只改数据库 users 表里用户能自己编辑的五个字段：
/// 头像 / 昵称 / 个人介绍 / 出生日期 / 性别。
/// 会员码、靓号、角色、状态一律不出现在这一页，也不进请求体。
///
/// 头像走独立的「选图 → 裁剪 → 直传 COS → commit」链路，改完立即落库；
/// 其余四项点「保存」一次提交，服务端按白名单更新。
class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const EditProfilePage());

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  final _nicknameCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();

  String? _birthday;
  String _gender = 'unknown';
  bool _saving = false;
  bool _uploading = false;
  bool _uploadingCover = false;

  @override
  void initState() {
    super.initState();
    final user = AuthStore.instance.user;
    if (user != null) {
      _nicknameCtrl.text = user.nickname;
      _bioCtrl.text = user.bio;
      _birthday = user.birthday;
      _gender = user.gender.isEmpty ? 'unknown' : user.gender;
    }
  }

  @override
  void dispose() {
    _nicknameCtrl.dispose();
    _bioCtrl.dispose();
    super.dispose();
  }

  void _tip(String text, {AppToastTone tone = AppToastTone.info}) {
    if (!mounted) return;
    AppToast.show(context, text, tone: tone);
  }

  Future<void> _changeAvatar() async {
    if (_uploading) return;
    try {
      final image = await AlbumPicker.pickAvatar(context);
      if (image == null || !mounted) return;
      setState(() => _uploading = true);
      await AuthStore.instance.uploadAvatar(bytes: image.bytes, ext: image.ext);
      if (mounted) setState(() {});
      _tip('头像已更新', tone: AppToastTone.success);
    } on ApiException catch (e) {
      _tip(e.message);
    } catch (_) {
      _tip('头像上传失败，请重试');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// 换个人主页背景图。
  ///
  /// 走原图不裁剪（`pickImage`）：背景在个人主页里按 16:9 cover 显示，
  /// 不需要预先裁成矩形；头像才必须 1:1，所以头像走 `pickAvatar`。
  Future<void> _changeCover() async {
    if (_uploadingCover) return;
    try {
      final image = await AlbumPicker.pickImage(context);
      if (image == null || !mounted) return;
      setState(() => _uploadingCover = true);
      await AuthStore.instance.uploadCover(bytes: image.bytes, ext: image.ext);
      if (mounted) setState(() {});
      _tip('背景图已更新', tone: AppToastTone.success);
    } on ApiException catch (e) {
      _tip(e.message);
    } catch (_) {
      _tip('背景图上传失败，请重试');
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final parsed = _birthday == null ? null : DateTime.tryParse(_birthday!);
    final initial = (parsed == null || parsed.isAfter(now))
        ? DateTime(now.year - 20, now.month, now.day)
        : parsed;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: '选择出生日期',
    );
    if (picked == null) return;
    setState(() => _birthday = _fmtDate(picked));
  }

  /// DATE 列要 'yyyy-MM-dd'，这里必须补零。
  /// 与上传对象路径「日期不补零」是两码事，不要混用规则。
  static String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    final nickname = _nicknameCtrl.text.trim();
    if (nickname.isEmpty) {
      _tip('昵称不能为空');
      return;
    }
    setState(() => _saving = true);
    try {
      await AuthStore.instance.updateProfile(
        nickname: nickname,
        bio: _bioCtrl.text.trim(),
        gender: _gender,
        birthday: _birthday,
      );
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      _tip(e.message);
    } catch (_) {
      _tip('保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 背景图缩略预览。有磁盘缓存直接用，没有就退回网络图。
  Widget _coverPreview(String url) {
    if (url.isEmpty) {
      return const DecoratedBox(
        decoration: BoxDecoration(gradient: AppColors.brandGradient),
      );
    }
    final f = ProfileCoverCache.instance.fileSync(url);
    if (f != null) {
      return Image.file(
        f,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthStore.instance.user;
    if (user == null) return const SizedBox.shrink();
    final name = user.nickname.isEmpty ? '?' : user.nickname.characters.first;

    return SettingsScaffold(
      title: '编辑资料',
      children: [
        // ---- 头像 ----
        Container(
          padding: const EdgeInsets.symmetric(vertical: 20),
          decoration: BoxDecoration(
            color: AppColors.settingsCard,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              UserAvatar(
                size: 72,
                url: user.avatarUrl,
                fallbackText: name,
                gradient: AppColors.brandGradient,
                fontSize: 27,
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: _uploading ? null : _changeAvatar,
                icon: _uploading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.photo_camera_outlined, size: 16),
                label: Text(_uploading ? '上传中…' : '更换头像'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  textStyle: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ---- 主页背景图 ----
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            color: AppColors.settingsCard,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 96,
                  height: 54,
                  child: _coverPreview(user.coverUrl),
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '主页背景图',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      '显示比例 16:9，不裁剪',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: _uploadingCover ? null : _changeCover,
                child: Text(
                  _uploadingCover ? '上传中…' : '更换',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ---- 文本资料 ----
        _field(
          label: '昵称',
          child: TextField(
            controller: _nicknameCtrl,
            maxLength: 32,
            decoration: _inputDecoration('请输入昵称'),
            style: const TextStyle(fontSize: 14),
          ),
        ),
        _field(
          label: '个人介绍',
          child: TextField(
            controller: _bioCtrl,
            maxLength: 80,
            maxLines: 3,
            decoration: _inputDecoration('介绍一下自己'),
            style: const TextStyle(fontSize: 14),
          ),
        ),

        // ---- 出生日期 ----
        _field(
          label: '出生日期',
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _birthday ?? '未填写',
                  style: TextStyle(
                    fontSize: 14,
                    color: _birthday == null
                        ? AppColors.textTertiary
                        : AppColors.textPrimary,
                  ),
                ),
              ),
              if (_birthday != null)
                TextButton(
                  onPressed: () => setState(() => _birthday = null),
                  child: const Text('清除', style: TextStyle(fontSize: 12)),
                ),
              TextButton(
                onPressed: _pickBirthday,
                child: const Text('选择', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),

        // ---- 性别 ----
        _field(
          label: '性别',
          child: SegmentedButton<String>(
            segments: const <ButtonSegment<String>>[
              ButtonSegment<String>(value: 'male', label: Text('男')),
              ButtonSegment<String>(value: 'female', label: Text('女')),
              ButtonSegment<String>(value: 'unknown', label: Text('保密')),
            ],
            selected: <String>{_gender},
            onSelectionChanged: (v) => setState(() => _gender = v.first),
            style: ButtonStyle(
              textStyle: WidgetStateProperty.all(
                const TextStyle(fontSize: 12.5),
              ),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ),

        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 46,
          child: FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('保存', style: TextStyle(fontSize: 15)),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            '可修改：头像、昵称、个人介绍、出生日期、性别',
            style: TextStyle(fontSize: 11.5, color: AppColors.textTertiary),
          ),
        ),
      ],
    );
  }

  Widget _field({required String label, required Widget child}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        decoration: BoxDecoration(
          color: AppColors.settingsCard,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 13, color: AppColors.textTertiary),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(vertical: 8),
    filled: true,
    fillColor: AppColors.settingsCard,
    border: InputBorder.none,
    counterStyle: const TextStyle(fontSize: 10, color: AppColors.textTertiary),
  );
}
