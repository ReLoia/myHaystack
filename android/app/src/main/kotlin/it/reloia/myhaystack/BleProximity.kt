package it.reloia.myhaystack

import android.Manifest.permission
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import java.util.Locale

internal object BleProximity {
    private const val APPLE = 0x004c
    private val prefix = byteArrayOf(0x12, 0x19)
    val findMyFilter: ScanFilter = ScanFilter.Builder().setManufacturerData(APPLE, prefix).build()

    fun adapter(context: Context): BluetoothAdapter? =
        context.getSystemService(BluetoothManager::class.java)?.adapter

    fun supported(context: Context): Boolean =
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE) &&
            adapter(context) != null

    fun hasPermission(context: Context, permission: String): Boolean =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    val scanPermissions: Array<String>
        get() = if (Build.VERSION.SDK_INT >= 31) {
            arrayOf(permission.BLUETOOTH_SCAN, permission.BLUETOOTH_CONNECT)
        } else {
            arrayOf(permission.ACCESS_FINE_LOCATION, permission.ACCESS_COARSE_LOCATION)
        }

    fun canScan(context: Context): Boolean = scanPermissions.all { hasPermission(context, it) }

    fun canMonitor(context: Context): Boolean =
        canScan(context) && (Build.VERSION.SDK_INT !in 29..30 ||
            hasPermission(context, permission.ACCESS_BACKGROUND_LOCATION))

    @SuppressLint("MissingPermission")
    fun status(context: Context): String? = when {
        !supported(context) -> "unsupported"
        !canScan(context) -> "permission"
        adapter(context)?.isEnabled != true -> "bluetoothOff"
        Build.VERSION.SDK_INT in 28..30 &&
            !context.getSystemService(LocationManager::class.java).isLocationEnabled -> "locationOff"
        else -> null
    }

    class Key(bytes: ByteArray) {
        init {
            require(bytes.size == 28)
        }

        // The first six key bytes are carried by the random static BLE address.
        private val address = bytes.take(6).mapIndexed { index, byte ->
            val value = byte.toInt() and 0xff
            String.format(Locale.ROOT, "%02X", if (index == 0) value or 0xc0 else value)
        }.joinToString(":")
        private val data = ByteArray(27).apply {
            prefix.copyInto(this)
            bytes.copyInto(this, destinationOffset = 3, startIndex = 6)
            this[25] = ((bytes[0].toInt() and 0xff) shr 6).toByte()
        }
        // State and hint can change independently of the advertisement key.
        private val mask = ByteArray(data.size) { 0xff.toByte() }.apply {
            this[2] = 0
            this[26] = 0
        }

        val filter: ScanFilter = ScanFilter.Builder().setManufacturerData(APPLE, data, mask).build()

        @SuppressLint("MissingPermission")
        fun matches(result: ScanResult): Boolean {
            if (!address.equals(result.device.address, ignoreCase = true)) return false
            val payload = result.scanRecord?.getManufacturerSpecificData(APPLE) ?: return false
            return payload.size == data.size && data.indices.all {
                (payload[it].toInt() and mask[it].toInt()) == (data[it].toInt() and mask[it].toInt())
            }
        }
    }
}
