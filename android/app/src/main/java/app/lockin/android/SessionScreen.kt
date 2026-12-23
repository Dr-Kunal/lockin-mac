package app.lockin.android

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.FrontHand
import androidx.compose.material.icons.rounded.GpsFixed
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.Box
import java.text.DateFormat
import java.util.Date

@Composable
fun SessionScreen() {
    if (Store.active) Running() else Setup()
}

/** The session being set up, shared with the Start button pinned under the page. */
object Draft {
    var minutes by mutableStateOf(60L)
    var mode by mutableStateOf(Mode.BLOCK)
    var confirming by mutableStateOf(false)
}

@Composable
private fun Setup() {
    var minutes by Draft::minutes
    var mode by Draft::mode
    val stops = Rules.STOPS
    val last = (stops.size - 1).toFloat()
    val tint = Look.accent(mode)
    Dial(stops.indexOfLast { it <= minutes } / last, tint, drag = { f -> minutes = stops[(f * last).toInt().coerceIn(0, stops.size - 1)] }) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(Rules.lengthText(minutes), style = Look.number(if (minutes >= 1440 || minutes % 60 != 0L && minutes > 60) 30 else 38), maxLines = 1)
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Pill("", icon = Icons.Rounded.Remove) { minutes = (minutes - 1).coerceAtLeast(1) }
                Pill("", icon = Icons.Rounded.Add) { minutes = (minutes + 1).coerceAtMost(1440) }
            }
        }
    }
    Lengths(listOf(25L, 60L, 120L, 240L, 480L, 1440L)) { m -> Pill(Rules.lengthText(m), selected = minutes == m, tint = tint) { minutes = m } }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        ModeCard(Mode.BLOCK, mode, "Block distractions", "Everything opens except your list", Modifier.weight(1f)) { mode = it }
        ModeCard(Mode.ALLOW, mode, "Deep work", "Nothing opens except your list", Modifier.weight(1f)) { mode = it }
    }
    SiteList(mode)
    AlwaysPanel()
}

/** Always in view under the Session page, so it never needs scrolling to. */
@Composable
fun StartBar() {
    val tint = Look.accent(Draft.mode)
    Primary("Start session", tint) { Draft.confirming = true }
    if (Draft.confirming) AlertDialog(
        onDismissRequest = { Draft.confirming = false },
        title = { Text("Start a session of ${Rules.lengthText(Draft.minutes)}?") },
        text = { Text("It can't be stopped early. You can only add time.") },
        confirmButton = { TextButton({ Draft.confirming = false; Store.start(Draft.minutes, Draft.mode) }) { Text("Start, lock me in", color = tint) } },
        dismissButton = { TextButton({ Draft.confirming = false }) { Text("Not yet", color = Look.soft) } },
    )
}

@Composable
private fun Running() {
    val left = Store.remainingMs()
    val mode = Store.mode
    val tint = Look.accent(mode)
    var addDay by rememberSaveable { mutableStateOf(false) }
    Dial((left.toFloat() / maxOf(Store.totalMs, left, 1)), tint) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Rounded.Lock, null, tint = tint, modifier = Modifier.size(24.dp))
            Text(Rules.clock(left), style = Look.number(if (left >= 86_400_000) 30 else 40))
            val end = Date(System.currentTimeMillis() + left)
            Text("Ends " + (if (left >= 43_200_000) DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT) else DateFormat.getTimeInstance(DateFormat.SHORT)).format(end), style = Look.note)
        }
    }
    Lengths(listOf(15L, 60L, 240L)) { m -> Pill("Add ${Rules.lengthText(m)}", enabled = left < Rules.MAX_MS - 60_000) { Store.extend(m) } }
    Pill("Add 1 day", enabled = left < Rules.MAX_MS - 60_000) { addDay = true }
    SiteList(mode)
    AlwaysPanel()
    if (addDay) AlertDialog(
        onDismissRequest = { addDay = false },
        title = { Text("Add a whole day to this session?") },
        text = { Text("Added time can't be taken back. A session can run for up to 30 days in total.") },
        confirmButton = { TextButton({ addDay = false; Store.extend(1440) }) { Text("Add 1 day", color = tint) } },
        dismissButton = { TextButton({ addDay = false }) { Text("Cancel", color = Look.soft) } },
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Lengths(values: List<Long>, pill: @Composable (Long) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        values.forEach { pill(it) }
    }
}

