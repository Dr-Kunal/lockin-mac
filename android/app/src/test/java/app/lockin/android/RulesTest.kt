package app.lockin.android

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RulesTest {
    @Test fun hosts() {
        assertEquals("youtube.com", Rules.host("https://www.YouTube.com/watch?v=1"))
        assertEquals("m.youtube.com", Rules.host("m.youtube.com/shorts/abc"))
        assertNull(Rules.host("search for cats"))
        assertNull(Rules.host("localhost"))
    }

    @Test fun alwaysBlocked() {
        assertTrue(Rules.blockedAddress("instagram.com/reels/x", false, emptySet()))
        assertTrue(Rules.blockedAddress("https://m.youtube.com/shorts/abc", false, emptySet()))
        assertTrue(Rules.blockedAddress("youtube.com/shorts", false, emptySet()))
        assertFalse(Rules.blockedAddress("youtube.com/watch?v=abc", false, emptySet()))
        assertFalse(Rules.blockedAddress("github.com", true, emptySet()))
        assertFalse(Rules.blockedAddress("notinstagram.com", false, emptySet()))
    }

    @Test fun focusBlocked() {
        assertTrue(Rules.blockedAddress("youtube.com/watch?v=abc", true, emptySet()))
        assertTrue(Rules.blockedAddress("old.reddit.com/r/x", true, emptySet()))
        assertTrue(Rules.blockedAddress("bad.example", true, setOf("bad.example")))
        assertTrue(Rules.blockedAddress("www.bad.example/x", false, setOf("bad.example")))
    }

    @Test fun text() {
        assertEquals("1 h 30 min", Rules.lengthText(90))
        assertEquals("1 d", Rules.lengthText(1440))
        assertEquals("0:25:00", Rules.clock(25 * 60_000))
        assertEquals("1d 00:00", Rules.clock(86_400_000))
    }

    @Test fun stops() {
        assertEquals(1L, Rules.STOPS.first()); assertEquals(1440L, Rules.STOPS.last())
        assertTrue(listOf(25L, 60L, 120L, 240L).all { it in Rules.STOPS })
    }
}
