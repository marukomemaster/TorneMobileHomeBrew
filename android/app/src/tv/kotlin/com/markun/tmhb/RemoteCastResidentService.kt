package com.markun.tmhb

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/// Resident mode for the TV edition's cast receiver
/// (owner request 2026-12-01): a foreground service whose
/// only job is to keep this app's process — and with it
/// the Dart-side cast receiver — alive after the viewer
/// leaves the app, so a phone can start playback without
/// the TV app being on screen.
///
/// The service hosts nothing itself: the receiver (the
/// HTTP server, the pairing state, the playback starts)
/// lives in the Flutter engine in this same process, and
/// keeping the process at foreground-service importance
/// is what keeps the engine's Dart isolate running while
/// the activity is stopped.
///
/// The service is deliberately NOT sticky. If the system
/// kills the process anyway, a resurrected service
/// without the engine would post a notification that
/// pretends to listen while nothing does; instead the
/// notification dies with the process, and the Dart side
/// starts the service again on the next launch while the
/// viewer's resident choice is on.
///
/// TV flavor only: the class sits in this flavor's
/// source set and is declared only in this flavor's
/// manifest. The bridge in MainActivity addresses it by
/// class name, so the standard edition — which contains
/// no such component — answers every start with false.
///
/// The running record is a SharedPreferences flag the
/// MainActivity bridge reads back for its isResident
/// answer: PREFS_NAME / RUNNING_KEY here and the
/// RESIDENT_* constants there must stay in step.
class RemoteCastResidentService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForegroundWithNotification()
        preferences().edit().putBoolean(RUNNING_KEY, true).apply()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        preferences().edit().putBoolean(RUNNING_KEY, false).apply()
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    private fun preferences() =
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun startForegroundWithNotification() {
        val manager =
            getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "スマホからの再生",
                    // Low importance: the notice sits quietly
                    // in the shade — it never pops over what
                    // the viewer is watching.
                    NotificationManager.IMPORTANCE_LOW,
                ),
            )
        }
        val launchIntent = packageManager
            .getLaunchIntentForPackage(packageName)
            ?.apply { addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT) }
        val contentIntent = launchIntent?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val icon = applicationInfo.icon.takeIf { it != 0 }
            ?: android.R.drawable.sym_def_app_icon
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        val notification = builder
            .setSmallIcon(icon)
            .setContentTitle(applicationInfo.loadLabel(packageManager))
            .setContentText("スマホからの再生を待っています")
            .setContentIntent(contentIntent)
            .build()
        // Target SDK 34+ requires the service type at the
        // startForeground call as well as in the manifest;
        // the constant is inlined, so naming it inside this
        // version branch is safe on older systems.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    companion object {
        private const val CHANNEL_ID = "remote_cast_resident"
        private const val NOTIFICATION_ID = 49317
        private const val PREFS_NAME = "tmhb_remote_cast_resident"
        private const val RUNNING_KEY = "running"
    }
}
