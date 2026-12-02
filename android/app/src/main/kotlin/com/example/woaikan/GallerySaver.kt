package com.example.woaikan

import android.content.ContentValues
import android.media.MediaScannerConnection
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 把 App 缓存里的图片/视频登记到系统相册。
 *
 * 只做「搬登记」，不重新下载、不复制字节 —— MediaStore 用 IS_PENDING 先把
 * 一条记录占住，再把源文件的字节写进去，写完把 IS_PENDING 置 0，相册就可见。
 *
 * 目录固定 DCIM/我爱看app/，图片视频都放这里：
 * 用户在相册里只看到一个「我爱看app」文件夹，不会图片在 Pictures、视频在 Movies
 * 分成两处。DCIM 是系统相册一定扫描的目录，自建子文件夹不会被忽略。
 *
 * 不需要任何存储权限：Android 10+ 的 scoped storage 允许 App 往 MediaStore
 * 写自己的媒体文件；低于 10 的设备走 MediaStore 的兼容路径也一样。
 */
class GallerySaver(private val appContext: android.content.Context) {
    companion object {
        const val CHANNEL = "com.example.woaikan/gallery"
        private const val FOLDER = "我爱看app"
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "save" -> save(call, result)
            else -> result.notImplemented()
        }
    }

    private fun save(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val type = call.argument<String>("type") ?: "image"
        if (path.isNullOrEmpty()) {
            result.error("EMPTY_PATH", "没有文件路径", null)
            return
        }

        val source = File(path)
        if (!source.exists()) {
            result.error("NOT_FOUND", "缓存文件已经不在了", null)
            return
        }

        val isVideo = type == "video"
        val ext = source.extension.ifEmpty { if (isVideo) "mp4" else "jpg" }
        val mime = if (isVideo) "video/$ext" else "image/$ext"
        val name = "WAK_${System.currentTimeMillis()}.$ext"

        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "DCIM/$FOLDER")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }

        val resolver = appContext.contentResolver
        val collection = if (isVideo) {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }

        val uri = resolver.insert(collection, values)
        if (uri == null) {
            result.error("INSERT_FAILED", "系统相册拒绝写入", null)
            return
        }

        try {
            resolver.openOutputStream(uri)?.use { out ->
                source.inputStream().use { input -> input.copyTo(out) }
            } ?: throw IllegalStateException("无法打开相册输出流")

            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)

            // 主动扫一次，部分国产 ROM 不会自动刷新相册列表。
            MediaScannerConnection.scanFile(appContext, arrayOf(uri.toString()), arrayOf(mime), null)
            result.success(uri.toString())
        } catch (e: Exception) {
            try { resolver.delete(uri, null, null) } catch (_: Exception) {}
            result.error("SAVE_FAILED", e.message ?: "保存失败", null)
        }
    }

}
