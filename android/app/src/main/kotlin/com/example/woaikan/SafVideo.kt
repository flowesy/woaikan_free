package com.example.woaikan

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * 视频选择（SAF）+ 原生流式上传。
 *
 * 为什么不用 file_picker：
 * 它的 `FileType.video` 走的是 `ACTION_GET_CONTENT`（见 android_file_picker-2.1.6
 * 的 FileUtils.kt），Android 13+ 系统会把视频类 GET_CONTENT 换成 Photo Picker
 * 或「没有权限的媒体浏览器」，用户就点不进自己的文件夹、或者点进去一片空白。
 * 只有 `FileType.custom` 才走 `ACTION_OPEN_DOCUMENT`，但那要写死扩展名，
 * 且拿不到「不复制文件」的能力。
 *
 * 所以自己开一条通道：
 *  - pick：`ACTION_OPEN_DOCUMENT` 拿一个 content:// uri（零权限，不需要 READ_MEDIA_VIDEO）
 *  - put ：从 uri 打开 InputStream，直接写进 COS 的 PUT 连接
 *
 * **全程不复制文件。** 以前的做法是先复制进 cacheDir 再上传，一个 200MB 的视频
 * 在手机上占 400MB，传完还得记得删；现在字节从 SAF 流直接进 socket，
 * 磁盘上除了封面那一张 JPG 什么都不多。
 */
class SafVideo(private val activity: Activity) {

    companion object {
        const val CHANNEL = "com.example.woaikan/saf"

        private const val REQ_PICK = 0x5341

        /** 64KB：一次 read/write 的块大小，太小系统调用太密，太大占内存。 */
        private const val BUFFER = 64 * 1024

        /** 进度节流：90ms 一次。再密就是刷 UI，对用户没有意义。 */
        private const val EMIT_INTERVAL_MS = 90L
    }

    private val pool = Executors.newCachedThreadPool { r ->
        Thread(r, "wak-saf").apply { isDaemon = true }
    }
    private val main = Handler(Looper.getMainLooper())

    private var channel: MethodChannel? = null

    /** 一次只能有一个待选：重复调用直接把第二次拒掉，避免结果错位。 */
    private var pendingPick: MethodChannel.Result? = null

