package app.lockin.android

/** What is blocked, kept free of Android classes so it can be unit-tested. */
object Rules {
    /** Blocked all the time. */
    val alwaysApps = setOf(
        "com.instagram.android", "com.instagram.lite",
        "com.zhiliaoapp.musically", "com.ss.android.ugc.trill",                  // TikTok
        "org.torproject.torbrowser", "org.torproject.torbrowser_alpha", "org.torproject.android",
        "com.reddit.frontpage",
    )
    val alwaysSites = setOf("instagram.com", "cdninstagram.com", "tiktok.com", "reddit.com", "redd.it", "redditmedia.com", "redditstatic.com")

    /** Blocked during focus unless changed in the app. */
    val focusApps = setOf(
        "com.google.android.youtube", "com.facebook.katana", "com.facebook.lite", "com.twitter.android",
        "com.reddit.frontpage", "com.snapchat.android", "com.instagram.barcelona", "com.pinterest",
        "com.netflix.mediaclient", "com.amazon.avod.thirdpartyclient", "in.startv.hotstar", "tv.twitch.android.app",
    )
    // Same as the Mac's default list.
    val focusSites = setOf(
        "youtube.com", "youtu.be", "instagram.com", "facebook.com", "twitter.com", "x.com", "reddit.com",
        "tiktok.com", "netflix.com", "primevideo.com", "hotstar.com", "twitch.tv", "hulu.com",
        "dailymotion.com", "pinterest.com", "tumblr.com", "9gag.com", "buzzfeed.com",
    )

    /** Deep work: the only sites that open. Same as the Mac's default list. */
    val workSites = setOf(
        "github.com", "githubusercontent.com", "githubassets.com", "stackoverflow.com", "claude.ai",
        "claude.com", "anthropic.com", "atlassian.net", "atlassian.com", "todoist.com", "google.com",
        "microsoft.com", "microsoftonline.com", "office.com", "sharepoint.com", "live.com", "intuit.com",
    )
    /** Pages of the work sites load from these too, so Deep work keeps them reachable. */
    val essentialSites = setOf(
        "gstatic.com", "googleapis.com", "googleusercontent.com", "msauth.net", "msftauth.net", "office.net", "office365.com",
        "sharepointonline.com", "live.net", "azureedge.net", "github.io", "sstatic.net", "atl-paas.net", "doist.com",
        "intuitcdn.net", "cloudflare.com", "jsdelivr.net", "claudeusercontent.com",
    )
    /** Deep work: the only apps that open, if installed. */
    val workApps = setOf(
        "com.android.chrome", "com.brave.browser", "com.google.android.gm", "com.google.android.calendar",
        "com.google.android.apps.docs", "com.google.android.apps.docs.editors.docs", "com.google.android.apps.docs.editors.sheets",
        "com.microsoft.teams", "com.microsoft.office.outlook", "com.slack", "com.todoist", "com.anthropic.claude",
        "com.atlassian.android.jira.core", "com.google.android.keep", "com.whatsapp",
    )
    /** Always reachable so the phone keeps working: calls, texts, settings, the keyboard, the home screen. */
    val essentialApps = setOf(
        "com.android.systemui", "com.android.settings", "com.google.android.dialer", "com.android.dialer", "com.android.server.telecom",
        "com.google.android.apps.messaging", "com.android.messaging", "com.google.android.contacts", "com.android.contacts",
        "com.google.android.permissioncontroller", "com.google.android.inputmethod.latin", "com.motorola.launcher3",
        "com.google.android.apps.nexuslauncher", "com.android.launcher3", "com.google.android.deskclock", "com.android.phone",
        "com.android.emergency", "com.google.android.apps.safetyhub",
    )

    /** Address-bar view of each browser we read. */
    val browsers = mapOf(
        "com.android.chrome" to "url_bar", "com.chrome.beta" to "url_bar", "com.brave.browser" to "url_bar",
        "com.microsoft.emmx" to "url_bar", "com.vivaldi.browser" to "url_bar", "com.kiwibrowser.browser" to "url_bar",
        "org.mozilla.firefox" to "mozac_browser_toolbar_url_view", "com.opera.browser" to "url_field",
        "com.sec.android.app.sbrowser" to "location_bar_edit_text", "com.duckduckgo.mobile.android" to "omnibarTextInput",
    )