@Composable
private fun ModeCard(m: Mode, current: Mode, title: String, detail: String, modifier: Modifier, pick: (Mode) -> Unit) {
    val on = m == current; val tint = Look.accent(m)
    Column(
        modifier.background(if (on) tint.copy(alpha = 0.12f) else Look.panel, RoundedCornerShape(14.dp))
            .border(if (on) 1.5.dp else 1.dp, if (on) tint.copy(alpha = 0.75f) else Look.line, RoundedCornerShape(14.dp))
            .clickable { pick(m) }.padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            Icon(if (m == Mode.BLOCK) Icons.Rounded.FrontHand else Icons.Rounded.GpsFixed, null, tint = if (on) tint else Look.text, modifier = Modifier.size(18.dp))
            Text(title, style = Look.head.copy(color = if (on) tint else Look.text), maxLines = 1)
        }
        Text(detail, style = Look.note)
    }
}

@Composable
private fun AlwaysPanel() {
    Panel {
        Text("Always blocked", style = Look.head)
        Text("Instagram, Reels, YouTube Shorts and TikTok, plus a safety filter. These stay blocked with or without a session.", style = Look.note)
    }
}

/** The list behind a mode. Blocked sites can always be added to; everything else waits until no session is running. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SiteList(mode: Mode) {
    val active = Store.active
    val c = Store.config
    val sites = (if (mode == Mode.BLOCK) c.sites else c.allowed).reversed()     // newest on top
    val canAdd = mode == Mode.BLOCK || !active
    var text by rememberSaveable { mutableStateOf("") }
    var note by rememberSaveable { mutableStateOf<String?>(null) }
    var hiding by rememberSaveable { mutableStateOf<List<String>>(emptyList()) }
    val entered = text.split(',', ' ', '\n').mapNotNull { Rules.normalize(it) }
    val tint = Look.accent(mode)
    fun add() {
        if (entered.isEmpty()) return
        Store.update { if (mode == Mode.BLOCK) it.copy(sites = (it.sites + entered).distinct()) else it.copy(allowed = (it.allowed + entered).distinct()) }
        text = ""
    }
    Panel {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(when {
                mode == Mode.BLOCK && active -> "Blocked sites. You can add more now."
                mode == Mode.BLOCK -> "Blocked sites"
                active -> "Only these sites are open"
                else -> "Only these sites stay open"
            }, style = Look.head, modifier = Modifier.weight(1f))
            Text("${sites.size}", style = Look.note)
        }
        if (canAdd) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.weight(1f).background(androidx.compose.ui.graphics.Color.Black.copy(alpha = 0.25f), RoundedCornerShape(10.dp))
                    .border(1.dp, Look.line, RoundedCornerShape(10.dp)).padding(horizontal = 12.dp, vertical = 10.dp)) {
                    if (text.isEmpty()) Text("Add a site, like example.com", style = Look.note.copy(color = Look.soft.copy(alpha = 0.5f)))
                    BasicTextField(text, { text = it; note = null }, singleLine = true, textStyle = Look.body, cursorBrush = SolidColor(tint),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { add() }), modifier = Modifier.fillMaxWidth())
                }
                Pill("Add", selected = entered.isNotEmpty(), tint = tint, enabled = entered.isNotEmpty()) { add() }
                if (mode == Mode.BLOCK) Pill("", icon = Icons.Rounded.VisibilityOff, enabled = entered.isNotEmpty()) {
                    val refused = entered.filter { Rules.under(it, c.allowed.toSet() + Rules.essentialSites) }
                    if (refused.isEmpty()) hiding = entered
                    else note = "${refused.joinToString()} is needed by your work sites, so it can't be blocked for good."
                }
            }
            note?.let { Text(it, style = Look.note) }
        }
        if (sites.isEmpty()) Text("No sites yet.", style = Look.note)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            sites.forEach { d ->
                Row(
                    Modifier.background(androidx.compose.ui.graphics.Color.White.copy(alpha = 0.08f), CircleShape)
                        .padding(start = 12.dp, end = if (active) 12.dp else 4.dp, top = 6.dp, bottom = 6.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(d, style = Look.body.copy(fontSize = androidx.compose.ui.unit.TextUnit(14f, androidx.compose.ui.unit.TextUnitType.Sp)))
                    if (!active) Icon(Icons.Rounded.Close, "Remove $d", tint = Look.soft, modifier = Modifier.size(22.dp).clickable {
                        Store.update { if (mode == Mode.BLOCK) it.copy(sites = it.sites - d) else it.copy(allowed = it.allowed - d) }
                    }.padding(4.dp))
                }
            }
        }
    }
    if (hiding.isNotEmpty()) AlertDialog(
        onDismissRequest = { hiding = emptyList() },
        title = { Text("Block ${hiding.joinToString()} for good?") },
        text = { Text("It won't appear in your list, and you won't be able to remove it. Check the spelling first.") },
        confirmButton = { TextButton({ Store.hide(hiding); hiding = emptyList(); text = ""; note = "Done. It's blocked in every session from now on." }) { Text("Block privately", color = tint) } },
        dismissButton = { TextButton({ hiding = emptyList() }) { Text("Cancel", color = Look.soft) } },
    )
}
