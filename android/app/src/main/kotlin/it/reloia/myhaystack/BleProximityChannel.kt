package it.reloia.myhaystack

import android.Manifest.permission
import android.annotation.SuppressLint
import android.app.NotificationManager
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
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

@SuppressLint("MissingPermission")
internal class BleProximityChannel(private val activity: MainActivity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "myhaystack/ble_proximity")
    private var key: BleProximity.Key? = null
    private var watchId: Int? = null
    private var scanner: BluetoothLeScanner? = null
    private var callback: ScanCallback? = null
    private var lastReading = 0L
    private data class PermissionRequest(
        val alert: Boolean, val permissions: Array<String>, val result: MethodChannel.Result
    )
    private var permissionRequest: PermissionRequest? = null
    private val notifications = activity.getSystemService(NotificationManager::class.java)
    private val radio = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (isInitialStickyBroadcast) return
            stopScan()
            if (key != null) sendReading("status" to (updateScan() ?: "scanning"))
        }
    }

    init {
        channel.setMethodCallHandler(::onCall)
        val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
        if (Build.VERSION.SDK_INT < 31) filter.addAction(LocationManager.MODE_CHANGED_ACTION)
        if (Build.VERSION.SDK_INT >= 33) activity.registerReceiver(radio, filter, Context.RECEIVER_EXPORTED)
        else activity.registerReceiver(radio, filter)
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "observe" -> {
                    key = BleProximity.Key(call.argument<ByteArray>("key")!!)
                    watchId = call.argument<Int>("watchId")!!
                    lastReading = 0
                    result.success(updateScan())
                }
                "stop" -> {
                    if (watchId == call.arguments) pause()
                    result.success(null)
                }
                "requestPermissions" -> requestPermissions(call.arguments == true, result)
                "openAppSettings" -> {
                    activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", activity.packageName, null)))
                    result.success(null)
                }
                "openBluetoothSettings" -> {
                    activity.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                    result.success(null)
                }
                "openLocationSettings" -> {
                    activity.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                    result.success(null)
                }
                "getAlert" -> {
                    val alert = TagAlert.read(activity, call.arguments as String)
                    result.success(alert?.let { mapOf("seconds" to it.seconds, "rssi" to it.rssi) })
                }
                "setAlert" -> {
                    val id = call.argument<String>("id")!!
                    val seconds = call.argument<Int>("seconds")
                    val alert = seconds?.let {
                        require(it in 15..600)
                        val threshold = call.argument<Int>("rssi")
                        require(threshold == null || threshold in -100..-40)
                        val bytes = call.argument<ByteArray>("key")!!
                        require(bytes.size == 28)
                        require(BleProximity.supported(activity) && BleProximity.canMonitor(activity)) {
                            "Grant Bluetooth permissions to monitor this tag."
                        }
                        require(canNotify()) { "Allow left-behind notifications in Android settings." }
                        TagAlert(id, call.argument<String>("name")!!, Base64.encodeToString(bytes, Base64.NO_WRAP),
                            it, threshold)
                    }
                    val previous = TagAlert.read(activity, id)
                    if (previous != alert) saveAlert(id, alert, previous)
                    else if (alert != null) TagAlertService.refresh(activity)
                    result.success(null)
                }
                "renameAlert" -> {
                    val id = call.argument<String>("id")!!
                    val alert = TagAlert.read(activity, id)
                    val name = call.argument<String>("name")!!
                    if (alert != null && alert.name != name) saveAlert(id, alert.copy(name = name), alert)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: RuntimeException) {
            result.error("ble", error.message ?: "Bluetooth operation failed.", null)
        }
    }

    private fun saveAlert(id: String, alert: TagAlert?, previous: TagAlert?) {
        TagAlert.save(activity, id, alert)
        try {
            TagAlertService.refresh(activity)
        } catch (error: RuntimeException) {
            TagAlert.save(activity, id, previous)
            throw error
        }
        notifications.cancel(id, TagAlertService.DEPARTURE_ID)
    }

    private fun canNotify(): Boolean = notifications.areNotificationsEnabled() &&
        (Build.VERSION.SDK_INT < 26 ||
            notifications.getNotificationChannel(TagAlertService.ALERT_CHANNEL)?.importance !=
                NotificationManager.IMPORTANCE_NONE)

    private fun requestPermissions(alert: Boolean, result: MethodChannel.Result) {
        if (permissionRequest != null) {
            result.error("ble", "Another permission request is open.", null)
            return
        }
        val needed = when {
            !BleProximity.supported(activity) -> {
                result.success(false)
                return
            }
            !BleProximity.canScan(activity) -> BleProximity.scanPermissions
            alert && !BleProximity.canMonitor(activity) -> arrayOf(permission.ACCESS_BACKGROUND_LOCATION)
            alert && Build.VERSION.SDK_INT >= 33 &&
                !BleProximity.hasPermission(activity, permission.POST_NOTIFICATIONS) ->
                arrayOf(permission.POST_NOTIFICATIONS)
            else -> {
                result.success(!alert || canNotify())
                return
            }
        }
        permissionRequest = PermissionRequest(alert, needed, result)
        activity.requestPermissions(needed, PERMISSIONS)
    }

    fun onPermissionResult(requestCode: Int) {
        if (requestCode != PERMISSIONS) return
        val request = permissionRequest ?: return
        permissionRequest = null
        if (request.permissions.all { BleProximity.hasPermission(activity, it) }) {
            requestPermissions(request.alert, request.result)
        } else {
            request.result.success(false)
        }
    }

    private fun updateScan(): String? {
        BleProximity.status(activity)?.let { return it }
        if (callback != null) return null
        val currentScanner = BleProximity.adapter(activity)?.bluetoothLeScanner ?: return "bluetoothOff"
        val scan = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                if (callback !== this || key?.matches(result) != true) return
                val now = SystemClock.elapsedRealtime()
                if (now - lastReading < 500) return
                lastReading = now
                sendReading("rssi" to result.rssi)
            }

            override fun onScanFailed(errorCode: Int) {
                if (callback !== this) return
                stopScan()
                sendReading("status" to "scanFailed")
            }
        }
        scanner = currentScanner
        callback = scan
        return try {
            currentScanner.startScan(listOf(BleProximity.findMyFilter),
                ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_BALANCED).build(), scan)
            null
        } catch (_: IllegalStateException) {
            stopScan()
            "bluetoothOff"
        } catch (_: SecurityException) {
            stopScan()
            "permission"
        }
    }

    private fun sendReading(reading: Pair<String, Any>) {
        channel.invokeMethod("reading", mapOf("watchId" to watchId, reading))
    }

    private fun stopScan() {
        callback?.let { runCatching { scanner?.stopScan(it) } }
        callback = null
        scanner = null
    }

    fun pause() {
        stopScan()
        key = null
        watchId = null
    }

    fun dispose() {
        pause()
        activity.unregisterReceiver(radio)
        channel.setMethodCallHandler(null)
    }

    companion object {
        private const val PERMISSIONS = 203
    }
}
