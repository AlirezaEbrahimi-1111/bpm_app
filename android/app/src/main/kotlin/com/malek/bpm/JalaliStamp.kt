package com.malek.bpm

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import java.util.Calendar

/**
 * 🔧 طبق درخواست (۱۴۰۵/۰۹/۲۱): رویِ اعلان‌هایِ گوشی تاریخ/ساعتِ میلادیِ سیستم
 * نمایش داده نشود. اعلان‌ها را SDKِ متریکس می‌سازد و راهی برایِ تغییرِ قالبِ
 * زمانش ندارد؛ پس بلافاصله بعد از نمایش، همان اعلان (با همان شناسه، لینک و
 * دکمه‌ها) دوباره و بی‌صدا ثبت می‌شود: زمانِ سیستم پنهان (setShowWhen(false)) و
 * به‌جایش در سربرگ:
 *   - اعلانِ امروز → ساعت (۱۰:۳۰)
 *   - دیروز و قبل‌تر → تاریخِ شمسی (۱۴۰۵/۰۹/۲۰)
 * با هر اعلانِ تازه و هر بار باز شدنِ اپ، اعلان‌هایِ دیروز از «ساعت» به «تاریخ»
 * عوض می‌شوند.
 */
object JalaliStamp {
    private const val KEY_AT = "bpm_posted_at"
    private const val KEY_LABEL = "bpm_stamp_label"

    /** کمی بعد از نمایشِ اعلانِ متریکس (تا ثبت‌شدنش تمام شود) */
    fun refreshSoon(
        context: Context,
        chatConv: String? = null,
        title: String? = null,
        notifId: String? = null,
    ) {
        val app = context.applicationContext
        val handler = Handler(Looper.getMainLooper())
        handler.postDelayed({
            // اول برچسبِ شناسه‌ی اعلانِ سرور، بعد جمع‌کردنِ پیام‌هایِ یک گفتگو، بعد زمانِ شمسی
            if (!notifId.isNullOrEmpty()) NotifTag.tag(app, notifId, title)
            if (!chatConv.isNullOrEmpty()) ChatMerge.merge(app, chatConv, title)
            refresh(app)
        }, 400)
        handler.postDelayed({ refresh(app) }, 2000)
    }

    fun refresh(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        val active = try {
            manager.activeNotifications
        } catch (_: Throwable) {
            return
        }
        for (sbn in active) {
            try {
                val n = sbn.notification
                if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) continue
                val savedAt = n.extras.getLong(KEY_AT, 0L)
                val postedAt = when {
                    savedAt > 0 -> savedAt
                    n.`when` > 0 -> n.`when`
                    else -> sbn.postTime
                }
                val label = label(postedAt)
                if (n.extras.getString(KEY_LABEL) == label) continue
                val rebuilt = Notification.Builder.recoverBuilder(context, n)
                    .setShowWhen(false)
                    .setSubText(label)
                    .setOnlyAlertOnce(true) // دوباره صدا/لرزش نکند
                    .addExtras(Bundle().apply {
                        putLong(KEY_AT, postedAt)
                        putString(KEY_LABEL, label)
                    })
                    .build()
                manager.notify(sbn.tag, sbn.id, rebuilt)
            } catch (_: Throwable) {
                // یک اعلان نشد، بقیه
            }
        }
    }

    private fun label(millis: Long): String {
        val at = Calendar.getInstance().apply { timeInMillis = millis }
        val now = Calendar.getInstance()
        val sameDay = at.get(Calendar.YEAR) == now.get(Calendar.YEAR) &&
            at.get(Calendar.DAY_OF_YEAR) == now.get(Calendar.DAY_OF_YEAR)
        val text = if (sameDay) {
            "%02d:%02d".format(at.get(Calendar.HOUR_OF_DAY), at.get(Calendar.MINUTE))
        } else {
            val j = toJalali(
                at.get(Calendar.YEAR),
                at.get(Calendar.MONTH) + 1,
                at.get(Calendar.DAY_OF_MONTH),
            )
            "%04d/%02d/%02d".format(j[0], j[1], j[2])
        }
        return persianDigits(text)
    }

    private fun persianDigits(s: String): String {
        val fa = "۰۱۲۳۴۵۶۷۸۹"
        return buildString {
            for (ch in s) append(if (ch in '0'..'9') fa[ch - '0'] else ch)
        }
    }

    /** میلادی → شمسی (الگوریتمِ jdf) */
    private fun toJalali(gy: Int, gm: Int, gd: Int): IntArray {
        val gdm = intArrayOf(0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334)
        val gy2 = if (gm > 2) gy + 1 else gy
        var days = 355666 + 365 * gy + (gy2 + 3) / 4 - (gy2 + 99) / 100 +
            (gy2 + 399) / 400 + gd + gdm[gm - 1]
        var jy = -1595 + 33 * (days / 12053)
        days %= 12053
        jy += 4 * (days / 1461)
        days %= 1461
        if (days > 365) {
            jy += (days - 1) / 365
            days = (days - 1) % 365
        }
        val jm: Int
        val jd: Int
        if (days < 186) {
            jm = 1 + days / 31
            jd = 1 + days % 31
        } else {
            jm = 7 + (days - 186) / 30
            jd = 1 + (days - 186) % 30
        }
        return intArrayOf(jy, jm, jd)
    }
}
