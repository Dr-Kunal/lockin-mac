package app.lockin.android

import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

enum class Page(val title: String) { SESSION("Session"), BREAKS("Breaks"), APPS("Apps"), PLANS("Plans") }

class MainActivity : ComponentActivity() {
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        Store.init(this)
        enableEdgeToEdge()
        setContent {
            MaterialTheme(colorScheme = darkColorScheme(primary = Look.accent(Mode.BLOCK), background = Look.ink, surface = Color(0xFF1A1F26))) { Shell() }
        }
    }
}

/** Ticks every half second so the clock and the session state stay current. */
@Composable
fun rememberNow(): Long {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) { while (true) { delay(500); now = System.currentTimeMillis(); Store.tick = now } }
    return now
}

@Composable
fun Shell() {
    var page by rememberSaveable { mutableStateOf(Page.SESSION) }
    rememberNow()
    val glow = Look.accent(if (Store.active) Store.mode else Mode.BLOCK).copy(alpha = 0.10f)
    Column(
        Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0xFF1C1712), Look.ink), endY = 1400f))
            .background(Brush.radialGradient(listOf(glow, Color.Transparent), radius = 900f)).safeDrawingPadding(),
    ) {
    Column(
        Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 18.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp), horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Page.entries.forEach { p ->
                val icon = when (p) { Page.SESSION -> Icons.Rounded.Timer; Page.BREAKS -> Icons.Rounded.Bedtime; Page.APPS -> Icons.Rounded.GridView; Page.PLANS -> Icons.Rounded.CalendarMonth }
                Pill(p.title, selected = page == p, icon = icon, padding = 10.dp) { page = p }
            }
        }
        if (!Guard.running) SetupCard()
        when (page) {
            Page.SESSION -> SessionScreen()
            Page.BREAKS -> BreaksScreen()
            Page.APPS -> AppsScreen()
            Page.PLANS -> PlansScreen()
        }
    }
    if (page == Page.SESSION && !Store.active) {
        Column(Modifier.background(Look.ink.copy(alpha = 0.92f)).padding(horizontal = 18.dp, vertical = 12.dp)) { StartBar() }
    }
    }
}

@Composable
fun SetupCard() {
    val ctx = androidx.compose.ui.platform.LocalContext.current
    Panel {
        Text("Turn on LockIn", style = Look.head)
        Text("It needs Accessibility to see which app is open, so it can close Reels, Shorts and anything you block.", style = Look.note)
        Pill("Open settings", selected = true, tint = Look.accent(Mode.BLOCK)) { ctx.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }
    }
}
