package it.reloia.myhaystack

import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.bluetooth.BluetoothAdapter
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Base64
import org.json.JSONObject

internal data class TagAlert(val id: String, val name: String, val key: String, val seconds: Int, val rssi: Int?) {
    fun toJson(): JSONObject = JSONObject()
        .put("name", name).put("key", key).put("seconds", seconds).put("rssi", rssi ?: JSONObject.NULL)

    companion object {
        fun read(context: Context, id: String): TagAlert? = runCatching {
            val value = preferences(context).getString(id, null) ?: return null
            val json = JSONObject(value)
            TagAlert(id, json.getString("name"), json.getString("key"), json.getInt("seconds"),
                if (json.isNull("rssi")) null else json.getInt("rssi"))
        }.getOrNull()

        fun all(context: Context): List<TagAlert> =
            preferences(context).all.keys.mapNotNull { read(context, it) }

        fun save(context: Context, id: String, alert: TagAlert?) {
            val edit = preferences(context).edit()
            if (alert == null) edit.remove(id) else edit.putString(id, alert.toJson().toString())
            edit.apply()
        }

        private fun preferences(context: Context) = context.getSharedPreferences("tag_alerts", Context.MODE_PRIVATE)
    }
}

@SuppressLint("MissingPermission")
class TagAlertService : Service() {
    private class Watched(val alert: TagAlert) {
        val key = BleProximity.Key(Base64.decode(alert.key, Base64.NO_WRAP))
        val presence = TagAlertState(alert.seconds * 1000L, alert.rssi)
    }

