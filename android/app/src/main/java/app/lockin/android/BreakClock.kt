package app.lockin.android

/**
 * When breaks happen. Counts only while the screen is on; a screen-off stretch as long as a break
 * counts as one. Kept free of Android classes so it can be unit-tested.
 */
class BreakClock(var s: BreakSettings) {
    enum class Phase { WORK, WARN, BREAK }
    var phase = Phase.WORK; private set
    var left = s.workMinutes * 60; private set
    var long = false; private set
    private var since = 0
    private var off = 0

    /** One second passed. Returns true when the break screen should be showing. */
    fun tick(screenOn: Boolean): Boolean {
        if (!screenOn) {
            if (phase == Phase.BREAK) { if (--left <= 0) finish(true) }
            else if (++off >= s.shortSeconds) { phase = Phase.WORK; left = s.workMinutes * 60 }
            return false
        }
        off = 0
        when (phase) {
            Phase.WORK -> if (--left <= 0) { phase = Phase.WARN; left = WARN; long = s.longEvery > 0 && since + 1 >= s.longEvery }
            Phase.WARN -> if (--left <= 0) { phase = Phase.BREAK; left = if (long) s.longMinutes * 60 else s.shortSeconds }
            Phase.BREAK -> if (--left <= 0) finish(true)
        }
        return phase == Phase.BREAK
    }

    fun skip() { if (!s.strict && phase != Phase.WORK) finish(false) }
    fun postpone() { if (!s.strict && phase != Phase.WORK) { phase = Phase.WORK; left = 5 * 60 } }
    fun now() { phase = Phase.BREAK; long = false; left = s.shortSeconds }
    fun reset() { phase = Phase.WORK; left = s.workMinutes * 60; since = 0; off = 0 }

    var taken = 0; private set
    var skipped = 0; private set

    private fun finish(done: Boolean) {
        if (done) taken++ else skipped++
        since = if (long) 0 else since + 1
        phase = Phase.WORK; left = s.workMinutes * 60
    }

    companion object { const val WARN = 10 }
}
