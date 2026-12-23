package app.lockin.android

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp

@Composable
fun BreaksScreen() {
    val s = Store.config.breaks
    val tint = Look.accent(Mode.ALLOW)
    fun set(f: (BreakSettings) -> BreakSettings) = Store.update { it.copy(breaks = f(it.breaks)) }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Breaks", style = Look.title)
            Text("The screen goes black for a moment, so you rest.", style = Look.note)
        }
        Switch(s.enabled, { on -> set { it.copy(enabled = on) } }, colors = SwitchDefaults.colors(checkedTrackColor = tint))
    }
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Pill("Try it", enabled = Guard.running) { Guard.instance?.tryBreak() }
        Pill("Take a break now", enabled = Guard.running && s.enabled && (!s.sessionsOnly || Store.active)) { Guard.instance?.breakNow() }
    }
    Panel {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Pill("During sessions", selected = s.sessionsOnly, tint = tint) { set { it.copy(sessionsOnly = true) } }
            Pill("All the time", selected = !s.sessionsOnly, tint = tint) { set { it.copy(sessionsOnly = false) } }
        }
        HorizontalDivider(color = Look.line)
        Stepper("Work for", "${s.workMinutes} min", { set { it.copy(workMinutes = (it.workMinutes - 5).coerceAtLeast(5)) } }, { set { it.copy(workMinutes = (it.workMinutes + 5).coerceAtMost(120)) } })
        Stepper("Short break", if (s.shortSeconds < 60) "${s.shortSeconds} s" else "%d:%02d min".format(s.shortSeconds / 60, s.shortSeconds % 60),
            { set { it.copy(shortSeconds = step(it.shortSeconds, -1)) } }, { set { it.copy(shortSeconds = step(it.shortSeconds, 1)) } })
        Stepper("Long break", when (s.longEvery) { 0 -> "Off"; 1 -> "Every break"; else -> "Every ${s.longEvery} breaks" },
            { set { it.copy(longEvery = (it.longEvery - 1).coerceAtLeast(0)) } }, { set { it.copy(longEvery = (it.longEvery + 1).coerceAtMost(10)) } })
        if (s.longEvery > 0) Stepper("Long break length", "${s.longMinutes} min", { set { it.copy(longMinutes = (it.longMinutes - 5).coerceAtLeast(5)) } }, { set { it.copy(longMinutes = (it.longMinutes + 5).coerceAtMost(60)) } })
        HorizontalDivider(color = Look.line)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("No skipping", style = Look.body)
                Text("Removes Skip and Postpone from the break screen.", style = Look.note)
            }
            Switch(s.strict, { on -> set { it.copy(strict = on) } }, colors = SwitchDefaults.colors(checkedTrackColor = tint))
        }
    }
    Text("Breaks count only while the screen is on. Turning the screen off for as long as a break counts as one.", style = Look.note)
}

private val LENGTHS = listOf(20, 30, 45, 60, 120, 180, 300, 420, 600)
private fun step(now: Int, d: Int) = LENGTHS[(LENGTHS.indexOfLast { it <= now }.coerceAtLeast(0) + d).coerceIn(0, LENGTHS.size - 1)]

@Composable
fun Stepper(title: String, value: String, minus: () -> Unit, plus: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(title, style = Look.body, modifier = Modifier.weight(1f))
        Text(value, style = Look.note)
        Pill("", icon = Icons.Rounded.Remove, onClick = minus)
        Pill("", icon = Icons.Rounded.Add, onClick = plus)
    }
}