    private val handler = Handler(Looper.getMainLooper())
    private val evaluate = Runnable { evaluateAlerts() }
    private val retry = Runnable { startScan() }
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val alarms by lazy { getSystemService(AlarmManager::class.java) }
    private val alarmIntent by lazy {
        PendingIntent.getBroadcast(this, 0, Intent(this, TagAlertReceiver::class.java).setAction(CHECK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
    private var alarmPending = false
    private var watched = emptyList<Watched>()
    private var scanner: BluetoothLeScanner? = null
    private var callback: ScanCallback? = null
    private var reportDelay = 0L
    private var allowBatching = true

    private val radio = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            stopScan()
            watched = watched.map { Watched(it.alert) }
            startScan()
        }
    }

    override fun onCreate() {
        super.onCreate()
        active = this
        val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
        if (Build.VERSION.SDK_INT < 31) filter.addAction(LocationManager.MODE_CHANGED_ACTION)
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(radio, filter, RECEIVER_EXPORTED)
        else registerReceiver(radio, filter)
    }

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val alerts = TagAlert.all(this)
        if (alerts.isEmpty() || !BleProximity.canMonitor(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        createChannels()
        startForeground(MONITOR_ID, notification(MONITOR_CHANNEL, "Tag alerts active",
            "Watching ${alerts.size} ${if (alerts.size == 1) "tag" else "tags"} over Bluetooth").build())
        if (watched.map { it.alert } != alerts) {
            stopScan()
            val existing = watched.associateBy { it.alert.id }
            watched = alerts.map { alert ->
                existing[alert.id]?.takeIf { it.alert == alert } ?: Watched(alert)
            }
        }
        startScan()
        evaluateAlerts()
        return START_STICKY
    }

    private fun startScan() {
        handler.removeCallbacks(retry)
        if (callback != null || watched.isEmpty() || BleProximity.status(this) != null) return
        val adapter = BleProximity.adapter(this) ?: return
        val currentScanner = adapter.bluetoothLeScanner ?: return
        reportDelay = if (allowBatching && adapter.isOffloadedScanBatchingSupported) 5000 else 0
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_POWER)
            .setReportDelay(reportDelay).build()
        val scan = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                if (callback === this) acceptResults(listOf(result))
            }

            override fun onBatchScanResults(results: MutableList<ScanResult>) {
                if (callback === this) acceptResults(results.sortedBy { it.timestampNanos })
            }

            override fun onScanFailed(errorCode: Int) {
                if (callback === this) retryScan()
            }
        }
        scanner = currentScanner
        callback = scan
        try {
            currentScanner.startScan(watched.map { it.key.filter }, settings, scan)
        } catch (_: IllegalStateException) {
            retryScan()
        } catch (_: SecurityException) {
            retryScan()
        }
    }

    private fun retryScan() {
        val usedBatching = reportDelay > 0
        stopScan()
        watched = watched.map { Watched(it.alert) }
        allowBatching = false
        handler.postDelayed(retry, if (usedBatching) 1_000 else 30_000)
    }

    private fun acceptResults(results: List<ScanResult>) {
        for (result in results) {
            val time = result.timestampNanos / 1_000_000
            for (tag in watched) {
                if (tag.key.matches(result)) {
                    tag.presence.see(result.rssi, time)?.let { notifyDeparture(tag.alert, it) }
                }
            }
        }
        evaluateAlerts()
    }

    private fun evaluateAlerts() {
        handler.removeCallbacks(evaluate)
        if (callback == null || BleProximity.status(this) != null || !BleProximity.canMonitor(this)) {
            cancelAlarm()
            return
        }
        val now = SystemClock.elapsedRealtime()
        for (tag in watched) {
            tag.presence.check(now - reportDelay)?.let { notifyDeparture(tag.alert, it) }
        }
        val deadline = watched.mapNotNull { it.presence.deadline }.minOrNull()
        if (deadline == null) {
            cancelAlarm()
            return
        }
        val remaining = (deadline + reportDelay - now).coerceAtLeast(1)
        handler.postDelayed(evaluate, remaining)
        if (!alarmPending) {
            // The main looper can sleep with the screen off. Use one inexact wake-up as a fallback.
            alarms.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP,
                now + maxOf(remaining, 60_000L), alarmIntent)
            alarmPending = true
        }
    }

    private fun cancelAlarm() {
        if (alarmPending) alarms.cancel(alarmIntent)
        alarmPending = false
    }

    private fun stopScan() {
        handler.removeCallbacks(evaluate)
        handler.removeCallbacks(retry)
        cancelAlarm()
        callback?.let { runCatching { scanner?.stopScan(it) } }
        callback = null
        scanner = null
    }

    private fun createChannels() {
        if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(NotificationChannel(MONITOR_CHANNEL,
                "Bluetooth tag monitoring", NotificationManager.IMPORTANCE_LOW))
            notifications.createNotificationChannel(NotificationChannel(ALERT_CHANNEL,
                "Left-behind alerts", NotificationManager.IMPORTANCE_HIGH))
        }
    }

    private fun notifyDeparture(alert: TagAlert, reason: TagAlertState.Reason) {
        // Consult saved settings in case the service is still applying a change.
        if (TagAlert.read(this, alert.id) != alert) return
        val text = when (reason) {
            TagAlertState.Reason.MISSING -> "No Bluetooth signal for at least ${alert.seconds} seconds."
            TagAlertState.Reason.WEAK -> "Bluetooth signal stayed weak for at least ${alert.seconds} seconds."
        }
        val notification = notification(ALERT_CHANNEL, "You may have left ${alert.name} behind", text)
            .setAutoCancel(true).setPriority(Notification.PRIORITY_HIGH)
            .setDefaults(Notification.DEFAULT_ALL).build()
        notifications.notify(alert.id, DEPARTURE_ID, notification)
    }

    @Suppress("DEPRECATION")
    private fun notification(channel: String, title: String, text: String): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channel)
            else Notification.Builder(this)
        val openApp = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return builder.setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setContentTitle(title).setContentText(text).setContentIntent(openApp)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setOngoing(channel == MONITOR_CHANNEL)
    }

    override fun onDestroy() {
        active = null
        unregisterReceiver(radio)
        stopScan()
        super.onDestroy()
    }

    companion object {
        internal const val CHECK = "it.reloia.myhaystack.CHECK_TAG_ALERTS"
        internal const val ALERT_CHANNEL = "left_behind_alerts"
        private const val MONITOR_CHANNEL = "bluetooth_tag_monitoring"
        private const val MONITOR_ID = 41
        internal const val DEPARTURE_ID = 42
        private var active: TagAlertService? = null

        internal fun checkOnWake() {
            active?.apply {
                alarmPending = false
                evaluateAlerts()
            }
        }

        internal fun refresh(context: Context) {
            val intent = Intent(context, TagAlertService::class.java)
            if (TagAlert.all(context).isEmpty() || !BleProximity.canMonitor(context)) {
                context.stopService(intent)
            } else if (Build.VERSION.SDK_INT >= 26) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }
}

class TagAlertReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            TagAlertService.CHECK -> TagAlertService.checkOnWake()
            Intent.ACTION_BOOT_COMPLETED -> runCatching { TagAlertService.refresh(context) }
        }
    }
}
