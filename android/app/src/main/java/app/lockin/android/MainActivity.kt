package app.lockin.android

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.widget.CheckBox
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.TextView

class MainActivity : Activity() {
    private lateinit var focus: Focus
    private lateinit var page: LinearLayout
    private lateinit var clock: TextView
    private val main = Handler(Looper.getMainLooper())
    private var minutes = 60L
    private var shownActive: Boolean? = null

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        focus = Focus(this)
        page = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(20), dp(20), dp(32)) }
        val scroll = ScrollView(this).apply { setBackgroundColor(INK); addView(page) }
        scroll.setOnApplyWindowInsetsListener { v, i ->
            val bars = i.getInsets(android.view.WindowInsets.Type.systemBars())
            v.setPadding(0, bars.top, 0, bars.bottom); i
        }
        setContentView(scroll)
    }

    override fun onResume() { super.onResume(); shownActive = null; main.post(tick) }
    override fun onPause() { super.onPause(); main.removeCallbacks(tick) }

    private val tick = object : Runnable {
        override fun run() {
            val left = focus.remainingMs()
            if (shownActive != (left > 0)) build()
            clock.text = if (left > 0) Rules.clock(left) else Rules.lengthText(minutes)
            main.postDelayed(this, 500)
        }
    }

    private fun build() {
        val active = focus.active
        shownActive = active
        page.removeAllViews()
        page.addView(text("LockIn", 30f, TEXT, bold = true))
        page.addView(text(if (active) "Focus is on. It ends when the timer runs out." else "Reels, Shorts and Instagram are always blocked.", 15f, SOFT), gap(4))

        if (!Guard.running) page.addView(card {
            addView(text("Turn on LockIn", 18f, TEXT, bold = true))
            addView(text("It needs Accessibility to see which app is open, so it can close Reels, Shorts and blocked apps.", 14f, SOFT), gap(6))
            addView(button("Open settings", ORANGE) { startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }, gap(12))
        }, gap(20))

        page.addView(card {
            clock = text("", 54f, TEXT, bold = false).apply { gravity = Gravity.CENTER; typeface = Typeface.create("sans-serif-light", Typeface.NORMAL) }
            addView(clock, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
            if (active) {
                addView(text("Add time", 14f, SOFT), gap(12))
                addView(chips(listOf(15L, 60L, 1440L)) { m -> focus.extend(m); FocusWidget.refresh(this@MainActivity) }, gap(8))
            } else {
                val bar = SeekBar(this@MainActivity).apply { max = Rules.STOPS.size - 1; progress = Rules.STOPS.indexOf(60L) }
                bar.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                    override fun onProgressChanged(s: SeekBar, p: Int, user: Boolean) { minutes = Rules.STOPS[p] }
                    override fun onStartTrackingTouch(s: SeekBar) {}
                    override fun onStopTrackingTouch(s: SeekBar) {}
                })
                minutes = 60
                addView(bar, gap(10))
                addView(chips(listOf(25L, 60L, 120L, 240L, 1440L)) { m -> minutes = m; bar.progress = Rules.STOPS.indexOf(m) }, gap(8))
                addView(button("Start focus", ORANGE) { confirmStart() }, gap(16))
            }
        }, gap(20))

        page.addView(card {
            addView(text("Always blocked", 17f, TEXT, bold = true))
            addView(text("Instagram, Reels, YouTube Shorts, TikTok, Tor, and sites on the filter list", 14f, SOFT), gap(4))
        }, gap(16))

        page.addView(card {
            addView(text("Blocked during focus", 17f, TEXT, bold = true))
            addView(text(if (active) "You can add apps now. Removing waits until focus ends." else "Tick the apps that distract you.", 14f, SOFT), gap(4))
            addView(text("Sites: YouTube, Facebook, X, Reddit, Netflix and more.", 14f, SOFT), gap(4))
            val chosen = focus.apps
            launcherApps().sortedWith(compareBy({ it.first !in chosen }, { it.second.lowercase() })).forEach { (pkg, name) ->
                if (pkg in Rules.alwaysApps) return@forEach
                addView(CheckBox(this@MainActivity).apply {
                    text = name; setTextColor(TEXT); textSize = 15f; isChecked = pkg in chosen
                    buttonTintList = android.content.res.ColorStateList.valueOf(ORANGE)
                    isEnabled = !(active && isChecked)
                    setOnCheckedChangeListener { v, on ->
                        focus.apps = if (on) focus.apps + pkg else focus.apps - pkg
                        if (focus.active && on) v.isEnabled = false
                    }
                }, gap(2))
            }
        }, gap(16))
    }

    private fun confirmStart() {
        if (!Guard.running) {
            AlertDialog.Builder(this).setMessage("Turn on LockIn in Accessibility first, so focus can actually block things.")
                .setPositiveButton("Open settings") { _, _ -> startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }.show()
            return
        }
        AlertDialog.Builder(this).setTitle("Focus for ${Rules.lengthText(minutes)}?")
            .setMessage("It can't be stopped early. You can only add time.")
            .setPositiveButton("Start") { _, _ -> focus.start(minutes); FocusWidget.refresh(this); build() }
            .setNegativeButton("Not yet", null).show()
    }

    private fun launcherApps(): List<Pair<String, String>> {
        val i = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return packageManager.queryIntentActivities(i, PackageManager.MATCH_ALL)
            .map { it.activityInfo.packageName to it.loadLabel(packageManager).toString() }
            .filter { it.first != packageName && it.first !in ESSENTIAL }.distinctBy { it.first }
    }

    // --- small view helpers

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun gap(top: Int) = LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(top) }

    private fun text(s: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        text = s; textSize = size; setTextColor(color); if (bold) setTypeface(typeface, Typeface.BOLD)
    }

    private fun card(fill: LinearLayout.() -> Unit) = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(18), dp(18), dp(18), dp(18))
        background = GradientDrawable().apply { cornerRadius = dp(22).toFloat(); setColor(CARD); setStroke(dp(1), LINE) }
        fill()
    }

    private fun button(s: String, color: Int, onClick: () -> Unit) = Button(this).apply {
        text = s; isAllCaps = false; textSize = 16f; setTextColor(INK); setTypeface(typeface, Typeface.BOLD)
        background = GradientDrawable().apply { cornerRadius = dp(26).toFloat(); setColor(color) }
        minHeight = dp(52); setOnClickListener { onClick() }
    }

    private fun chips(values: List<Long>, onPick: (Long) -> Unit): View {
        val row = LinearLayout(this)
        values.forEach { m ->
            row.addView(Button(this).apply {
                text = if (shownActive == true) "+" + Rules.lengthText(m) else Rules.lengthText(m)
                isAllCaps = false; textSize = 14f; setTextColor(TEXT); minHeight = dp(40); minWidth = 0
                setPadding(dp(14), 0, dp(14), 0)
                background = GradientDrawable().apply { cornerRadius = dp(20).toFloat(); setColor(CHIP) }
                setOnClickListener { onPick(m) }
            }, LinearLayout.LayoutParams(WRAP_CONTENT, dp(40)).apply { rightMargin = dp(8) })
        }
        return HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false; addView(row) }
    }

    companion object {
        val INK = Color.parseColor("#0E1116"); val CARD = Color.parseColor("#171B22"); val CHIP = Color.parseColor("#232933")
        val LINE = Color.parseColor("#262C36"); val TEXT = Color.parseColor("#F2EFEA"); val SOFT = Color.parseColor("#9AA0A8")
        val ORANGE = Color.parseColor("#F08A4B")
        val ESSENTIAL = setOf("com.android.settings", "com.google.android.dialer", "com.android.dialer", "com.google.android.apps.messaging",
            "com.google.android.contacts", "com.android.contacts", "com.android.camera", "com.motorola.camera3", "com.google.android.deskclock")
    }
}
