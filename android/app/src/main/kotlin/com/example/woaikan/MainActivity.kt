package com.example.woaikan

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private var qqAuth: QqAuth? = null
    private var safVideo: SafVideo? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val qq = QqAuth(this)
        qqAuth = qq
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, QqAuth.CHANNEL)
            .setMethodCallHandler { call, result -> qq.handle(call, result) }

        // 应用内更新：安装权限 / 调起系统安装器 / 浏览器兜底下载
        val installer = Installer(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, Installer.CHANNEL)
            .setMethodCallHandler { call, result -> installer.handle(call, result) }

        // 视频选择（SAF）+ 原生流式上传：不走 file_picker 的 GET_CONTENT，
        // 也不把文件复制进 cache —— 详见 SafVideo 的类注释。
        val saf = SafVideo(this)
        safVideo = saf
        val safChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SafVideo.CHANNEL)
        safChannel.setMethodCallHandler { call, result -> saf.handle(call, result) }
        // 上传进度要从原生主动推回 Dart，所以通道必须留给它。
        saf.attach(safChannel)

        // 发视频时探元数据 + 截封面：系统 MediaMetadataRetriever，
        // 替代已停更且不兼容新 Gradle 的 video_thumbnail。
        val thumbs = ThumbnailExtractor(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ThumbnailExtractor.CHANNEL)
            .setMethodCallHandler { call, result -> thumbs.handle(call, result) }

        // 保存解析出的图片/视频到系统相册（DCIM/我爱看app），不需要存储权限。
        val gallery = GallerySaver(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, GallerySaver.CHANNEL)
            .setMethodCallHandler { call, result -> gallery.handle(call, result) }
    }

    /**
     * QQ 授权结果必须从这里转交给 SDK，否则 Dart 侧会一直等不到回调。
     * 详见 QqAuth.onActivityResult 的注释。
     *
     * 视频选择也走这里（ACTION_OPEN_DOCUMENT 只认 startActivityForResult），
     * 先让 SafVideo 认领自己的 requestCode，认领不到再交给 QQ SDK。
     */
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (safVideo?.onActivityResult(requestCode, resultCode, data) == true) return
        qqAuth?.onActivityResult(requestCode, resultCode, data)
    }
}
