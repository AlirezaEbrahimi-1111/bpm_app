package com.malek.bpm

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 🔧 باز شدنِ مستقیمِ کار با لمسِ نوتیفیکیشن: سرور پوشِ متریکس را با
 * url = "malekbpm://task/<id>" می‌فرستد؛ اندروید با این لینک همین اکتیویتی
 * را باز می‌کند و لینک از طریقِ کانالِ زیر به فلاتر داده می‌شود.
 *  - getInitialLink: لینکی که اپ با آن (از حالتِ بسته) باز شده
 *  - onLink: لینکِ جدید وقتی اپ از قبل باز بوده (onNewIntent)
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var initialLink: String? = null
    private var initialShare: Map<String, Any>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialLink = linkOf(intent)
        initialShare = shareOf(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "malekbpm/deeplink").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialLink" -> {
                        result.success(initialLink)
                        initialLink = null
                    }
                    // محتوایی که از برنامه‌ی دیگری با «اشتراک‌گذاری» به اپ داده شده
                    "getInitialShare" -> {
                        result.success(initialShare)
                        initialShare = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
        // 🔧 طبق درخواست: اشتراک‌گذاریِ عکسِ چت با منویِ اشتراکِ گوشی
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "malekbpm/share")
            .setMethodCallHandler { call, result ->
                if (call.method == "saveToGallery") {
                    saveToGallery(
                        File(call.argument<String>("path")!!),
                        call.argument<String>("mime") ?: "image/jpeg",
                        result,
                    )
                    return@setMethodCallHandler
                }
                if (call.method != "shareFile") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val path = call.argument<String>("path")!!
                    val mime = call.argument<String>("mime") ?: "image/*"
                    val uri = FileProvider.getUriForFile(this, "$packageName.bpmshare", File(path))
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = mime
                        putExtra(Intent.EXTRA_STREAM, uri)
                        // 🔧 طبق درخواست: پنجره‌ی اشتراک‌گذاریِ خودِ گوشی با همه‌ی اپ‌ها
                        // (گالری، درایو، بلوتوث، Nearby و …) — ClipData لازم است تا
                        // اجازه‌ی خواندنِ فایل به هر اپی که انتخاب شود هم برسد
                        clipData = android.content.ClipData.newRawUri("", uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    val chooser = Intent.createChooser(send, "اشتراک‌گذاری").apply {
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(chooser)
                    result.success(true)
                } catch (e: Throwable) {
                    result.error("share", e.message, null)
                }
            }
        // پوش‌های یک کار با بازشدنِ آن از نوارِ اعلان پاک می‌شوند (notification_tray.dart)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "malekbpm/notifications")
            .setMethodCallHandler { call, result ->
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                when (call.method) {
                    "hasActive" -> result.success(manager.activeNotifications.isNotEmpty())
                    "cancelMatching" -> {
                        val items = call.arguments as? List<*> ?: emptyList<Any>()
                        val wanted = items.mapNotNull { it as? Map<*, *> }
                            .map { normalize(it["title"]) to normalize(it["message"]) }
                            .toSet()
                        for (active in manager.activeNotifications) {
                            val extras = active.notification.extras
                            val title = normalize(extras.getCharSequence(Notification.EXTRA_TITLE))
                            val text = normalize(extras.getCharSequence(Notification.EXTRA_TEXT))
                            val bigText = normalize(extras.getCharSequence(Notification.EXTRA_BIG_TEXT))
                            if ((title to text) in wanted || (title to bigText) in wanted) {
                                manager.cancel(active.tag, active.id)
                            }
                        }
                        result.success(null)
                    }
                    // 🔧 همگام‌سازی با سرور (notification_tray.dart → syncWithServer):
                    // فهرستِ اعلان‌هایِ فعلیِ نوار با شناسه‌ی گفتگو/اعلانِ سرور
                    "snapshot" -> {
                        val list = ArrayList<Map<String, Any?>>()
                        for (active in manager.activeNotifications) {
                            val n = active.notification
                            if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) continue
                            val ex = n.extras
                            list.add(mapOf(
                                "tag" to active.tag,
                                "id" to active.id,
                                "conv" to ex.getString("bpm_chat_conv"),
                                "nid" to ex.getString(NotifTag.KEY_NID),
                                "title" to normalize(ex.getCharSequence(Notification.EXTRA_TITLE)),
                                "text" to normalize(ex.getCharSequence(Notification.EXTRA_TEXT)),
                            ))
                        }
                        result.success(list)
                    }
                    "cancelKeys" -> {
                        val items = call.arguments as? List<*> ?: emptyList<Any>()
                        for (it in items) {
                            val m = it as? Map<*, *> ?: continue
                            val id = (m["id"] as? Number)?.toInt() ?: continue
                            manager.cancel(m["tag"] as? String, id)
                        }
                        result.success(null)
                    }
                    // همه‌ی اعلان‌هایِ یک یا چند گفتگو (حتی جمع‌شده‌ها که متنشان «N پیام جدید» است)
                    "cancelChats" -> {
                        val ids = (call.arguments as? List<*> ?: emptyList<Any>())
                            .map { it.toString() }.toSet()
                        for (active in manager.activeNotifications) {
                            val conv = active.notification.extras.getString("bpm_chat_conv")
                            if (conv != null && conv in ids) manager.cancel(active.tag, active.id)
                        }
                        result.success(null)
                    }
                    "takeClicks" -> result.success(NotifTag.takeClicks(this))
                    // توکنِ ورود برایِ همگام‌سازیِ پس‌زمینه (TraySync)؛ null = خروج
                    "setSyncAuth" -> {
                        TraySync.setAuth(this, call.argument<String>("token"), call.argument<String>("base"))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // ───── ذخیره‌ی عکسِ چت در گالری (آلبومِ BPM) ─────
    private var pendingSave: (() -> Unit)? = null
    private var pendingSaveResult: MethodChannel.Result? = null

    private fun saveToGallery(file: File, mime: String, result: MethodChannel.Result) {
        val permission = Manifest.permission.WRITE_EXTERNAL_STORAGE
        // از اندروید ۱۰ به بعد نوشتن در MediaStore اجازه نمی‌خواهد
        if (Build.VERSION.SDK_INT in Build.VERSION_CODES.M until Build.VERSION_CODES.Q &&
            checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED
        ) {
            pendingSaveResult?.error("permission", null, null)
            pendingSaveResult = result
            pendingSave = { writeToGallery(file, mime, result) }
            requestPermissions(arrayOf(permission), SAVE_REQUEST)
            return
        }
        writeToGallery(file, mime, result)
    }

    private fun writeToGallery(file: File, mime: String, result: MethodChannel.Result) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, file.name)
                    put(MediaStore.Images.Media.MIME_TYPE, mime)
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/BPM")
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(
                    MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values
                )!!
                try {
                    contentResolver.openOutputStream(uri)!!.use { out ->
                        file.inputStream().use { it.copyTo(out) }
                    }
                } catch (e: Throwable) {
                    contentResolver.delete(uri, null, null)
                    throw e
                }
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
            } else {
                @Suppress("DEPRECATION")
                val pictures = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
                val target = File(File(pictures, "BPM").apply { mkdirs() }, file.name)
                file.copyTo(target, overwrite = true)
                MediaScannerConnection.scanFile(this, arrayOf(target.path), arrayOf(mime), null)
            }
            result.success(true)
        } catch (e: Throwable) {
            result.error("save", e.message, null)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode != SAVE_REQUEST) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
            return
        }
        val save = pendingSave
        val result = pendingSaveResult
        pendingSave = null
        pendingSaveResult = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            save?.invoke()
        } else {
            result?.error("permission", null, null)
        }
    }

    private companion object {
        const val SAVE_REQUEST = 4107
    }

    private fun normalize(value: Any?): String =
        value?.toString()?.trim()?.replace(Regex("\\s+"), " ") ?: ""

    // اعلان‌هایِ دیروز که هنوز «ساعت» دارند، با باز شدنِ اپ «تاریخ» بگیرند (JalaliStamp)
    override fun onResume() {
        super.onResume()
        JalaliStamp.refresh(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        linkOf(intent)?.let { channel?.invokeMethod("onLink", it) }
        shareOf(intent)?.let { channel?.invokeMethod("onShare", it) }
    }

    /**
     * محتوایِ ACTION_SEND / SEND_MULTIPLE: متن + فایل‌ها. فایل‌ها همین حالا در
     * cache کپی می‌شوند (دسترسی به uriِ برنامه‌ی فرستنده موقت است).
     * خروجی: {text, files: [{path, name}]} یا null
     */
    private fun shareOf(intent: Intent?): Map<String, Any>? {
        val action = intent?.action ?: return null
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return null
        // با چرخشِ صفحه/بازسازی، همان اشتراک دوباره پردازش نشود
        intent.action = null
        val uris = mutableListOf<Uri>()
        @Suppress("DEPRECATION")
        if (action == Intent.ACTION_SEND) {
            (intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let { uris.add(it) }
        } else {
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { uris.addAll(it) }
        }
        val dir = File(cacheDir, "share_in").apply { mkdirs() }
        val files = mutableListOf<Map<String, String>>()
        for ((i, uri) in uris.take(10).withIndex()) {
            try {
                var name = "file_$i"
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { c -> if (c.moveToFirst()) c.getString(0)?.let { name = it } }
                if (!name.contains('.')) {
                    val ext = android.webkit.MimeTypeMap.getSingleton()
                        .getExtensionFromMimeType(contentResolver.getType(uri) ?: "")
                    if (ext != null) name = "$name.$ext"
                }
                val safe = name.replace(Regex("[\\\\/:*?\"<>|]"), "_")
                val out = File(dir, "${System.currentTimeMillis()}_${i}_$safe")
                contentResolver.openInputStream(uri)?.use { input ->
                    out.outputStream().use { input.copyTo(it) }
                }
                if (out.length() > 0) files.add(mapOf("path" to out.absolutePath, "name" to name))
            } catch (_: Throwable) {
                // فایلی که خوانده نشد کنار گذاشته می‌شود
            }
        }
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        if (text.isEmpty() && files.isEmpty()) return null
        return mapOf("text" to text, "files" to files)
    }

    private fun linkOf(intent: Intent?): String? {
        val data = intent?.data ?: return null
        return if (data.scheme == "malekbpm") data.toString() else null
    }
}
