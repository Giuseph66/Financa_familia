package br.com.neurelix.financa

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** Três botões na tela inicial. Não mostra valores: a tela inicial é pública. */
class QuickAddWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = RemoteViews(context.packageName, R.layout.quick_add_widget)
        views.setOnClickPendingIntent(R.id.widget_speak, open(context, "speak"))
        views.setOnClickPendingIntent(R.id.widget_photo, open(context, "photo"))
        views.setOnClickPendingIntent(R.id.widget_type, open(context, "type"))
        manager.updateAppWidget(ids, views)
    }

    private fun open(context: Context, action: String): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction(MainActivity.ACTION_PREFIX + action)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        // A ação diferente já separa um PendingIntent do outro.
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
