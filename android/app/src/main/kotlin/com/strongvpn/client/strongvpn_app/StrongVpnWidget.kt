package com.strongvpn.client.strongvpn_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat

/**
 * ویجت صفحهٔ اصلی Strong VPN (سامسونگ / شیائومی / هر لانچر استاندارد).
 *
 * داده‌ها را اپلیکیشن از طریق MethodChannel «strongvpn/widget» در
 * SharedPreferences ذخیره می‌کند و این کلاس آن‌ها را روی ویجت رندر می‌کند.
 * شبکه در ویجت استفاده نمی‌شود تا در MIUI/One UI بی‌اجرا بماند.
 */
class StrongVpnWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        push(context, ids)
    }

    companion object {
        const val PREFS = "sv_widget_prefs"
        private const val LAYOUT = R.layout.strongvpn_widget

        /** بروزرسانی همهٔ ویجت‌های قرارگرفته روی صفحهٔ اصلی */
        fun updateAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, StrongVpnWidget::class.java))
            if (ids == null || ids.isEmpty()) return
            push(context, ids)
        }

        private fun push(context: Context, ids: IntArray) {
            val views = try {
                buildViews(context)
            } catch (e: Exception) {
                return
            }
            val mgr = AppWidgetManager.getInstance(context)
            for (id in ids) {
                try {
                    mgr.updateAppWidget(id, views)
                } catch (_: Exception) {
                }
            }
        }

        private fun fa(s: String): String {
            val en = charArrayOf('0', '1', '2', '3', '4', '5', '6', '7', '8', '9')
            val fa = charArrayOf('۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹')
            val out = StringBuilder(s.length)
            for (c in s) {
                val idx = en.indexOf(c)
                out.append(if (idx >= 0) fa[idx] else c)
            }
            return out.toString()
        }

        private fun buildViews(context: Context): RemoteViews {
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val status = p.getString("status", "unknown") ?: "unknown"
            val phone = (p.getString("phone", "") ?: "").trim()
            val server = (p.getString("server", "") ?: "").trim()
            val quota = (p.getString("quota", "") ?: "").trim()
            val expiry = (p.getString("expiry", "") ?: "").trim()
            val balance = (p.getString("balance", "") ?: "").trim()

            val v = RemoteViews(context.packageName, LAYOUT)

            var label = context.getString(R.string.w_idle)
            var color = ContextCompat.getColor(context, R.color.w_gray)
            var on = false
            when (status) {
                "connected" -> {
                    label = context.getString(R.string.w_connected)
                    color = ContextCompat.getColor(context, R.color.w_green)
                    on = true
                }
                "connecting" -> {
                    label = context.getString(R.string.w_connecting)
                    color = ContextCompat.getColor(context, R.color.w_blue)
                    on = true
                }
                "disconnected" -> {
                    label = context.getString(R.string.w_disconnected)
                    color = ContextCompat.getColor(context, R.color.w_gray)
                    on = false
                }
                else -> {
                    label = context.getString(R.string.w_idle)
                    color = ContextCompat.getColor(context, R.color.w_gray)
                    on = false
                }
            }

            v.setTextViewText(R.id.w_status_on, label)
            v.setTextColor(R.id.w_status_on, color)
            v.setTextViewText(R.id.w_status_off, label)
            v.setTextColor(R.id.w_status_off, color)
            v.setViewVisibility(R.id.w_status_on, if (on) View.VISIBLE else View.GONE)
            v.setViewVisibility(R.id.w_status_off, if (on) View.GONE else View.VISIBLE)

            // ردیف شماره
            if (phone.isNotEmpty()) {
                v.setTextViewText(R.id.w_phone, fa(phone))
                v.setViewVisibility(R.id.w_phone_row, View.VISIBLE)
            } else {
                v.setViewVisibility(R.id.w_phone_row, View.GONE)
            }

            // ردیف سرور
            if (server.isNotEmpty()) {
                v.setTextViewText(R.id.w_server, server)
                v.setViewVisibility(R.id.w_server_row, View.VISIBLE)
            } else {
                v.setViewVisibility(R.id.w_server_row, View.GONE)
            }

            // ردیف حجم + انقضا
            val quotaLine = buildString {
                if (quota.isNotEmpty()) append(fa(quota))
                if (expiry.isNotEmpty()) {
                    if (isNotEmpty()) append("  •  ")
                    append(fa(expiry))
                }
            }
            if (quotaLine.isNotEmpty()) {
                v.setTextViewText(R.id.w_quota, quotaLine)
                v.setViewVisibility(R.id.w_quota_row, View.VISIBLE)
            } else {
                v.setViewVisibility(R.id.w_quota_row, View.GONE)
            }

            // ردیف موجودی
            if (balance.isNotEmpty()) {
                v.setTextViewText(R.id.w_balance, fa("موجودی: $balance تومان"))
                v.setViewVisibility(R.id.w_balance_row, View.VISIBLE)
            } else {
                v.setViewVisibility(R.id.w_balance_row, View.GONE)
            }

            // ضربه روی ویجت → باز کردن اپ
            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pi = PendingIntent.getActivity(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            v.setOnClickPendingIntent(R.id.w_root, pi)

            return v
        }
    }
}
