package app.lockin.android

import android.content.Context
import android.os.SystemClock
import android.provider.Settings

/**
 * The focus timer. Counts with the phone's uptime clock, so changing the date or time does nothing,
 * and after a restart it carries on from what was left.
 */
class Focus(private val ctx: Context) {
    private val p = ctx.getSharedPreferences("focus", Context.MODE_PRIVATE)
    private fun boot() = Settings.Global.getInt(ctx.contentResolver, Settings.Global.BOOT_COUNT, 0)

    fun remainingMs(): Long {
        val left = p.getLong("left", 0)
        if (left <= 0) return 0
        if (p.getInt("boot", -1) != boot()) return left
        return (left - (SystemClock.elapsedRealtime() - p.getLong("at", 0))).coerceAtLeast(0)
    }

    fun save(left: Long) {
        p.edit().putLong("left", left).putLong("at", SystemClock.elapsedRealtime()).putInt("boot", boot()).commit()
    }

    val active get() = remainingMs() > 0

    fun start(minutes: Long) { if (!active) save(minutes.coerceIn(1, Rules.DAY_MIN) * 60_000) }

    fun extend(minutes: Long) {
        val r = remainingMs()
        if (r > 0 && minutes > 0) save((r + minutes * 60_000).coerceAtMost(Rules.MAX_MS))
    }

    /** Apps blocked in focus. While focus runs, apps can be added but not taken off. */
    var apps: Set<String>
        get() = p.getStringSet("apps", null) ?: Rules.focusApps
        set(v) { p.edit().putStringSet("apps", if (active) v + apps else v).commit() }

    var applied: Boolean
        get() = p.getBoolean("applied", false)
        set(v) { p.edit().putBoolean("applied", v).commit() }
}
