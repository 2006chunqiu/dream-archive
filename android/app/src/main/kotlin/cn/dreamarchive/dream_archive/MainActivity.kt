package cn.dreamarchive.dream_archive

import android.content.pm.PackageManager
import android.os.Build
import android.content.Intent
import android.net.Uri
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "cn.dreamarchive.dream_archive/app_info"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openSource" -> {
                        val target = Uri.parse(call.argument<String>("url").orEmpty())
                        if (target.scheme != "https" || target.host.isNullOrBlank() || target.userInfo != null) {
                            result.success(false)
                        } else {
                            result.success(runCatching {
                                startActivity(Intent(Intent.ACTION_VIEW, target).addCategory(Intent.CATEGORY_BROWSABLE))
                                true
                            }.getOrDefault(false))
                        }
                    }
                    "saveArchive" -> {
                        if (pending != null) {
                            result.error("BUSY", "An export is in progress", null)
                        } else {
                            val request = ExportRequest(
                                call.argument<Map<String,String>>("texts").orEmpty(),
                                call.argument<Map<String,String>>("audio").orEmpty(),
                                result
                            )
                            pending = request
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/zip"
                                putExtra(Intent.EXTRA_TITLE, call.argument<String>("filename") ?: "dreams.zip")
                            }
                            try {
                                @Suppress("DEPRECATION")
                                startActivityForResult(intent, exportRequestCode)
                            } catch (_: Exception) {
                                pending = null
                                result.error("SAVE", "Document picker unavailable", null)
                            }
                        }
                    }
                    "version" -> result.success(readVersion())
                    else -> result.notImplemented()
                }
            }
    }

    private val exportRequestCode = 6142
    private data class ExportRequest(val texts: Map<String,String>, val audio: Map<String,String>, val callback: MethodChannel.Result)
    private var pending: ExportRequest? = null

    @Deprecated("Compatibility with FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != exportRequestCode) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val task = pending ?: return
        pending = null
        val target = data?.data
        if (resultCode != RESULT_OK || target == null || target.scheme != "content") {
            task.callback.success(false)
            return
        }
        // 流式拷贝录音，避免大文件常驻内存。文件名只来自数字 ID。
        Thread {
            val written = runCatching {
                val base = File(filesDir, "dream_archive").canonicalFile
                val allowed = setOf(File(base,"recordings"), File(base,"incoming"))
                val files = task.audio.mapValues { (name, path) ->
                    val file = File(path).canonicalFile
                    require(name.matches(Regex("recordings/dream_[0-9]+[.]m4a")))
                    require(file.parentFile in allowed && file.isFile && file.extension == "m4a")
                    file
                }
                val out = requireNotNull(contentResolver.openOutputStream(target, "w"))
                ZipOutputStream(out.buffered()).use { zip ->
                    task.texts.forEach { (name,text) ->
                        require(name in setOf("manifest.json","dreams.json","creations.json","context.json"))
                        zip.putNextEntry(ZipEntry(name))
                        zip.write(text.toByteArray(Charsets.UTF_8))
                        zip.closeEntry()
                    }
                    files.forEach { (name,file) ->
                        zip.putNextEntry(ZipEntry(name))
                        file.inputStream().use { it.copyTo(zip) }
                        zip.closeEntry()
                    }
                }
            }.isSuccess
            runOnUiThread {
                if (written) task.callback.success(true)
                else task.callback.error("SAVE","Archive incomplete",null)
            }
        }.start()
    }

    /// 读取系统里实际安装的版本号，供「检查更新」比对使用。
    private fun readVersion(): Map<String, Any?> {
        return try {
            val info: android.content.pm.PackageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0L))
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, 0)
            }
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode.toInt()
            } else {
                @Suppress("DEPRECATION")
                info.versionCode
            }
            mapOf("versionName" to (info.versionName ?: ""), "versionCode" to code)
        } catch (e: Exception) {
            mapOf("versionName" to "", "versionCode" to 0)
        }
    }
}