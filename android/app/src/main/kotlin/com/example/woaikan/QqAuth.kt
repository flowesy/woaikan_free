package com.example.woaikan

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.tencent.tauth.IUiListener
import com.tencent.tauth.Tencent
import com.tencent.tauth.UiError
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * QQ 登录的原生通道。
 *
 * 为什么必须放原生：QQ 互联的移动应用只给 Android SDK（libs/open_sdk_lite.jar），
 * 没有纯 Dart 等价物 —— Web 端 OAuth 只对「网站应用」类型开放。
 *
 * 这里**只负责拿到 access_token + openid**，不做任何身份判断。
 * openid 由服务端用 AppKey 再找 QQ 复核一次，客户端传上去的只用于比对和日志。
 * 详见 GoAiKanHd/internal/usr/qq.go。
 *
 * 返回给 Dart 的结构：
 *   { "accessToken": String, "openid": String, "expiresIn": Long }
 * 失败统一走 result.error(code, message)，code 取值见各 finishError 调用点。
 */
class QqAuth(private val activity: Activity) {

    companion object {
        const val CHANNEL = "com.example.woaikan/qq_auth"

        /**
         * QQ 互联「我爱看」的 AppID。
         *
         * 公开信息，客户端必须内置。**AppKey 只在服务端 `.env`**，
         * 任何情况下都不要出现在客户端代码里。
         *
         * 改这个值必须同步改 AndroidManifest.xml 里 AuthActivity 的
         * `android:scheme="tencent<AppID>"`，否则授权完成回不到 App。
         */
        private const val APP_ID = "1000000000"

        /**
         * 申请的权限范围。不能传空串，否则拿不到昵称头像。
         * `all` = 应用已申请的全部权限，最稳的写法。
         */
        private const val SCOPE = "all"

        /**
         * 兜底：Activity 万一被重建，pending 结果就没人接了。
         * 存一份静态的，Dart 下次进登录页用 consumePending 取走，
         * 避免「用户授权完了，App 什么反应都没有」。
         */
        private var orphan: Map<String, Any?>? = null

        /**
         * 一次授权最多允许挂多久。超过就认为回调已经丢了，允许重新发起。
         *
         * 为什么需要：`pending` 只在 onComplete / onError / onCancel 里才会清空。
         * 只要三个回调有一个不来（Activity 重建、QQ 被系统杀掉、用户从最近任务划走），
         * pending 就永久不为 null，用户之后每次点都会收到「上一次还没结束」，
         * 只能杀进程才能恢复。
         */
        private const val PENDING_TIMEOUT_MS = 60 * 1000L
    }

    private var pending: MethodChannel.Result? = null

    /** pending 的发起时刻，配合 [PENDING_TIMEOUT_MS] 做超时兜底。 */
    private var pendingAt = 0L

    /** 懒初始化：QQ 没装、也没走网页授权时，不创建实例就不产生任何开销。 */
    private val tencent: Tencent by lazy {
        // 传 applicationContext 而不是 activity，避免 SDK 内部长期持有页面导致泄漏。
        Tencent.createInstance(APP_ID, activity.applicationContext)
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isInstalled" -> result.success(isQqInstalled())
            "login" -> login(result)
            "consumePending" -> {
                val o = orphan
                orphan = null
                result.success(o)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * 由 `MainActivity.onActivityResult` 转发进来。**这一步不能省。**
     *
     * 少了它的表现很有迷惑性：**授权页能正常弹出、也能点授权，
     * 但回到 App 后一直转圈**（Dart 侧 await 悬挂），
     * 再点一次还会提示「上一次 QQ 授权还没结束」。
     */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        Tencent.onActivityResultData(requestCode, resultCode, data, listener)
    }

    /** QQ 或 TIM 任一装了就能走客户端授权；都没装时 SDK 会自动降级到网页。 */
    private fun isQqInstalled(): Boolean =
        installed("com.tencent.mobileqq") || installed("com.tencent.tim")

    private fun installed(pkg: String): Boolean = try {
        activity.packageManager.getPackageInfo(pkg, 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    private fun login(result: MethodChannel.Result) {
        // 防重入：连点两下时第二下直接拒绝，不能让两个授权流程同时跑
        if (pending != null) {
            val age = System.currentTimeMillis() - pendingAt
            if (age < PENDING_TIMEOUT_MS) {
                result.error("BUSY", "上一次 QQ 授权还没结束，请稍候", null)
                return
            }
            // 已经挂了太久，上一次的回调基本不会再来，丢弃让用户重来
            pending = null
        }
        pending = result
        pendingAt = System.currentTimeMillis()

        activity.runOnUiThread {
            try {
                // ⚠️ 这一行不能删。QQ SDK 3.5.7 起新增设备信息权限开关：
                // 未显式置为「已授权」时，SDK 会在真正发起登录**之前**直接拦下，
                // 回一句「用户未授权，暂时无法使用QQ登录及其分享功能」——连授权页都不弹。
                // 第二参数必须传机型，腾讯 MSDK 文档明确要求。
                //
                // 放在这里而不是 Application.onCreate：这一句等于「同意 SDK 读取设备信息」，
                // 启动就调属于未经同意采集。能走到 login() 说明用户已在登录页，
                // 此刻调用才合规。
                Tencent.setIsPermissionGranted(true, Build.MODEL)
                tencent.login(activity, SCOPE, listener)
            } catch (t: Throwable) {
                // 常见：SDK 初始化失败、AppID 与控制台不匹配、scheme 没配对
                finishError("SDK_ERROR", t.message ?: t.javaClass.simpleName)
            }
        }
    }

    private val listener = object : IUiListener {
        override fun onComplete(response: Any?) {
            try {
                val json = JSONObject(response.toString())
                val token = json.optString("access_token")
                val openid = json.optString("openid")
                if (token.isEmpty() || openid.isEmpty()) {
                    finishError("NO_TOKEN", "QQ 没有返回 access_token 或 openid")
                    return
                }
                finishOk(
                    mapOf(
                        "accessToken" to token,
                        "openid" to openid,
                        "expiresIn" to json.optLong("expires_in", 0L),
                    )
                )
            } catch (t: Throwable) {
                finishError("PARSE_FAILED", t.message ?: "解析 QQ 返回失败")
            }
        }

        override fun onError(e: UiError?) {
            // errorCode 常见值：100044 未授权、100030 版本过低、-6 已取消
            val msg = e?.errorMessage?.takeIf { it.isNotBlank() }
                ?: e?.errorDetail?.takeIf { it.isNotBlank() }
                ?: "QQ 授权失败"
            finishError("QQ_ERROR", msg, e?.errorCode)
        }

        override fun onCancel() {
            finishError("CANCELLED", "已取消 QQ 授权")
        }

        override fun onWarning(code: Int) {
            // 只是提示（例如没装 QQ 转为网页授权），不影响结果，忽略
        }
    }

    private fun finishOk(data: Map<String, Any?>) {
        val r = pending
        val age = System.currentTimeMillis() - pendingAt
        pending = null
        // 超过等待窗口才回来的结果：Dart 那边已经超时抛过异常了，
        // 再往它那个 Result 上回一次会打 "Reply already submitted"。
        // 改存 orphan，用户下次进登录页还能用 consumePending 捞回来。
        if (r == null || age > PENDING_TIMEOUT_MS) {
            orphan = data
            return
        }
        activity.runOnUiThread { r.success(data) }
    }

    private fun finishError(code: String, message: String, detail: Int? = null) {
        val r = pending
        pending = null
        if (r == null) return
        activity.runOnUiThread { r.error(code, message, detail) }
    }
}
