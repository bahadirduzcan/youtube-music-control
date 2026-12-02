package com.bahadirduzcan.controlapp

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class MusicControlReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != MusicWidgetHelper.ACTION_PREVIOUS &&
            action != MusicWidgetHelper.ACTION_PLAY_PAUSE &&
            action != MusicWidgetHelper.ACTION_NEXT &&
            action != MusicWidgetHelper.ACTION_REFRESH
        ) {
            return
        }

        val pendingResult = goAsync()
        MusicWidgetHelper.executor.execute {
            try {
                MusicWidgetHelper.executeControlAndRefresh(context, action)
            } finally {
                pendingResult.finish()
            }
        }
    }
}
