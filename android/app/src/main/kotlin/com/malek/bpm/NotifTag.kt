package com.malek.bpm

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.Bundle

/**
 * 🔧 طبق درخواست (۱۴۰۵/۱۰/۰۲): اعلانی که در وب یا هر جای دیگر خوانده شد، از
 * نوارِ گوشی هم برداشته شود. متریکس شناسه‌ای رویِ اعلانِ اندروید نمی‌گذارد، پس
 * همان لحظه‌ی رسیدنِ پوش، شناسه‌ی اعلانِ سرور (customContent.notification_id،
 * includes/Notification.php) در extrasِ همان اعلان ذخیره می‌شود؛ بعداً اپ با
 * همین شناسه از سرور می‌پرسد خوانده شده یا نه (notification_tray.dart).
 *
 * لمسِ اعلان هم ثبت می‌شود تا اپ همان اعلان را در سرور «خوانده» کند.
 */
object NotifTag {
    const val KEY_NID = "bpm_notif_id"
    private const val PREFS = "bpm_notif"
    private const val KEY_CLICKED = "clicked"

    fun tag(context: Context, nid: String, title: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        val active = try {
            manager.activeNotifications
        } catch (_: Throwable) {
            return
        }
        // تازه‌ترین اعلانِ بی‌شناسه با همان عنوان = همین پوش
        val target = active
            .filter { it.notification.flags and Notification.FLAG_GROUP_SUMMARY == 0 }
            .filter { it.notification.extras.getString(KEY_NID) == null }
            .filter {
                title == null ||
                    it.notification.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() == title
            }
            .maxByOrNull { it.postTime } ?: return
        try {
            val rebuilt = Notification.Builder.recoverBuilder(context, target.notification)
                .setOnlyAlertOnce(true)
                .addExtras(Bundle().apply { putString(KEY_NID, nid) })
                .build()
            manager.notify(target.tag, target.id, rebuilt)
        } catch (_: Throwable) {
        }
    }

    /** شناسه‌ی اعلانی که کاربر لمسش کرده (تا اپ باز شد در سرور خوانده شود) */
    fun rememberClick(context: Context, nid: String) {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val set = HashSet(p.getStringSet(KEY_CLICKED, emptySet()) ?: emptySet())
        set.add(nid)
        p.edit().putStringSet(KEY_CLICKED, set).apply()
    }

    fun takeClicks(context: Context): List<String> {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val set = p.getStringSet(KEY_CLICKED, emptySet()) ?: emptySet()
        if (set.isNotEmpty()) p.edit().remove(KEY_CLICKED).apply()
        return set.toList()
    }
}
