package com.example.woaikan

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * 视频探元数据 + 截封面。
 *
 * 为什么自己写而不用 video_thumbnail：那个包 0.5.6 的 android/build.gradle 里
 * 还写着 `jcenter()`，这个仓库在新版 Gradle 已移除，插件连配置都过不了，
 * 而且它已经停更。系统自带的 MediaMetadataRetriever 就够用，几十行、零依赖。
 *
 * 为什么不用 video_player 初始化来拿宽高：视频现在是从 SAF 拿到的 content:// uri，
 * 播放器初始化要起一整套解码器，只为读三个数字太重了；
 * MediaMetadataRetriever 直接读容器头，几百毫秒都不用。
 *
 * 取名 ThumbnailExtractor 是沿用第一版的类名（当时只截封面），
 * 现在多了一件事：顺手把宽高、时长、旋转角一起读出来。
 */
class ThumbnailExtractor(private val context: Context) {

    companion object {
        const val CHANNEL = "com.example.woaikan/thumbnail"
    }

    private val pool = Executors.newSingleThreadExecutor { r ->
        Thread(r, "wak-thumbnail").apply { isDaemon = true }
    }
    private val main = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "probe" -> probe(call, result)
            else -> result.notImplemented()
        }
    }

    /**
     * 取文件字节数。
     *
     * 2026-11-18 加：视频改走相册权限后，Dart 侧拿到的是 photo_manager 的
     * content:// 地址，没有文件路径可以 `length()`；而「200MB 上限」必须在
     * 选完就挡掉，不能等上传到一半才失败。
     *
     * 相册的 content:// 问 ContentResolver，解析下载的裸路径直接读 File。
     * 读不到就返回 0 —— 上层把它当作「未知大小」放行，服务端还有一道校验。
     */
    private fun fileSizeOf(uri: String): Long {
        return try {
            if (uri.startsWith("/")) {
                File(uri).length()
            } else {
                context.contentResolver.query(
                    Uri.parse(uri),
                    arrayOf(MediaStore.MediaColumns.SIZE),
                    null,
                    null,
                    null
                )?.use { c -> if (c.moveToFirst()) c.getLong(0) else 0L } ?: 0L
            }
        } catch (_: Throwable) {
            0L
        }
    }

    /**
     * 参数：uri（content://，SAF 选的视频）/ timeMs / maxWidth / outDir
     * 返回：宽高、时长、封面路径；封面截不出来时 coverPath 为空串（允许封面留空）。
     */
    private fun probe(call: MethodCall, result: MethodChannel.Result) {
        val uri = call.argument<String>("uri").orEmpty()
        val outDir = call.argument<String>("outDir").orEmpty()
        val timeMs = (call.argument<Number>("timeMs"))?.toLong() ?: 500L
        val maxWidth = call.argument<Int>("maxWidth") ?: 1280

        if (uri.isEmpty() || outDir.isEmpty()) {
            result.error("BAD_ARGS", "缺少 uri 或 outDir", null)
            return
        }

        // 解码一帧是几十到几百毫秒的阻塞操作，必须离开主线程，
        // 否则 Dart 侧 await 期间整个界面会僵住。
        pool.execute {
            var retriever: MediaMetadataRetriever? = null
            var frame: Bitmap? = null
            var scaled: Bitmap? = null
            var rotated: Bitmap? = null

            try {
                retriever = MediaMetadataRetriever()
                // 相册选的视频传 content://；解析下载的视频传本机绝对路径。
                // 裸路径用 setDataSource(path)，content:// 用 setDataSource(context, uri)，
                // 两条路都支持，Dart 侧不用区分。
                if (uri.startsWith("/")) {
                    retriever.setDataSource(uri)
                } else {
                    retriever.setDataSource(context, Uri.parse(uri))
                }

                var width = retriever
                    .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                    ?.toIntOrNull() ?: 0
                var height = retriever
                    .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                    ?.toIntOrNull() ?: 0
                val durationMs = retriever
                    .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                    ?.toLongOrNull() ?: 0L
                val rotation = retriever
                    .extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                    ?.toIntOrNull() ?: 0

                // 竖屏视频在容器里通常是「横向存储 + rotation=90」。
                // 不换过来的话，瀑布流会按 16:9 给它留位置，实际画面是竖的，卡片变形。
                if (rotation == 90 || rotation == 270) {
                    val t = width
                    width = height
                    height = t
                }

                // 半秒处取不到（极短视频）时退回第 0 帧，总比没有封面好。
                // OPTION_CLOSEST_SYNC 取「离目标时间最近的关键帧」，比逐帧精确更快。
                frame = retriever.getFrameAtTime(
                    timeMs * 1000,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC
                ) ?: retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)

                var coverPath = ""
                var coverWidth = 0
                var coverHeight = 0

                val src = frame
                if (src != null && src.width > 0 && src.height > 0) {
                    // getFrameAtTime 给的是容器里的原始帧，没解旋转；
                    // 要自己转，否则封面会躺倒 90 度。
                    rotated = if (rotation != 0) {
                        val m = Matrix().apply { postRotate(rotation.toFloat()) }
                        Bitmap.createBitmap(src, 0, 0, src.width, src.height, m, true)
                    } else {
                        src
                    }

                    val ratio = if (rotated!!.width > maxWidth) {
                        maxWidth.toFloat() / rotated!!.width
                    } else {
                        1f
                    }
                    scaled = if (ratio < 1f) {
                        Bitmap.createScaledBitmap(
                            rotated!!,
                            (rotated!!.width * ratio).toInt().coerceAtLeast(1),
                            (rotated!!.height * ratio).toInt().coerceAtLeast(1),
                            true
                        )
                    } else {
                        rotated!!
                    }

                    coverWidth = scaled!!.width
                    coverHeight = scaled!!.height

                    val dir = File(outDir)
                    if (!dir.exists()) dir.mkdirs()
                    val out = File(dir, "wak_cover_${System.currentTimeMillis()}.jpg")
                    FileOutputStream(out).use { fos ->
                        scaled!!.compress(Bitmap.CompressFormat.JPEG, 82, fos)
                    }
                    coverPath = out.absolutePath
                }

                val payload = mapOf(
                    "width" to width,
                    "height" to height,
                    "durationMs" to durationMs,
                    "rotation" to rotation,
                    "size" to fileSizeOf(uri),
                    "coverPath" to coverPath,
                    "coverWidth" to coverWidth,
                    "coverHeight" to coverHeight,
                )
                main.post { result.success(payload) }
            } catch (e: Throwable) {
                // 探不到元数据不等于不能发：宽高留 0，瀑布流退回默认比例，
                // 封面留空，发布照常。
                main.post {
                    result.success(
                        mapOf(
                            "width" to 0,
                            "height" to 0,
                            "durationMs" to 0L,
                            "rotation" to 0,
                            "size" to fileSizeOf(uri),
                            "coverPath" to "",
                            "coverWidth" to 0,
                            "coverHeight" to 0,
                        )
                    )
                }
            } finally {
                if (scaled != null && scaled !== rotated) scaled!!.recycle()
                if (rotated != null && rotated !== frame) rotated!!.recycle()
                frame?.recycle()
                try {
                    retriever?.release()
                } catch (_: Throwable) {
                }
            }
        }
    }
}
