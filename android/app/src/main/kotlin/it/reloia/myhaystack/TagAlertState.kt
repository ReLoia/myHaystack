package it.reloia.myhaystack

internal class TagAlertState(private val delayMs: Long, private val weakRssi: Int?) {
    enum class Reason { MISSING, WEAK }

    private var lastSeen: Long? = null
    private var weakSince: Long? = null
    private var armed = false
    private var signal: Double? = null

    fun see(rssi: Int, now: Long): Reason? {
        val previous = lastSeen
        if (previous != null && now <= previous) return null
        if (previous == null || now - previous >= delayMs) {
            signal = null
            weakSince = null
        }
        lastSeen = now
        val smoothed = signal?.let { it * 0.65 + rssi * 0.35 } ?: rssi.toDouble()
        signal = smoothed
        if (weakRssi == null || smoothed > weakRssi) {
            weakSince = null
            if (weakRssi == null || smoothed >= weakRssi + 5) armed = true
        } else if (weakSince == null) {
            weakSince = now
        }
        return if (armed && weakSince?.let { now - it >= delayMs } == true) {
            disarm(Reason.WEAK)
        } else null
    }

    val deadline: Long?
        get() = if (armed) lastSeen?.plus(delayMs) else null

    fun check(now: Long): Reason? =
        if (deadline?.let { now >= it } == true) disarm(Reason.MISSING) else null

    private fun disarm(reason: Reason): Reason {
        armed = false
        signal = null
        weakSince = null
        return reason
    }
}
