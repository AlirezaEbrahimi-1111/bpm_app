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
        try {
            MetrixNotification.setNotificationListener(object : MetrixNotificationListener {
                override fun onNotification(data: NotificationData?) {
                    JalaliStamp.refreshSoon(this@BpmApplication)
                }

                override fun onCustomContentNotification(data: Map<String, Any>?) {}
                override fun onNotificationClick(data: NotificationData?) {}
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
