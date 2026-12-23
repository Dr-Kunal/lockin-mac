package app.lockin.android

/** What is blocked, kept free of Android classes so it can be unit-tested. */
object Rules {
    /** Blocked all the time. */
    val alwaysApps = setOf(
        "com.instagram.android", "com.instagram.lite",
        "com.zhiliaoapp.musically", "com.ss.android.ugc.trill",                  // TikTok
        "org.torproject.torbrowser", "org.torproject.torbrowser_alpha", "org.torproject.android",
    )
    val alwaysSites = setOf("instagram.com", "cdninstagram.com", "tiktok.com")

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

    fun blockedAddress(text: String, focus: Boolean, filter: Set<String>): Boolean {
        val h = host(text) ?: return false
        return under(h, alwaysSites) || isShorts(text) || (focus && (under(h, focusSites) || under(h, filter)))
    }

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

    /** Lengths the slider stops at, 1 minute to 1 day. */
    val STOPS = (1L..10L) + (15L..60L step 5) + (75L..240L step 15) + (270L..720L step 30) + (780L..1440L step 60)

    const val DAY_MIN = 1440L
    const val MAX_MS = 30 * DAY_MIN * 60_000
}
