package com.malek.bpm

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.Bundle

/**
 * 🔧 طبق درخواست: پیام‌هایِ پشتِ‌سرِ همِ یک نفر یا یک گروه به‌جایِ چند اعلانِ
 * جدا، داخلِ همان یک اعلان جمع شوند (مثلِ پیام‌رسان‌ها).
 *
 * اعلان را SDKِ متریکس می‌سازد؛ وقتی پوشِ چت (customContent.chat_conversation_id)
 * می‌رسد، اعلانِ تازه پیدا می‌شود، متنِ اعلان‌هایِ قبلیِ همان گفتگو به آن
 * اضافه می‌شود (InboxStyle) و اعلان‌هایِ قبلی برداشته می‌شوند. لمسِ اعلانِ
 * جمع‌شده همچنان همان گفتگو را باز می‌کند.
 */
object ChatMerge {
    private const val KEY_CONV = "bpm_chat_conv"
    private const val KEY_LINES = "bpm_chat_lines"
    private const val KEY_COUNT = "bpm_chat_count"
    private const val MAX_LINES = 7

    /** زمانِ رسیدنِ اصلی (JalaliStamp با هر بازنویسی postTime را عوض می‌کند) */
    private fun arrivedAt(n: android.service.notification.StatusBarNotification): Long {
        val saved = n.notification.extras.getLong("bpm_posted_at", 0L)
        return if (saved > 0) saved else n.postTime
    }

    fun merge(context: Context, convId: String, title: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        val active = try {
            manager.activeNotifications
        } catch (_: Throwable) {
            return
        }.filter { it.notification.flags and Notification.FLAG_GROUP_SUMMARY == 0 }

        // اعلان‌هایِ این گفتگو: قبلاً جمع‌شده‌ها + تازه‌هایی که هنوز علامت
        // نخورده‌اند و عنوانشان همان عنوانِ پوش است (اگر دو پیام تقریباً هم‌زمان
        // برسند هر دو این‌جا هستند)
        val group = active.filter {
            val ex = it.notification.extras
            val conv = ex.getString(KEY_CONV)
            conv == convId || (conv == null && title != null &&
                ex.getCharSequence(Notification.EXTRA_TITLE)?.toString() == title)
        }.sortedBy { arrivedAt(it) }
        if (group.isEmpty()) return
        val fresh = group.last()
        val previous = group.dropLast(1)

        val lines = ArrayList<String>()
        var total = 0
        for (n in group) {
            val ex = n.notification.extras
            val saved = ex.getStringArrayList(KEY_LINES)
            if (saved != null) {
                lines.addAll(saved)
                total += ex.getInt(KEY_COUNT, saved.size)
            } else {
                ex.getCharSequence(Notification.EXTRA_TEXT)?.let { lines.add(it.toString()) }
                total += 1
            }
        }
        val shown = ArrayList(lines.takeLast(MAX_LINES))

        try {
            val builder = Notification.Builder.recoverBuilder(context, fresh.notification)
                .setOnlyAlertOnce(true) // صدا/لرزشِ پیامِ تازه قبلاً پخش شده
                .addExtras(Bundle().apply {
                    putString(KEY_CONV, convId)
                    putStringArrayList(KEY_LINES, shown)
                    putInt(KEY_COUNT, total)
                    putLong("bpm_posted_at", arrivedAt(fresh))
                })
            if (total > 1) {
                val style = Notification.InboxStyle()
                shown.forEach { style.addLine(it) }
                if (total > shown.size) {
                    style.setSummaryText(persian("+${total - shown.size} پیام دیگر"))
                }
                builder
                    .setStyle(style)
                    .setNumber(total)
                    .setContentText(persian("$total پیام جدید"))
            }
            manager.notify(fresh.tag, fresh.id, builder.build())
            for (old in previous) manager.cancel(old.tag, old.id)
        } catch (_: Throwable) {
            // اگر نشد، اعلان‌ها مثلِ قبل جدا می‌مانند
        }
    }

    private fun persian(s: String): String {
        val fa = "۰۱۲۳۴۵۶۷۸۹"
        return buildString {
            for (ch in s) append(if (ch in '0'..'9') fa[ch - '0'] else ch)
        }
    }
}
