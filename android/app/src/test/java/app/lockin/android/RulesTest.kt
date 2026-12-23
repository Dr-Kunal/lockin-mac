package app.lockin.android

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RulesTest {
    private val c = Config()

    @Test fun hosts() {
        assertEquals("youtube.com", Rules.host("https://www.YouTube.com/watch?v=1"))
        assertEquals("m.youtube.com", Rules.host("m.youtube.com/shorts/abc"))
        assertNull(Rules.host("search for cats"))
        assertNull(Rules.host("localhost"))
        assertEquals("example.com", Rules.normalize("https://Example.com/x"))
        assertNull(Rules.normalize("exa mple"))
    }

    @Test fun always() {
        assertTrue(Rules.alwaysBlocked("instagram.com/reels/x", emptySet()))
        assertTrue(Rules.alwaysBlocked("https://m.youtube.com/shorts/abc", emptySet()))
        assertFalse(Rules.alwaysBlocked("youtube.com/watch?v=abc", emptySet()))
        assertFalse(Rules.alwaysBlocked("notinstagram.com", emptySet()))
        assertTrue(Rules.alwaysBlocked("www.bad.example/x", setOf("bad.example")))
    }

    @Test fun sessions() {
        assertFalse(Rules.sessionBlocks("youtube.com", null, c, emptySet()))
        assertTrue(Rules.sessionBlocks("youtube.com/watch", Mode.BLOCK, c, emptySet()))
        assertFalse(Rules.sessionBlocks("github.com", Mode.BLOCK, c, emptySet()))
        assertTrue(Rules.sessionBlocks("secret.example", Mode.BLOCK, c, setOf("secret.example")))
        assertTrue(Rules.sessionBlocks("wikipedia.org", Mode.ALLOW, c, emptySet()))
        assertFalse(Rules.sessionBlocks("docs.github.com", Mode.ALLOW, c, emptySet()))
        assertFalse(Rules.sessionBlocks("fonts.gstatic.com", Mode.ALLOW, c, emptySet()))
    }

    @Test fun apps() {
        assertTrue(Rules.appBlocked("com.instagram.android", null, c, emptySet()))
        assertFalse(Rules.appBlocked("com.google.android.youtube", null, c, emptySet()))
        assertTrue(Rules.appBlocked("com.google.android.youtube", Mode.BLOCK, c, emptySet()))
        assertTrue(Rules.appBlocked("com.google.android.youtube", Mode.ALLOW, c, emptySet()))
        assertFalse(Rules.appBlocked("com.android.chrome", Mode.ALLOW, c, emptySet()))
        assertFalse(Rules.appBlocked("com.google.android.dialer", Mode.ALLOW, c, emptySet()))
        assertFalse(Rules.appBlocked("some.launcher", Mode.ALLOW, c, setOf("some.launcher")))
    }

    @Test fun onlyStricter() {
        val loose = c.copy(sites = listOf("x.com"), apps = emptySet(), allowed = listOf("youtube.com"))
        val r = Rules.stricter(c, loose)
        assertTrue("youtube.com" in r.sites); assertTrue(r.apps.containsAll(c.apps)); assertEquals(c.allowed, r.allowed)
    }

    @Test fun plans() {
        val p = Plan(days = setOf(2), startMinute = 9 * 60, durationMinutes = 60)
        assertEquals(30 * 60_000L, Rules.dueMs(p, "2026-12-21", 2, 9 * 60 + 30, 0, null))
        assertNull(Rules.dueMs(p, "2026-12-21", 2, 9 * 60 + 30, 0, "2026-12-21"))     // already ran today
        assertNull(Rules.dueMs(p, "2026-12-22", 3, 9 * 60 + 30, 0, null))             // wrong day
        assertNull(Rules.dueMs(p, "2026-12-21", 2, 10 * 60, 0, null))                 // window over
        assertEquals(60 * 60_000L, Rules.dueMs(p.copy(date = "2026-12-25", days = emptySet()), "2026-12-25", 6, 9 * 60, 0, null))
    }

    @Test fun text() {
        assertEquals("1 h 30 min", Rules.lengthText(90))
        assertEquals("1 d", Rules.lengthText(1440))
        assertEquals("0:25:00", Rules.clock(25 * 60_000))
        assertEquals(1L, Rules.STOPS.first()); assertEquals(1440L, Rules.STOPS.last())
        assertTrue(listOf(25L, 60L, 120L, 240L, 480L).all { it in Rules.STOPS })
    }

    @Test fun breaks() {
        val b = BreakClock(BreakSettings(workMinutes = 1, shortSeconds = 5, longMinutes = 1, longEvery = 2))
        repeat(59) { assertFalse(b.tick(true)) }
        b.tick(true); assertEquals(BreakClock.Phase.WARN, b.phase)
        repeat(BreakClock.WARN) { b.tick(true) }
        assertEquals(BreakClock.Phase.BREAK, b.phase); assertFalse(b.long)
        repeat(5) { b.tick(true) }
        assertEquals(BreakClock.Phase.WORK, b.phase); assertEquals(1, b.taken)
        repeat(60 + BreakClock.WARN) { b.tick(true) }
        assertTrue(b.long); assertEquals(60, b.left)                                   // second break is long
        b.skip(); assertEquals(1, b.skipped)
        repeat(30) { b.tick(true) }; repeat(5) { b.tick(false) }
        assertEquals(60, b.left)                                                       // screen off as long as a break resets
        val strict = BreakClock(BreakSettings(strict = true)); strict.now(); strict.skip()
        assertEquals(BreakClock.Phase.BREAK, strict.phase)
    }
}
