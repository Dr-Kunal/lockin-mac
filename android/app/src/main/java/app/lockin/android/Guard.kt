package app.lockin.android

import android.accessibilityservice.AccessibilityService
import android.app.KeyguardManager
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/** Watches which app and screen is in front, starts plans, runs breaks, and sends the phone away from anything blocked. */
class Guard : AccessibilityService() {
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var filter: Set<String> = emptySet()
    private var lastAction = 0L
    private var ticks = 0
    private var home: Set<String> = emptySet()
    private lateinit var clock: BreakClock
    private var cover: View? = null
    private var coverText: TextView? = null

    override fun onServiceConnected() {
        Store.init(this)
        Thread {
            filter = assets.open("extra.txt").bufferedReader().useLines { l ->
                l.map { it.trim() }.filter { it.isNotEmpty() && !it.startsWith("#") }.toHashSet()
            }
        }.start()
        home = packageManager.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0)
            .map { it.activityInfo.packageName }.toSet()
        clock = BreakClock(Store.config.breaks)
        instance = this
        main.post(tick)
    }

    override fun onDestroy() { instance = null; main.removeCallbacks(tick); hideCover(); super.onDestroy() }

    private val tick = object : Runnable {
        override fun run() {
            step()
            ticks++
            main.postDelayed(this, 1000)
        }
    }

    private fun step() {
        if (!Store.active && ticks % 10 == 0) startDuePlan()
        val left = Store.remainingMs()
        val on = left > 0
        if (on && ticks % 10 == 0) Store.save(left)       // so a restart resumes from here
        if (on) holdFamilyDns()
        if (on != Store.applied) {
            if (on) Quiet.on(this) else { Quiet.off(this); Quiet.chime(this); Store.ended() }
            Store.applied = on
            FocusWidget.refresh(this)
        } else if (on && ticks % 30 == 0) FocusWidget.refresh(this)
        breaks(on)
    }

    private fun startDuePlan() {
        val now = Calendar.getInstance()
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(now.time)
        for (p in Store.config.plans) {
            val ms = Rules.dueMs(p, today, now.get(Calendar.DAY_OF_WEEK), now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE),
                now.get(Calendar.SECOND), Store.lastRun(p.id)) ?: continue
            Store.markRun(p.id, today)
            Store.start((ms + 59_999) / 60_000, p.mode)
            Toast.makeText(this, "Plan started: ${Rules.lengthText((ms + 59_999) / 60_000)} of ${if (p.mode == Mode.BLOCK) "Block distractions" else "Deep work"}", Toast.LENGTH_LONG).show()
            return
        }
    }

    // --- breaks

    private var breaksOn = false

    private fun breaks(sessionOn: Boolean) {
        val s = Store.config.breaks
        if (clock.s != s) { clock.s = s; clock.reset() }
        if (demo > 0) {                                   // "Try it": ten seconds of the real thing, not counted
            demo--
            if (demo == 0) { hideCover(); Quiet.chime(this) } else coverText?.text = shortClock(demo)
            return
        }
        val wanted = s.enabled && (!s.sessionsOnly || sessionOn)
        if (wanted != breaksOn) { breaksOn = wanted; clock.reset(); hideCover() }
        if (!breaksOn) return
        val before = clock.phase
        val showing = clock.tick(screenOn())
        if (before == BreakClock.Phase.WORK && clock.phase == BreakClock.Phase.WARN) {
            Toast.makeText(this, "${if (clock.long) "Long break" else "Break"} in ${BreakClock.WARN} seconds", Toast.LENGTH_SHORT).show()
        }
        if (showing && cover == null) { showCover(); beep() }
        if (!showing && cover != null) { hideCover(); if (before == BreakClock.Phase.BREAK) Quiet.chime(this) }
        coverText?.text = shortClock(clock.left)
    }

    private var demo = 0
    fun tryBreak() { if (cover == null) { demo = 10; showCover(); beep(); coverText?.text = shortClock(10) } }
    fun breakNow() { if (breaksOn && cover == null) { clock.now(); showCover(); beep() } }

    private fun screenOn() = getSystemService(PowerManager::class.java).isInteractive &&
        !getSystemService(KeyguardManager::class.java).isKeyguardLocked

    private fun beep() = runCatching { ToneGenerator(AudioManager.STREAM_NOTIFICATION, 60).startTone(ToneGenerator.TONE_PROP_BEEP, 150) }

    private fun shortClock(s: Int) = "%d:%02d".format(s / 60, s % 60)

    /** Deliberately dull: nothing here is worth watching. */
    private fun showCover() {
        hideCover()
        val strict = Store.config.breaks.strict && demo == 0
        val dim = Color.argb(97, 255, 255, 255)
        val number = TextView(this).apply { textSize = 56f; setTextColor(dim); gravity = Gravity.CENTER; typeface = android.graphics.Typeface.create("sans-serif-light", 0) }
        val words = TextView(this).apply {
            text = if (demo == 0 && clock.long) "Stand up and walk around." else "Look away from the screen."
            textSize = 17f; setTextColor(dim); gravity = Gravity.CENTER
        }
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER; addView(number); addView(words) }
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            addView(col, FrameLayout.LayoutParams(-1, -1))
            if (!strict) addView(LinearLayout(this@Guard).apply {
                gravity = Gravity.CENTER
                listOf("Postpone 5 min" to { if (demo > 0) endDemo() else { clock.postpone(); hideCover() } },
                    "Skip" to { if (demo > 0) endDemo() else { clock.skip(); hideCover() } }).forEach { (t, f) ->
                    addView(Button(this@Guard).apply {
                        text = t; isAllCaps = false; setTextColor(dim); setBackgroundColor(Color.TRANSPARENT); setOnClickListener { f() }
                    })
                }
            }, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM).apply { bottomMargin = 160 })
        }
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.OPAQUE,
        ).apply { layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS }
        runCatching { getSystemService(WindowManager::class.java).addView(root, lp); cover = root; coverText = number }
    }

    private fun endDemo() { demo = 0; hideCover() }

    private fun hideCover() {
        cover?.let { runCatching { getSystemService(WindowManager::class.java).removeView(it) } }
        cover = null; coverText = null
    }

    // --- blocking

    /** If the family filter was set up, it stays set during a session. */
    private fun holdFamilyDns() {
        val cr = contentResolver
        if (Settings.Global.getString(cr, "private_dns_specifier") != FAMILY_DNS) return
        if (Settings.Global.getString(cr, "private_dns_mode") != "hostname") {
            runCatching { Settings.Global.putString(cr, "private_dns_mode", "hostname") }
        }
    }

    override fun onAccessibilityEvent(e: AccessibilityEvent) {
        val pkg = e.packageName?.toString() ?: return
        if (pkg == packageName || cover != null) return
        val session = if (Store.active) Store.mode else null
        val c = Store.config
        when {
            Rules.appBlocked(pkg, session, c, home) && pkg != "com.android.systemui" -> leave("${label(pkg)} is blocked", GLOBAL_ACTION_HOME)
            pkg == YOUTUBE && showsShorts() -> leave("Shorts are blocked", GLOBAL_ACTION_BACK)
            pkg in Rules.browsers -> {
                val bar = rootInActiveWindow?.findAccessibilityNodeInfosByViewId("$pkg:id/${Rules.browsers[pkg]}")?.firstOrNull() ?: return
                if (bar.isFocused) return                                   // still typing
                val url = bar.text?.toString() ?: return
                if (Rules.alwaysBlocked(url, filter) || Rules.sessionBlocks(url, session, c, Store.hidden)) {
                    leave("That site is blocked", GLOBAL_ACTION_BACK, GLOBAL_ACTION_HOME)
                }
            }
            session != null && pkg in GUARDED && mentionsLockIn() -> leave("LockIn stays on until the session ends", GLOBAL_ACTION_HOME)
        }
    }

    private fun showsShorts(): Boolean {
        val root = rootInActiveWindow ?: return false
        return SHORTS_VIEWS.any { root.findAccessibilityNodeInfosByViewId("$YOUTUBE:id/$it").isNotEmpty() }
    }

    /** Newer Settings screens don't answer text searches, so look through the screen ourselves. */
    private fun mentionsLockIn(): Boolean {
        val queue = ArrayDeque(listOfNotNull(rootInActiveWindow))
        var seen = 0
        while (queue.isNotEmpty() && seen++ < 600) {
            val n = queue.removeFirst()
            if (n.text?.contains("LockIn") == true || n.contentDescription?.contains("LockIn") == true) return true
            for (i in 0 until n.childCount) n.getChild(i)?.let(queue::add)
        }
        return false
    }

    private fun leave(why: String, vararg actions: Int) {
        val now = SystemClock.elapsedRealtime()
        if (now - lastAction < 1500) return       // one Back is enough; a second would close the app
        lastAction = now
        actions.forEachIndexed { i, a -> main.postDelayed({ performGlobalAction(a) }, i * 250L) }
        Toast.makeText(this, why, Toast.LENGTH_SHORT).show()
    }

    private fun label(pkg: String) =
        runCatching { packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString() }.getOrDefault("This app")

    override fun onInterrupt() {}

    companion object {
        @Volatile var instance: Guard? = null
        val running get() = instance != null
        const val FAMILY_DNS = "adult-filter-dns.cleanbrowsing.org"
        const val YOUTUBE = "com.google.android.youtube"
        val SHORTS_VIEWS = listOf("reel_recycler", "reel_player_page_container", "reel_watch_player", "shorts_container")
        val GUARDED = setOf(
            "com.android.settings", "com.google.android.packageinstaller", "com.android.packageinstaller",
            "com.google.android.permissioncontroller", "com.android.vending",
        )
    }
}
