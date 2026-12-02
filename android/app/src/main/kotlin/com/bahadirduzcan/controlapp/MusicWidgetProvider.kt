package com.bahadirduzcan.controlapp

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context

class MusicWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        // Render cached state immediately, then refresh live from Pear Desktop in background.
        MusicWidgetHelper.renderAllWidgets(context, appWidgetIds)
        MusicWidgetHelper.refreshAsync(context)
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        MusicWidgetHelper.refreshAsync(context)
    }
}
