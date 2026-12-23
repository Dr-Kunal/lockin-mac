package app.lockin.android

import android.app.TimePickerDialog
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import java.text.DateFormatSymbols

@Composable
fun PlansScreen() {
    var open by rememberSaveable { mutableStateOf<String?>(null) }
    val active = Store.active
    val plans = Store.config.plans.sortedWith(compareBy({ it.date ?: "" }, { it.startMinute }))
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Focus plans", style = Look.title)
            Text("Sessions that start on time, without you deciding.", style = Look.note)
        }
        Pill("Add plan", selected = true, tint = Look.accent(Mode.BLOCK), enabled = !active) {
            val p = Plan(enabled = false)
            Store.update { it.copy(plans = it.plans + p) }
            open = p.id
        }
    }
    if (active) Text("Plans can be changed when this session ends.", style = Look.note)
    if (plans.isEmpty()) Panel { Text("No plans yet. Add one, like weekdays 9:00 to 12:00.", style = Look.note) }
    plans.forEach { p -> PlanCard(p, open == p.id, active) { open = if (open == p.id) null else p.id } }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PlanCard(plan: Plan, open: Boolean, active: Boolean, toggle: () -> Unit) {
    val ctx = LocalContext.current
    val tint = Look.accent(plan.mode)
    val names = DateFormatSymbols.getInstance().shortWeekdays          // index 1 = Sunday
    fun change(f: (Plan) -> Plan) = Store.update { c -> c.copy(plans = c.plans.map { if (it.id == plan.id) f(it) else it }) }
    val days = when {
        plan.date != null -> "Once, on ${plan.date}"
        plan.days.size == 7 -> "Every day"
        plan.days == setOf(2, 3, 4, 5, 6) -> "Weekdays"
        plan.days.isEmpty() -> "No days picked"
        else -> (1..7).filter { it in plan.days }.joinToString { names[it] }
    }
    Panel {
        Row(Modifier.alpha(if (plan.enabled) 1f else 0.6f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.width(4.dp).height(40.dp).background(tint, CircleShape))
            Column(Modifier.weight(1f).clickable(onClick = toggle), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text("${Rules.clockTime(plan.startMinute)} to ${Rules.clockTime(plan.startMinute + plan.durationMinutes)}", style = Look.number(20))
                Text(listOf(plan.title, days, if (plan.mode == Mode.BLOCK) "Block distractions" else "Deep work").filter { it.isNotEmpty() }.joinToString(", "), style = Look.note, maxLines = 1)
            }
            Switch(plan.enabled, { on -> change { it.copy(enabled = on) } }, enabled = !active, colors = SwitchDefaults.colors(checkedTrackColor = tint))
        }
        if (open && !active) {
            HorizontalDivider(color = Look.line)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                (1..7).forEach { d ->
                    val on = d in plan.days
                    Pill(names[d], selected = on, tint = tint) { change { it.copy(days = if (on) it.days - d else it.days + d, date = null) } }
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Starts at", style = Look.body, modifier = Modifier.weight(1f))
                Pill(Rules.clockTime(plan.startMinute)) {
                    TimePickerDialog(ctx, { _, h, m -> change { it.copy(startMinute = h * 60 + m) } }, plan.startMinute / 60, plan.startMinute % 60, true).show()
                }
            }
            Stepper("Lasts", Rules.lengthText(plan.durationMinutes.toLong()),
                { change { it.copy(durationMinutes = (it.durationMinutes - 15).coerceAtLeast(15)) } },
                { change { it.copy(durationMinutes = (it.durationMinutes + 15).coerceAtMost(720)) } })
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Pill("Block distractions", selected = plan.mode == Mode.BLOCK, tint = Look.accent(Mode.BLOCK)) { change { it.copy(mode = Mode.BLOCK) } }
                Pill("Deep work", selected = plan.mode == Mode.ALLOW, tint = Look.accent(Mode.ALLOW)) { change { it.copy(mode = Mode.ALLOW) } }
            }
            Pill("Delete plan") { Store.update { c -> c.copy(plans = c.plans.filter { it.id != plan.id }) } }
        }
    }
}
