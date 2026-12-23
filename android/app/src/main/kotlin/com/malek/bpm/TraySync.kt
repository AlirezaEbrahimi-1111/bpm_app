package com.malek.bpm

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * 🔧 طبق درخواست (۱۴۰۵/۱۰/۰۲): پوشی که در وب خوانده شد، حتی وقتی اپ بسته است
 * از نوارِ گوشی برداشته شود. متریکس پوشِ نامرئی ندارد، پس:
 *  ۱) هر ۱۵ دقیقه (کمترین فاصله‌ی WorkManager) در پس‌زمینه
 *  ۲) هر بار که پوشِ تازه می‌رسد (BpmApplication)
 * اعلان‌هایِ نوار با سرور مقایسه می‌شوند — همان منطقِ push_sync.dart:
 *  - چت (bpm_chat_conv): گفتگویی که پیامِ نخوانده ندارد → برداشته
 *  - بقیه: با شناسه‌ی اعلانِ سرور (NotifTag) یا عنوان+متن؛ خوانده‌شده → برداشته
 *
 * توکنِ ورود را اپ (notification_tray.dart → setSyncAuth) این‌جا می‌دهد و با
 * کلیدِ Android Keystore رمز می‌شود؛ با خروج پاک می‌شود.
 */
object TraySync {
    private const val PREFS = "bpm_tray_sync"
    private const val KEY_TOKEN = "token"
    private const val KEY_BASE = "base"
    private const val KEY_ALIAS = "bpm_tray_sync_key"
    private const val WORK_NAME = "bpm_tray_sync"

    // ───── زمان‌بندی ─────

    fun schedule(context: Context) {
        try {
            val req = PeriodicWorkRequestBuilder<Job>(15, TimeUnit.MINUTES)
                .setConstraints(
                    Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
                )
                .build()
            WorkManager.getInstance(context.applicationContext)
                .enqueueUniquePeriodicWork(WORK_NAME, ExistingPeriodicWorkPolicy.KEEP, req)
        } catch (_: Throwable) {
        }
    }

    /** کمی بعد از رسیدنِ پوش، رویِ نخِ جدا */
    fun runSoon(context: Context) {
        val app = context.applicationContext
        Thread {
            try {
                Thread.sleep(2500) // تا پوشِ تازه برچسب بخورد (NotifTag/ChatMerge)
                run(app)
            } catch (_: Throwable) {
            }
        }.start()
    }

    class Job(context: Context, params: WorkerParameters) : Worker(context, params) {
        override fun doWork(): Result {
            try {
                run(applicationContext)
            } catch (_: Throwable) {
            }
            return Result.success()
        }
    }

    // ───── توکن ─────

    fun setAuth(context: Context, token: String?, base: String?) {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (token.isNullOrEmpty() || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            p.edit().clear().apply()
            return
        }
        val enc = try {
            encrypt(token)
        } catch (_: Throwable) {
            null
        } ?: return
        p.edit().putString(KEY_TOKEN, enc).putString(KEY_BASE, base ?: "").apply()
        schedule(context)
    }

    private fun token(context: Context): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        val enc = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_TOKEN, null) ?: return null
        return try {
            decrypt(enc)
        } catch (_: Throwable) {
            null
        }
    }

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build()
        )
        return gen.generateKey()
    }

    private fun encrypt(plain: String): String {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, key())
        val iv = Base64.encodeToString(c.iv, Base64.NO_WRAP)
        val body = Base64.encodeToString(c.doFinal(plain.toByteArray()), Base64.NO_WRAP)
        return "$iv:$body"
    }

    private fun decrypt(enc: String): String {
        val (iv, body) = enc.split(":", limit = 2)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)))
        return String(c.doFinal(Base64.decode(body, Base64.NO_WRAP)))
    }

    // ───── همگام‌سازی ─────

    @Synchronized
    fun run(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        val active = manager.activeNotifications
            .filter { it.notification.flags and Notification.FLAG_GROUP_SUMMARY == 0 }
        if (active.isEmpty()) return
        val token = token(context) ?: return
        val base = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_BASE, null)?.ifEmpty { null } ?: "https://bpm.itmalek.com"

        // ── چت ──
        val chats = active.filter { it.notification.extras.getString("bpm_chat_conv") != null }
        if (chats.isNotEmpty()) {
            get("$base/api/chat/conversations.php?archived=0", token)?.let { json ->
                val list = json.optJSONArray("conversations")
                val read = HashSet<String>()
                if (list != null) {
                    for (i in 0 until list.length()) {
                        val c = list.optJSONObject(i) ?: continue
                        if (c.optInt("unread_count", 1) == 0) read.add(c.optString("conversation_id"))
                    }
                }
                for (n in chats) {
                    if (n.notification.extras.getString("bpm_chat_conv") in read) {
                        manager.cancel(n.tag, n.id)
                    }
                }
            }
        }

        // ── بقیه ──
        val others = active.filter { it.notification.extras.getString("bpm_chat_conv") == null }
        if (others.isEmpty()) return
        val json = get("$base/api/notifications/list.php?limit=50", token) ?: return
        val list = json.optJSONArray("notifications") ?: return
        val readIds = HashSet<String>()
        val unreadIds = HashSet<String>()
        val readPairs = HashSet<String>()
        val unreadPairs = HashSet<String>()
        for (i in 0 until list.length()) {
            val n = list.optJSONObject(i) ?: continue
            val r = n.opt("is_read").let { it == true || it?.toString() == "1" }
            val id = n.optString("id")
            val pair = norm(n.optString("title")) + "\u0000" + norm(n.optString("message"))
            if (r) {
                readIds.add(id); readPairs.add(pair)
            } else {
                unreadIds.add(id); unreadPairs.add(pair)
            }
        }
        for (n in others) {
            val ex = n.notification.extras
            val nid = ex.getString(NotifTag.KEY_NID)
            val cancel = if (!nid.isNullOrEmpty()) {
                nid in readIds
            } else {
                val pair = norm(ex.getCharSequence(Notification.EXTRA_TITLE)) + "\u0000" +
                    norm(ex.getCharSequence(Notification.EXTRA_TEXT))
                pair in readPairs && pair !in unreadPairs
            }
            if (cancel) manager.cancel(n.tag, n.id)
        }
    }

    private fun norm(v: Any?): String =
        v?.toString()?.trim()?.replace(Regex("\\s+"), " ") ?: ""

    private fun get(url: String, token: String): JSONObject? {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15000
                readTimeout = 15000
                setRequestProperty("Authorization", "Bearer $token")
                setRequestProperty("X-Client", "app")
                setRequestProperty("Accept", "application/json")
            }
            if (conn.responseCode != 200) return null
            val text = conn.inputStream.bufferedReader().use { it.readText() }
            JSONObject(text.substring(text.indexOf('{').coerceAtLeast(0)))
        } catch (_: Throwable) {
            null
        } finally {
            conn?.disconnect()
        }
    }
}
