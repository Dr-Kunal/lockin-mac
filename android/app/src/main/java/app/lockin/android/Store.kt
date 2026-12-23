package app.lockin.android

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

enum class Mode { BLOCK, ALLOW }

/** A session that starts by itself: every week on [days] (Calendar weekdays, 1 = Sunday), or once on [date] (yyyy-MM-dd). */
data class Plan(
    val id: String = UUID.randomUUID().toString(),
    val title: String = "",
    val enabled: Boolean = true,
    val days: Set<Int> = setOf(2, 3, 4, 5, 6),
    val date: String? = null,
    val startMinute: Int = 9 * 60,
    val durationMinutes: Int = 120,
    val mode: Mode = Mode.BLOCK,
)

data class BreakSettings(
    val enabled: Boolean = false,
    val sessionsOnly: Boolean = true,
    val workMinutes: Int = 25,
    val shortSeconds: Int = 300,
    val longMinutes: Int = 15,
    val longEvery: Int = 4,        // every Nth break is long; 0 = never
    val strict: Boolean = false,
)

data class Config(
    val sites: List<String> = Rules.focusSites.toList(),
    val allowed: List<String> = Rules.workSites.toList(),
    val apps: Set<String> = Rules.focusApps,
    val allowedApps: Set<String> = Rules.workApps,
    val plans: List<Plan> = emptyList(),
    val breaks: BreakSettings = BreakSettings(),
)

/**
 * Everything LockIn keeps, in one place, shared by the screens and the guard.
 * The session counts with the phone's uptime clock, so changing the date or time does nothing,
 * and after a restart it carries on from what was left.
 */
object Store {
    private lateinit var app: Context
    private val p get() = app.getSharedPreferences("lockin", Context.MODE_PRIVATE)

    var config by mutableStateOf(Config()); private set
    /** Bumped whenever the session changes, so screens redraw. */
    var version by mutableStateOf(0); private set

    fun init(ctx: Context) {
        if (::app.isInitialized) return
        app = ctx.applicationContext
        config = p.getString("config", null)?.let { runCatching { decode(JSONObject(it)) }.getOrNull() } ?: Config()
        // Never blocked: apps needed for money and work.
        if (config.apps.any { it in neverBlock }) {
            config = config.copy(apps = config.apps - neverBlock)
            p.edit().putString("config", encode(config).toString()).commit()
        }
    }

    private val neverBlock = setOf("indwin.c3.shareapp")

    // --- session

    private fun boot() = Settings.Global.getInt(app.contentResolver, Settings.Global.BOOT_COUNT, 0)

    /** Screens read this through [remainingMs], so they redraw as time passes. */
    var tick by mutableStateOf(0L)

    fun remainingMs(): Long {
        tick; version
        val left = p.getLong("left", 0)
        if (left <= 0) return 0
        if (p.getInt("boot", -1) != boot()) return left
        return (left - (SystemClock.elapsedRealtime() - p.getLong("at", 0))).coerceAtLeast(0)
    }

    val active get() = remainingMs() > 0
    val mode get() = if (p.getString("mode", "BLOCK") == "ALLOW") Mode.ALLOW else Mode.BLOCK
    val totalMs get() = p.getLong("total", 1)

    fun save(left: Long, total: Long = p.getLong("total", left)) {
        p.edit().putLong("left", left).putLong("total", total).putLong("at", SystemClock.elapsedRealtime()).putInt("boot", boot()).commit()
    }

    fun start(minutes: Long, mode: Mode) {
        if (active) return
        p.edit().putString("mode", mode.name).commit()
        val ms = minutes.coerceIn(1, Rules.DAY_MIN) * 60_000
        save(ms, ms)
        version++
    }

    fun extend(minutes: Long) {
        val r = remainingMs()
        if (r <= 0 || minutes <= 0) return
        val n = (r + minutes * 60_000).coerceAtMost(Rules.MAX_MS)
        save(n, totalMs + (n - r))
        version++
    }

    fun ended() { version++ }

    var applied: Boolean
        get() = p.getBoolean("applied", false)
        set(v) { p.edit().putBoolean("applied", v).commit() }

    // --- settings

    /** While a session runs, changes can only make it stricter. */
    fun update(f: (Config) -> Config) {
        val next = f(config)
        config = if (active) Rules.stricter(config, next) else next
        p.edit().putString("config", encode(config).toString()).commit()
    }

    /** Blocked for good and never listed. */
    val hidden: Set<String> get() = p.getStringSet("private", emptySet())!!
    fun hide(sites: List<String>) { p.edit().putStringSet("private", hidden + sites).commit() }

    fun lastRun(plan: String) = p.getString("ran-$plan", null)
    fun markRun(plan: String, day: String) { p.edit().putString("ran-$plan", day).commit() }

    // --- json

    private fun arr(c: Collection<String>) = JSONArray(c.toList())
    private fun JSONArray?.strings() = if (this == null) emptyList() else (0 until length()).map { getString(it) }

    private fun encode(c: Config) = JSONObject()
        .put("sites", arr(c.sites)).put("allowed", arr(c.allowed)).put("apps", arr(c.apps)).put("allowedApps", arr(c.allowedApps))
        .put("plans", JSONArray(c.plans.map {
            JSONObject().put("id", it.id).put("title", it.title).put("enabled", it.enabled).put("days", JSONArray(it.days.toList()))
                .put("date", it.date ?: JSONObject.NULL).put("start", it.startMinute).put("duration", it.durationMinutes).put("mode", it.mode.name)
        }))
        .put("breaks", c.breaks.let {
            JSONObject().put("enabled", it.enabled).put("sessionsOnly", it.sessionsOnly).put("work", it.workMinutes)
                .put("short", it.shortSeconds).put("long", it.longMinutes).put("every", it.longEvery).put("strict", it.strict)
        })

    // Missing keys fall back to defaults, so older settings are never thrown away.
    private fun decode(o: JSONObject): Config {
        val d = Config()
        val plans = o.optJSONArray("plans")?.let { a -> (0 until a.length()).map { a.getJSONObject(it) } }.orEmpty().map {
            Plan(it.getString("id"), it.optString("title"), it.optBoolean("enabled", true),
                it.optJSONArray("days")?.let { a -> (0 until a.length()).map(a::getInt).toSet() } ?: setOf(2, 3, 4, 5, 6),
                if (it.isNull("date")) null else it.optString("date"), it.optInt("start", 540), it.optInt("duration", 120),
                if (it.optString("mode") == "ALLOW") Mode.ALLOW else Mode.BLOCK)
        }
        val b = o.optJSONObject("breaks")
        return Config(
            o.optJSONArray("sites")?.strings() ?: d.sites, o.optJSONArray("allowed")?.strings() ?: d.allowed,
            o.optJSONArray("apps")?.strings()?.toSet() ?: d.apps, o.optJSONArray("allowedApps")?.strings()?.toSet() ?: d.allowedApps,
            plans,
            if (b == null) d.breaks else BreakSettings(b.optBoolean("enabled"), b.optBoolean("sessionsOnly", true), b.optInt("work", 25),
                b.optInt("short", 300), b.optInt("long", 15), b.optInt("every", 4), b.optBoolean("strict")),
        )
    }
}
