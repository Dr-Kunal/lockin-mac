package app.lockin.android

import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class AppEntry(val pkg: String, val name: String, val icon: ImageBitmap)

@Composable
fun AppsScreen() {
    val ctx = LocalContext.current
    val apps by produceState(emptyList<AppEntry>()) {
        value = withContext(Dispatchers.IO) {
            val pm = ctx.packageManager
            pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), PackageManager.MATCH_ALL)
                .distinctBy { it.activityInfo.packageName }
                .filter { it.activityInfo.packageName != ctx.packageName && it.activityInfo.packageName !in Rules.essentialApps && it.activityInfo.packageName !in Rules.alwaysApps }
                .map { r ->
                    val d = r.loadIcon(pm)
                    val b = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
                    d.setBounds(0, 0, 96, 96); d.draw(Canvas(b))
                    AppEntry(r.activityInfo.packageName, r.loadLabel(pm).toString(), b.asImageBitmap())
                }.sortedBy { it.name.lowercase() }
        }
    }
    var mode by rememberSaveable { mutableStateOf(if (Store.active) Store.mode else Mode.BLOCK) }
    val active = Store.active
    val c = Store.config
    val chosen = if (mode == Mode.BLOCK) c.apps else c.allowedApps
    val tint = Look.accent(mode)

    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(if (mode == Mode.BLOCK) "Apps to block" else "Apps that stay open", style = Look.title)
        Text(if (mode == Mode.BLOCK) "Pick the ones that pull you away. They won't open during Block distractions."
            else "In Deep work, only these open. Calls, texts and settings always work.", style = Look.note)
    }
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Pill("Block distractions", selected = mode == Mode.BLOCK, tint = Look.accent(Mode.BLOCK)) { mode = Mode.BLOCK }
        Pill("Deep work", selected = mode == Mode.ALLOW, tint = Look.accent(Mode.ALLOW)) { mode = Mode.ALLOW }
    }
    if (active) Text(if (mode == Mode.BLOCK) "You can block more apps now. Unblocking waits until the session ends." else "This list can be changed when the session ends.", style = Look.note)
    if (apps.isEmpty()) Text("Loading apps…", style = Look.note)
    apps.chunked(3).forEach { row ->
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            row.forEach { a ->
                val on = a.pkg in chosen
                val locked = active && (mode == Mode.ALLOW || on)
                Box(
                    Modifier.weight(1f).background(if (on) tint.copy(alpha = 0.12f) else Look.panel, RoundedCornerShape(14.dp))
                        .border(if (on) 1.5.dp else 1.dp, if (on) tint.copy(alpha = 0.75f) else Look.line, RoundedCornerShape(14.dp))
                        .clickable(enabled = !locked) {
                            Store.update { cf ->
                                if (mode == Mode.BLOCK) cf.copy(apps = if (on) cf.apps - a.pkg else cf.apps + a.pkg)
                                else cf.copy(allowedApps = if (on) cf.allowedApps - a.pkg else cf.allowedApps + a.pkg)
                            }
                        }.padding(12.dp),
                ) {
                    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Image(a.icon, null, Modifier.size(44.dp).alpha(if (on && mode == Mode.BLOCK) 0.6f else 1f),
                            colorFilter = if (on && mode == Mode.BLOCK) ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0.15f) }) else null)
                        Text(a.name, style = Look.body.copy(fontSize = androidx.compose.ui.unit.TextUnit(13f, androidx.compose.ui.unit.TextUnitType.Sp)), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    if (on) Icon(if (mode == Mode.BLOCK) Icons.Rounded.Lock else Icons.Rounded.CheckCircle, null, tint = tint, modifier = Modifier.align(Alignment.TopEnd).size(18.dp))
                }
            }
            repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
        }
    }
}
