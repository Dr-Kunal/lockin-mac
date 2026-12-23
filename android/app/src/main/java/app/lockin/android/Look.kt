package app.lockin.android

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/** The Mac app's colours and pieces. */
object Look {
    val ink = Color(0xFF0E1318)
    val text = Color(0xFFF2F0E8)
    val soft = text.copy(alpha = 0.62f)
    val panel = Color.White.copy(alpha = 0.055f)
    val line = Color.White.copy(alpha = 0.09f)
    fun accent(m: Mode) = if (m == Mode.BLOCK) Color(0xFFFF9E61) else Color(0xFF66D4BF)
    fun number(size: Int) = TextStyle(fontSize = size.sp, fontWeight = FontWeight.Medium, color = text, fontFeatureSettings = "tnum")
    val body = TextStyle(fontSize = 15.sp, color = text)
    val note = TextStyle(fontSize = 14.sp, color = soft)
    val head = TextStyle(fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = text)
    val title = TextStyle(fontSize = 24.sp, fontWeight = FontWeight.SemiBold, color = text)
}

@Composable
fun Panel(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.fillMaxWidth().background(Look.panel, RoundedCornerShape(16.dp)).border(1.dp, Look.line, RoundedCornerShape(16.dp)).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp), content = content,
    )
}

@Composable
fun Pill(text: String, selected: Boolean = false, tint: Color = Look.text, enabled: Boolean = true, icon: ImageVector? = null, padding: Dp = 14.dp, onClick: () -> Unit) {
    Row(
        Modifier.alpha(if (enabled) 1f else 0.4f).background(if (selected) tint else Color.White.copy(alpha = 0.07f), CircleShape)
            .clickable(enabled = enabled, onClick = onClick).padding(horizontal = padding, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        val fg = if (selected) Look.ink else Look.text
        if (icon != null) Icon(icon, null, Modifier.size(17.dp), tint = fg)
        if (text.isNotEmpty()) Text(text, style = TextStyle(fontSize = 14.sp, fontWeight = FontWeight.Medium, color = fg), maxLines = 1)
    }
}

@Composable
fun Primary(text: String, tint: Color, onClick: () -> Unit) {
    Box(
        Modifier.fillMaxWidth().background(tint, RoundedCornerShape(14.dp)).clickable(onClick = onClick).padding(vertical = 15.dp),
        contentAlignment = Alignment.Center,
    ) { Text(text, style = TextStyle(fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = Look.ink)) }
}

/** The ring of ticks from the Mac app. Drag around it to pick a length when [drag] is given. */
@Composable
fun Dial(fraction: Float, tint: Color, drag: ((Float) -> Unit)? = null, size: Dp = 280.dp, center: @Composable () -> Unit) {
    val now = rememberUpdatedState(fraction)
    val onDrag = rememberUpdatedState(drag)
    fun turn(o: Offset, w: Float): Float? {
        val dx = o.x - w / 2; val dy = o.y - w / 2
        if (hypot(dx, dy) < w * 0.22f) return null
        var f = ((atan2(dy, dx) + Math.PI / 2) / (2 * Math.PI)).toFloat()
        if (f < 0) f += 1
        return f
    }
    Box(
        Modifier.size(size).then(if (drag == null) Modifier else Modifier
            .pointerInput(Unit) { detectTapGestures { o -> turn(o, this.size.width.toFloat())?.let { onDrag.value?.invoke(it) } } }
            .pointerInput(Unit) {
                detectDragGestures { change, _ ->
                    var f = turn(change.position, this.size.width.toFloat()) ?: return@detectDragGestures
                    // Dragging past the top stops at the end instead of jumping to the other one.
                    if (kotlin.math.abs(f - now.value) > 0.5f) f = if (now.value > 0.5f) 1f else 0f
                    onDrag.value?.invoke(f)
                }
            }),
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.matchParentSize()) {
            val w = this.size.width; val outer = w / 2 - 10.dp.toPx(); val ticks = 72
            fun pt(t: Float, r: Float): Offset {
                val a = t * 2 * Math.PI - Math.PI / 2
                return Offset(w / 2 + (cos(a) * r).toFloat(), w / 2 + (sin(a) * r).toFloat())
            }
            for (i in 0 until ticks) {
                val t = i.toFloat() / ticks
                val len = (if (i % 6 == 0) 22 else 15).dp.toPx()
                drawLine(if (t < fraction) tint else Color.White.copy(alpha = 0.13f), pt(t, outer - len), pt(t, outer), 3.5.dp.toPx(), StrokeCap.Round)
            }
            if (drag != null) {
                val c = pt(fraction, outer - 8.dp.toPx())
                drawCircle(Look.ink, 16.dp.toPx(), c); drawCircle(Look.text, 12.dp.toPx(), c)
            }
        }
        center()
    }
}
