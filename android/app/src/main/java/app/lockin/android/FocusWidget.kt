package app.lockin.android

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** The Focus button on the home screen. */
class FocusWidget : AppWidgetProvider() {
    override fun onUpdate(ctx: Context, m: AppWidgetManager, ids: IntArray) = refresh(ctx)

    companion object {
        fun refresh(ctx: Context) {
            val m = AppWidgetManager.getInstance(ctx)
            val ids = m.getAppWidgetIds(ComponentName(ctx, FocusWidget::class.java))
            if (ids.isEmpty()) return
            Store.init(ctx); val left = Store.remainingMs()
            val v = RemoteViews(ctx.packageName, R.layout.widget)
            v.setTextViewText(R.id.title, if (left > 0) "Focusing" else "Focus")
            v.setTextViewText(R.id.left, if (left > 0) Rules.lengthText((left + 59_999) / 60_000) + " left" else "Tap to start")
            val open = Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            v.setOnClickPendingIntent(R.id.root, PendingIntent.getActivity(ctx, 0, open, PendingIntent.FLAG_IMMUTABLE))
            m.updateAppWidget(ids, v)
        }
    }
}
