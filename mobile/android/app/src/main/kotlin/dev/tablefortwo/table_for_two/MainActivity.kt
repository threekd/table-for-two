package dev.tablefortwo.table_for_two

import io.flutter.embedding.android.FlutterActivity

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

@Suppress("DEPRECATION")
class MainActivity : FlutterActivity() {
    @Volatile private var openedUpdate = false
    override fun onNewIntent(intent: Intent) {
        if (intent.action == UpdateService.OPEN) openedUpdate = true
        super.onNewIntent(intent)
    }
    private val flags get() = if (Build.VERSION.SDK_INT >= 28)
        PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
    private fun build(info: PackageInfo) = if (Build.VERSION.SDK_INT >= 28)
        info.longVersionCode else info.versionCode.toLong()
    private fun signers(info: PackageInfo) = if (Build.VERSION.SDK_INT >= 28)
        info.signingInfo?.apkContentsSigners?.toSet().orEmpty() else info.signatures?.toSet().orEmpty()

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        openedUpdate = intent.action == UpdateService.OPEN
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "table_for_two/camera").setMethodCallHandler { call, result ->
            if (call.method == "settings") {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                result.success(null)
            } else result.notImplemented()
        }
        MethodChannel(messenger, "table_for_two/reading").setMethodCallHandler { call, result ->
            if (call.method == "keepOn") {
                val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                result.success(null)
            } else result.notImplemented()
        }
        MethodChannel(messenger, "table_for_two/updates", io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()).setMethodCallHandler { call, result ->
            try {
                val current = packageManager.getPackageInfo(packageName, flags)
                when (call.method) {
                    "version" -> result.success(mapOf("name" to current.versionName, "code" to build(current),
                        "abi" to Build.SUPPORTED_ABIS.firstOrNull()))
                    "openUpdate" -> {
                        val open = openedUpdate
                        openedUpdate = false
                        result.success(open)
                    }
                    "notifications" -> runOnUiThread {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 703)
                        }
                        result.success(null)
                    }
                    "status" -> result.success(UpdateService.status(requireNotNull(call.argument<String>("digest"))))
                    "pause" -> {
                        UpdateService.active?.paused = true
                        result.success(null)
                    }
                    "download" -> {
                        val url = java.net.URL(requireNotNull(call.argument<String>("url")))
                        val code = requireNotNull(call.argument<Int>("code"))
                        val size = requireNotNull(call.argument<Number>("size")).toLong()
                        val digest = requireNotNull(call.argument<String>("digest"))
                        require(url.protocol == "https" || (packageName.endsWith(".updatecheck")
                            && url.protocol == "http" && url.host == "127.0.0.1" && url.port == 18182))
                        require(url.path == "/api/v1/app-updates/android/$code/download" &&
                            code > build(current) && size in 1L..536870912L && digest.matches(Regex("[0-9a-f]{64}")))
                        UpdateService.begin(applicationContext, UpdateTransfer(applicationContext, code, size,
                            digest, url, requireNotNull(call.argument<String>("token")), call.argument<Boolean>("metered") == true))
                        result.success(null)
                    }
                    "metered" -> result.success(getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered)
                    "install", "verify" -> {
                        val code = requireNotNull(call.argument<Number>("code")).toLong()
                        val file = File(cacheDir, "updates/$code.apk")
                        val candidate = requireNotNull(packageManager.getPackageArchiveInfo(file.path, flags))
                        val signatures = signers(current)
                        require(candidate.packageName == packageName && build(candidate) == code &&
                            candidate.versionName == call.argument<String>("name") && code > build(current) &&
                            signatures.isNotEmpty() && signatures == signers(candidate))
                        if (call.method == "verify") {
                            result.success("verified")
                        } else {
                            val permission = Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()
                            val intent = if (permission) {
                                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                            } else {
                                val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
                                Intent(Intent.ACTION_VIEW).setDataAndType(uri,"application/vnd.android.package-archive")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            runOnUiThread {
                                try {
                                    startActivity(intent)
                                    result.success(if (permission) "settings" else "opened")
                                } catch (e: Exception) {
                                    result.error("installer", "无法打开系统安装界面", null)
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("invalid", "无法核对安装包或设备信息", null)
            }
        }
    }
}
