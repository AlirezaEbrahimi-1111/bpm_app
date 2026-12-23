package com.malek.bpm

import android.app.Application
import ir.metrix.notification.MetrixNotification
import ir.metrix.notification.push.MetrixNotificationListener
import ir.metrix.notification.push.NotificationButtonData
import ir.metrix.notification.push.NotificationData

/**
 * کلاسِ Application اپ — فقط برایِ این‌که از همان لحظه‌ی رسیدنِ پوش (حتی وقتی
 * اپ بسته است) بفهمیم متریکس اعلانی نشان داده و زمانش را شمسی کنیم (JalaliStamp).
 */
class BpmApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // هر ۱۵ دقیقه: پوش‌هایی که جای دیگر (مثلاً وب) خوانده شده‌اند از نوار بروند (TraySync)
        TraySync.schedule(this)
        try {
            MetrixNotification.setNotificationListener(object : MetrixNotificationListener {
                override fun onNotification(data: NotificationData?) {
                    // پوشِ چت → با اعلان‌هایِ قبلیِ همان گفتگو یکی شود
                    val conv = data?.customContent?.get("chat_conversation_id")?.toString()
                    // شناسه‌ی اعلانِ سرور → رویِ همین اعلان (NotifTag)
                    val nid = data?.customContent?.get("notification_id")?.toString()
                    JalaliStamp.refreshSoon(this@BpmApplication, conv, data?.title, nid)
                    // با رسیدنِ هر پوش، پوش‌هایِ قبلیِ خوانده‌شده (مثلاً در وب) برداشته شوند
                    TraySync.runSoon(this@BpmApplication)
                }

                override fun onCustomContentNotification(data: Map<String, Any>?) {}
                override fun onNotificationClick(data: NotificationData?) {
                    // لمسِ اعلان → اپ که باز شد، همان اعلان در سرور «خوانده» شود
                    val nid = data?.customContent?.get("notification_id")?.toString()
                    if (!nid.isNullOrEmpty()) NotifTag.rememberClick(this@BpmApplication, nid)
                }
                override fun onNotificationDismiss(data: NotificationData?) {}
                override fun onNotificationButtonClick(
                    button: NotificationButtonData?,
                    data: NotificationData?,
                ) {}
            })
        } catch (_: Throwable) {
            // اگر SDK در دسترس نبود، اعلان‌ها مثلِ قبل (با زمانِ سیستم) می‌مانند
        }
    }
}