    /** "https://www.YouTube.com/shorts/x" -> "youtube.com"; null when it isn't an address. */
    fun host(text: String): String? {
        val t = text.trim().lowercase()
        if (t.isEmpty() || t.any { it.isWhitespace() }) return null
        val h = t.substringAfter("://").substringBefore('/').substringBefore('?').substringBefore('#')
            .substringBefore(':').removePrefix("www.")
        return h.takeIf { '.' in it && !it.startsWith('.') && !it.endsWith('.') }
    }

    /** True when host is one of names or a subdomain of one. */
    fun under(host: String, names: Set<String>): Boolean {
        var h = host
        while (true) {
            if (h in names) return true
            val i = h.indexOf('.')
            if (i < 0) return false
            h = h.substring(i + 1)
        }
    }

    fun isShorts(text: String): Boolean {
        val h = host(text) ?: return false
        if (!under(h, setOf("youtube.com"))) return false
        return text.lowercase().substringAfter(h).startsWith("/shorts")
    }

    /** Blocked all the time, session or not. */
    fun alwaysBlocked(text: String, filter: Set<String>): Boolean {
        val h = host(text) ?: return false
        return under(h, alwaysSites) || under(h, filter) || isShorts(text)
    }

    /** Blocked by the session that is running, or null when none is. */
    fun sessionBlocks(text: String, session: Mode?, c: Config, hidden: Set<String>): Boolean {
        val h = host(text) ?: return false
        return when (session) {
            null -> false
            Mode.BLOCK -> under(h, c.sites.toSet() + hidden)
            Mode.ALLOW -> under(h, hidden) || !under(h, c.allowed.toSet() + essentialSites)
        }
    }

    fun appBlocked(pkg: String, session: Mode?, c: Config, home: Set<String>): Boolean = when {
        pkg in alwaysApps -> true
        session == Mode.BLOCK -> pkg in c.apps
        session == Mode.ALLOW -> pkg !in c.allowedApps && pkg !in essentialApps && pkg !in home
        else -> false
    }

    /** "https://www.Example.com/x" -> "example.com"; null when it isn't a site. */
    fun normalize(text: String): String? = host(text)?.takeIf { h -> h.all { it.isLetterOrDigit() || it == '.' || it == '-' } }

    /** What changing settings during a session may do: only make it stricter. */
    fun stricter(old: Config, new: Config) = old.copy(
        sites = (old.sites + new.sites).distinct(),
        apps = old.apps + new.apps,
    )

    /** Milliseconds left in the plan's window, if it should start now. [now] is minutes since midnight. */
    fun dueMs(p: Plan, today: String, weekday: Int, minuteOfDay: Int, secondOfMinute: Int, last: String?): Long? {
        if (!p.enabled || last == today) return null
        if (p.date?.let { it != today } ?: (weekday !in p.days)) return null
        val now = minuteOfDay * 60 + secondOfMinute
        val start = p.startMinute * 60; val end = start + p.durationMinutes * 60
        return if (now in start until end) (end - now) * 1000L else null
    }

    fun clockTime(minute: Int): String = "%d:%02d".format((minute / 60) % 24, minute % 60)

    fun lengthText(minutes: Long): String {
        val d = minutes / 1440; val h = minutes % 1440 / 60; val m = minutes % 60
        return listOfNotNull(d.takeIf { it > 0 }?.let { "$it d" }, h.takeIf { it > 0 }?.let { "$it h" },
            m.takeIf { it > 0 || minutes == 0L }?.let { "$it min" }).joinToString(" ")
    }

    fun clock(ms: Long): String {
        val s = (ms + 999) / 1000
        return if (s >= 86400) "${s / 86400}d ${"%02d:%02d".format(s % 86400 / 3600, s % 3600 / 60)}"
        else "%d:%02d:%02d".format(s / 3600, s % 3600 / 60, s % 60)
    }

    /** Lengths the dial stops at, 1 minute to 1 day, same as the Mac. */
    val STOPS = (1L..5L) + (10L..60L step 5) + (75L..240L step 15) + (270L..1440L step 30)

    const val DAY_MIN = 1440L
    const val MAX_MS = 30 * DAY_MIN * 60_000
}
