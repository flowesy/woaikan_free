package com.example.woaikan

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 应用内更新的原生通道：查安装权限、跳设置页、调起系统安装器、浏览器下载。
 *
 * 为什么不用 url_launcher：项目已有原生 MethodChannel（QQ 登录），
 * 多引一个插件只为了两个 Intent 不划算，而且安装 APK 本来就得写原生代码。
 *
 * 「安装未知应用」是 AppOps 特殊权限：系统不会弹运行时授权框，
 * 也没有回调告诉 Flutter 用户开没开。Dart 侧靠 App 回到前台时重查一次。
 */
class Installer(private val activity: Activity) {

    companion object {
        const val CHANNEL = "com.example.woaikan/installer"
        private const val APK_MIME = "application/vnd.android.package-archive"
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "canInstall" -> result.success(canInstall())
                "openInstallSettings" -> {
                    openInstallSettings()
                    result.success(null)
                }
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrEmpty()) {
                        result.error("BAD_ARG", "缺少 APK 路径", null)
                        return
                    }
                    install(path)
                    result.success(null)
                }
                "openUrl" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrEmpty()) {
                        result.error("BAD_ARG", "缺少下载地址", null)
                        return
                    }
                    activity.startActivity(
                        Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("INSTALLER_ERROR", e.message, null)
        }
    }

    private fun canInstall(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            activity.packageManager.canRequestPackageInstalls()
        } else {
            true
        }

    private fun openInstallSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}")
            )
        } else {
            Intent(Settings.ACTION_SECURITY_SETTINGS)
        }
        activity.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    private fun install(path: String) {
        val file = File(path)
        if (!file.exists()) throw IllegalArgumentException("APK 不存在：$path")
        val uri = FileProvider.getUriForFile(
            activity, "${activity.packageName}.fileprovider", file
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, APK_MIME)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(intent)
    }
}
