package app.lockin.android

import android.accessibilityservice.AccessibilityService
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.accessibility.AccessibilityEvent
import android.widget.Toast

/** Watches which app and screen is in front and sends the phone away from anything blocked. */
class Guard : AccessibilityService() {
    private lateinit var focus: Focus
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var filter: Set<String> = emptySet()
    private var lastAction = 0L
    private var ticks = 0

    override fun onServiceConnected() {
        focus = Focus(this)
        Thread {
            filter = assets.open("extra.txt").bufferedReader().useLines { l ->
                l.map { it.trim() }.filter { it.isNotEmpty() && !it.startsWith("#") }.toHashSet()
            }
        }.start()
        running = true
        main.post(tick)
    }

    override fun onDestroy() { running = false; main.removeCallbacks(tick); super.onDestroy() }

    private val tick = object : Runnable {
        override fun run() {
            val left = focus.remainingMs()
            val on = left > 0
            if (on && ticks % 10 == 0) focus.save(left)       // so a restart resumes from here
            if (on) holdFamilyDns()
            if (on != focus.applied) {
                if (on) Quiet.on(this@Guard) else { Quiet.off(this@Guard); Quiet.chime(this@Guard) }
                focus.applied = on
                FocusWidget.refresh(this@Guard)
            } else if (on && ticks % 30 == 0) FocusWidget.refresh(this@Guard)
            ticks++
            main.postDelayed(this, 1000)
        }
    }

    override fun onAccessibilityEvent(e: AccessibilityEvent) {
        val pkg = e.packageName?.toString() ?: return
        if (pkg == packageName || pkg == "com.android.systemui") return
        val on = focus.active
        when {
            pkg in Rules.alwaysApps || (on && pkg in focus.apps) -> leave(pkg, "${label(pkg)} is blocked", GLOBAL_ACTION_HOME)
            pkg == YOUTUBE && showsShorts() -> leave(pkg, "Shorts are blocked", GLOBAL_ACTION_BACK)
            pkg in Rules.browsers -> {
                val bar = rootInActiveWindow?.findAccessibilityNodeInfosByViewId("$pkg:id/${Rules.browsers[pkg]}")?.firstOrNull() ?: return
                if (bar.isFocused) return                                   // still typing
                if (Rules.blockedAddress(bar.text?.toString() ?: return, on, filter)) {
                    leave(pkg, "That site is blocked", GLOBAL_ACTION_BACK, GLOBAL_ACTION_HOME)
                }
            }
            on && pkg in GUARDED && mentionsLockIn() -> leave(pkg, "LockIn stays on until focus ends", GLOBAL_ACTION_HOME)
        }
    }

    /** If the family filter was set up, it stays set during focus. */
    private fun holdFamilyDns() {
        val cr = contentResolver
        val host = android.provider.Settings.Global.getString(cr, "private_dns_specifier") ?: return
        if (host != FAMILY_DNS) return
        if (android.provider.Settings.Global.getString(cr, "private_dns_mode") != "hostname") {
            runCatching { android.provider.Settings.Global.putString(cr, "private_dns_mode", "hostname") }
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

    private fun leave(pkg: String, why: String, vararg actions: Int) {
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
        @Volatile var running = false
        const val FAMILY_DNS = "adult-filter-dns.cleanbrowsing.org"
        const val YOUTUBE = "com.google.android.youtube"
        val SHORTS_VIEWS = listOf("reel_recycler", "reel_player_page_container", "reel_watch_player", "shorts_container")
        val GUARDED = setOf(
            "com.android.settings", "com.google.android.packageinstaller", "com.android.packageinstaller",
            "com.google.android.permissioncontroller", "com.android.vending",
        )
    }
}
