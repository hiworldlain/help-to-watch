package com.hiworldlain.help_to_watch

import android.app.Notification
import android.content.ComponentName
import android.os.Build
import android.os.Bundle
import android.os.Parcelable
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.util.concurrent.ConcurrentHashMap

/**
 * Safe official Android NotificationListenerService capturing incoming messages from
 * WeChat, QQ, WhatsApp, Instagram, Facebook/Messenger, Gmail, Outlook, and user-selected apps.
 */
class MessageNotificationListener : NotificationListenerService() {

    companion object {
        private val recentFingerprints = ConcurrentHashMap<String, Long>()

        fun clearDedupeCache() {
            recentFingerprints.clear()
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg == applicationContext.packageName) return

        val watched = NativeEventStore.getWatchedPackages(applicationContext)
        if (!watched.contains(pkg)) return

        val notification = sbn.notification ?: return
        // Ignore ongoing foreground service banners and group summary wrappers
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

        val extras = notification.extras ?: return
        val title = extractTitle(extras)
        val text = extractBody(extras)
        if (title.isEmpty() && text.isEmpty()) return

        // Suppress rapid duplicate re-posts within 6 seconds
        val fingerprint = "$pkg|$title|$text"
        val now = System.currentTimeMillis()
        val lastSeen = recentFingerprints[fingerprint]
        if (lastSeen != null && (now - lastSeen) < 6_000L) {
            return
        }
        recentFingerprints[fingerprint] = now
        if (recentFingerprints.size > 200) {
            recentFingerprints.entries.removeIf { now - it.value > 60_000L }
        }

        val event = mapOf<String, Any?>(
            "type" to "notification",
            "packageName" to pkg,
            "title" to title,
            "text" to text,
            "timestamp" to sbn.postTime
        )
        NativeEventStore.dispatchOrBuffer(applicationContext, event)
        // Make sure something analyses it now, even if the app is closed.
        BackgroundEngine.ensureRunning(applicationContext)
    }

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        // Some phones unbind the listener to save power; ask to be bound again
        // so messages keep coming in.
        try {
            requestRebind(ComponentName(applicationContext, MessageNotificationListener::class.java))
        } catch (_: Throwable) {}
    }

    private fun extractTitle(extras: Bundle): String {
        val convTitle = extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.toString()?.trim()
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim()
        return when {
            !convTitle.isNullOrEmpty() && !title.isNullOrEmpty() && convTitle != title -> "$convTitle · $title"
            !title.isNullOrEmpty() -> title
            !convTitle.isNullOrEmpty() -> convTitle
            else -> ""
        }
    }

    private fun extractBody(extras: Bundle): String {
        // Check MessagingStyle messages array first (WhatsApp, Gmail, Messenger, modern WeChat)
        val messagesParcelables: Array<out Parcelable>? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                extras.getParcelableArray(Notification.EXTRA_MESSAGES, Parcelable::class.java)
            } else {
                @Suppress("DEPRECATION")
                extras.getParcelableArray(Notification.EXTRA_MESSAGES)
            }
        if (messagesParcelables != null && messagesParcelables.isNotEmpty()) {
            val lastBundle = messagesParcelables.lastOrNull() as? Bundle
            val msgText = lastBundle?.getCharSequence("text")?.toString()?.trim()
            if (!msgText.isNullOrEmpty()) {
                return msgText
            }
        }

        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim()
        if (!bigText.isNullOrEmpty()) return bigText

        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim()
        if (!text.isNullOrEmpty()) return text

        val lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
        if (lines != null && lines.isNotEmpty()) {
            return lines.joinToString("\n") { it.toString().trim() }.trim()
        }

        return ""
    }
}