    fun attach(ch: MethodChannel) {
        channel = ch
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(result)
            "put" -> put(call, result)
            else -> result.notImplemented()
        }
    }

    // ---- 选择 ----

    private fun pick(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("BUSY", "上一次选择还没结束", null)
            return
        }
        pendingPick = result

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // 故意用 video/* 而不是 EXTRA_MIME_TYPES 白名单：
            // 国内 ROM 常把 mkv 报成 application/octet-stream，
            // 一旦给了 MIME 列表，系统会按列表过滤，mkv 反而看不见。
            // 扩展名在 Dart 侧再校验，宁可让用户选到再告诉他「不支持」，
            // 也不要让文件在选择器里凭空消失。
            type = "video/*"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }

        try {
            activity.startActivityForResult(intent, REQ_PICK)
        } catch (e: Throwable) {
            pendingPick = null
            result.error("NO_PICKER", "这台手机没有可用的文件选择器", null)
        }
    }

    /**
     * 由 MainActivity 转发。
     *
     * @return true 表示这个 requestCode 是本通道的，调用方不必再往别处分发。
     */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_PICK) return false

        val result = pendingPick ?: return true
        pendingPick = null

        val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            result.success(null) // 用户取消，不是错误
            return true
        }

        // 名字和大小在这里一次查完存下来：uid 的临时读权限只在本次 Activity 存活期间有效，
        // 后面 probe 和上传都直接用这两个值，不再回头查。
        var name = ""
        var size = -1L
        try {
            activity.contentResolver.query(uri, null, null, null, null)?.use { c ->
                val nameIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sizeIdx = c.getColumnIndex(OpenableColumns.SIZE)
                if (c.moveToFirst()) {
                    if (nameIdx >= 0) name = c.getString(nameIdx) ?: ""
                    if (sizeIdx >= 0 && !c.isNull(sizeIdx)) size = c.getLong(sizeIdx)
                }
            }
        } catch (_: Throwable) {
            // 查不到名字/大小也能继续：Dart 侧会退回按 mime 推扩展名、按票上的大小上传
        }

        val mime = try {
            activity.contentResolver.getType(uri) ?: ""
        } catch (_: Throwable) {
            ""
        }

        // 有些 ROM 的 provider 不给 OpenableColumns.SIZE（返回 -1）。
        // 再试一次文件描述符的大小：签上传票必须有准确长度，
        // COS 按 Content-Length 校验，差一个字节都会在传完之后失败。
        if (size <= 0) {
            size = try {
                activity.contentResolver.openFileDescriptor(uri, "r")?.use {
                    it.statSize
                } ?: -1L
            } catch (_: Throwable) {
                -1L
            }
        }

        result.success(
            mapOf(
                "uri" to uri.toString(),
                "name" to name,
                "size" to (if (size < 0) 0L else size),
                "mime" to mime,
            )
        )
        return true
    }

    // ---- 上传 ----

    private fun put(call: MethodCall, result: MethodChannel.Result) {
        val uri = call.argument<String>("uri").orEmpty()
        val putUrl = call.argument<String>("putUrl").orEmpty()
        val token = call.argument<String>("token").orEmpty()
        val total = (call.argument<Number>("size"))?.toLong() ?: 0L
        val headers = call.argument<Map<*, *>>("headers")

        if (uri.isEmpty() || putUrl.isEmpty()) {
            result.error("BAD_ARGS", "缺少 uri 或 putUrl", null)
            return
        }

        pool.execute {
            var conn: HttpURLConnection? = null
            try {
                val c = URL(putUrl).openConnection() as HttpURLConnection
                conn = c
                c.requestMethod = "PUT"
                c.doOutput = true
                c.connectTimeout = 20_000
                c.readTimeout = 60_000
                // COS 的预签名 URL 不会重定向；关掉自动跟随可以直接看到 3xx，
                // 而不是跟到一个奇怪的地址上去以后报一个看不懂的错。
                c.instanceFollowRedirects = false

                headers?.forEach { (k, v) ->
                    if (k != null && v != null) {
                        c.setRequestProperty(k.toString(), v.toString())
                    }
                }

                // 固定长度 + 流式写：既不把 200MB 读进内存，也不让底层用 chunked。
                // 预签名是按 URL 签的，chunked 会让 COS 校验失败。
                if (total > 0) c.setFixedLengthStreamingMode(total)

                val input = activity.contentResolver.openInputStream(Uri.parse(uri))
                    ?: throw IOException("打不开这个文件，可能已被移动或删除")
                input.use { ins ->
                    c.outputStream.use { out ->
                        val buf = ByteArray(BUFFER)
                        var sent = 0L
                        var lastEmit = 0L
                        while (true) {
                            val n = ins.read(buf)
                            if (n <= 0) break
                            out.write(buf, 0, n)
                            sent += n
                            val now = System.currentTimeMillis()
                            if (now - lastEmit >= EMIT_INTERVAL_MS) {
                                lastEmit = now
                                emitProgress(token, sent, total)
                            }
                        }
                        out.flush()
                    }
                }

                val code = c.responseCode
                if (code in 200..299) {
                    post { result.success(true) }
                } else {
                    val body = runCatching {
                        c.errorStream?.bufferedReader()?.use { it.readText() }
                    }.getOrNull()
                    val detail = if (body.isNullOrBlank()) "" else "：${body.take(200)}"
                    post { result.error("HTTP_$code", "对象存储返回 $code$detail", code) }
                }
            } catch (e: Throwable) {
                val msg = e.message ?: e.javaClass.simpleName
                post { result.error("PUT_FAILED", msg, null) }
            } finally {
                runCatching { conn?.disconnect() }
            }
        }
    }

    private fun emitProgress(token: String, sent: Long, total: Long) {
        val data = mapOf("token" to token, "sent" to sent, "total" to total)
        main.post { channel?.invokeMethod("progress", data) }
    }

    /** MethodChannel.Result 必须在主线程回调，后台线程直接调会抛异常。 */
    private fun post(block: () -> Unit) {
        main.post(block)
    }
}
