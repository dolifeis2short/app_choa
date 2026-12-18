package info.choa.app_choa

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject

class CardNotificationListenerService : NotificationListenerService() {

    override fun onListenerConnected() {
        super.onListenerConnected()
        if (CardNotificationStore.isEnabled(applicationContext)) {
            CardNotificationStore.flushPendingAsync(applicationContext)
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val ctx = applicationContext
        if (!CardNotificationStore.isEnabled(ctx) || !CardNotificationStore.hasToken(ctx)) {
            return
        }

        val pkg = sbn.packageName ?: return
        if (!CardNotificationStore.isAllowedPackage(ctx, pkg)) {
            return
        }

        val notification = sbn.notification ?: return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) {
            return
        }
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) {
            return
        }

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val plainText = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        val textLines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            ?.mapNotNull { it?.toString()?.trim() }
            ?.filter { it.isNotEmpty() }
            ?.joinToString("\n")
            .orEmpty()

        val body = listOf(bigText, textLines, plainText)
            .filter { it.isNotEmpty() }
            .maxByOrNull { it.length }
            .orEmpty()

        if (title.isEmpty() && body.isEmpty()) {
            return
        }

        // If SMS capture is optionally enabled, strictly allow only Hana Card messages
        if (CardNotificationStore.isSmsPackage(pkg)) {
            val combined = "$title\n$body"
            if (!combined.contains("하나카드") && !combined.contains("하나페이") && !combined.contains("원더카드")) {
                return
            }
        }

        val appLabel = try {
            val pm = ctx.packageManager
            val ai = pm.getApplicationInfo(pkg, 0)
            pm.getApplicationLabel(ai).toString().trim()
        } catch (_: Exception) {
            ""
        }.ifEmpty { "하나카드" }

        val payload = JSONObject().apply {
            put("packageName", pkg)
            put("appLabel", appLabel)
            put("title", title)
            put("body", body)
            put("postedAt", sbn.postTime)
        }

        CardNotificationStore.enqueueAndFlush(ctx, payload)
    }
}
