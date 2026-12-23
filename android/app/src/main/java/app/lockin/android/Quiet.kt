package app.lockin.android

import android.app.NotificationManager
import android.content.Context
import android.media.RingtoneManager
import android.provider.Settings

/** Grey screen and quiet notifications during focus; calls and alarms still come through. */
object Quiet {
    private const val GREY_ON = "accessibility_display_daltonizer_enabled"
    private const val GREY_MODE = "accessibility_display_daltonizer"

    fun on(ctx: Context) {
        val p = ctx.getSharedPreferences("quiet", Context.MODE_PRIVATE).edit()
        val cr = ctx.contentResolver
        runCatching {
            p.putInt("greyOn", Settings.Secure.getInt(cr, GREY_ON, 0)).putInt("greyMode", Settings.Secure.getInt(cr, GREY_MODE, -1))
            Settings.Secure.putInt(cr, GREY_ON, 1)
            Settings.Secure.putInt(cr, GREY_MODE, 0)                          // monochrome
        }
        val nm = ctx.getSystemService(NotificationManager::class.java)
        if (nm.isNotificationPolicyAccessGranted) {
            val old = nm.notificationPolicy
            p.putInt("filter", nm.currentInterruptionFilter).putInt("cats", old.priorityCategories)
                .putInt("calls", old.priorityCallSenders).putInt("msgs", old.priorityMessageSenders)
                .putInt("visual", old.suppressedVisualEffects).putBoolean("dnd", true)
            nm.notificationPolicy = NotificationManager.Policy(
                NotificationManager.Policy.PRIORITY_CATEGORY_CALLS or NotificationManager.Policy.PRIORITY_CATEGORY_REPEAT_CALLERS or
                    NotificationManager.Policy.PRIORITY_CATEGORY_ALARMS,
                NotificationManager.Policy.PRIORITY_SENDERS_ANY, NotificationManager.Policy.PRIORITY_SENDERS_STARRED)
            nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
        }
        p.commit()
    }

    fun off(ctx: Context) {
        val p = ctx.getSharedPreferences("quiet", Context.MODE_PRIVATE)
        val cr = ctx.contentResolver
        runCatching {
            Settings.Secure.putInt(cr, GREY_ON, p.getInt("greyOn", 0))
            p.getInt("greyMode", -1).let { if (it >= 0) Settings.Secure.putInt(cr, GREY_MODE, it) }
        }
        val nm = ctx.getSystemService(NotificationManager::class.java)
        if (p.getBoolean("dnd", false) && nm.isNotificationPolicyAccessGranted) {
            nm.notificationPolicy = NotificationManager.Policy(p.getInt("cats", 0), p.getInt("calls", 0), p.getInt("msgs", 0), p.getInt("visual", 0))
            nm.setInterruptionFilter(p.getInt("filter", NotificationManager.INTERRUPTION_FILTER_ALL))
        }
        p.edit().clear().commit()
    }

    fun chime(ctx: Context) {
        runCatching { RingtoneManager.getRingtone(ctx, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION))?.play() }
    }
}
