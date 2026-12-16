package com.strongvpn.client.strongvpn_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.TrafficStats
import android.net.VpnService
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.Process
import android.util.Log
import com.strongvpn.xraycore.xraymobile.Xraymobile
import java.util.concurrent.Callable
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/**
 * VpnService that establishes the TUN interface and hands its file
 * descriptor to the in-process Xray-core (gomobile binding).
 *
 * Runs as an Android Foreground Service with an ongoing notification to
 * prevent OS battery savers and Doze mode from killing the VPN connection.
 */
class StrongVpnService : VpnService() {

    companion object {
        const val TAG = "StrongVpnService"
        const val ACTION_CONNECT = "com.strongvpn.client.CONNECT"
        const val ACTION_SWITCH = "com.strongvpn.client.SWITCH"
        const val ACTION_DISCONNECT = "com.strongvpn.client.DISCONNECT"
        private const val NOTIF_CHANNEL_ID = "strongvpn_service_channel"
        private const val NOTIF_ID = 1001

        @Volatile var running: Boolean = false
        @Volatile var sinceMs: Long = 0L
        @Volatile var lastError: String = ""
        @Volatile var wasRevoked: Boolean = false
        @Volatile var manualDisconnect: Boolean = false
        @Volatile private var tunPfd: ParcelFileDescriptor? = null
        @Volatile var activeService: StrongVpnService? = null
        @Volatile private var lastConfig: String? = null
        @Volatile private var lastDisallowed: List<String> = emptyList()
        @Volatile private var lastAllowed: List<String> = emptyList()
        @Volatile private var lastSplitMode: String = "bypass"
        @Volatile private var networkLost: Boolean = false

        fun protectSocket(socket: java.net.Socket): Boolean {
            return try {
                activeService?.protect(socket) ?: false
            } catch (_: Throwable) {
                false
            }
        }

        fun protectSocket(fd: Int): Boolean {
            return try {
                activeService?.protect(fd) ?: false
            } catch (_: Throwable) {
                false
            }
        }

        fun resetErrorState() {
            lastError = ""
            wasRevoked = false
        }

        fun statusMap(): Map<String, Any> {
            val uid = Process.myUid()
            val tx = TrafficStats.getUidTxBytes(uid).coerceAtLeast(0).toLong()
            val rx = TrafficStats.getUidRxBytes(uid).coerceAtLeast(0).toLong()
            val map = HashMap<String, Any>()
            map["running"] = running
            map["sinceMs"] = sinceMs
            map["error"] = lastError
            map["revoked"] = wasRevoked
            map["manualDisconnect"] = manualDisconnect
            map["tx"] = tx
            map["rx"] = rx
            return map
        }
    }

    // Single-thread sequential executor to guarantee atomic connect, switch, and disconnect
    // preventing native race conditions, closed FD panics, and multiple threads fighting over TUN
    private val vpnExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var networkReconnectHandler: Handler? = null

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                NOTIF_CHANNEL_ID,
                "Strong VPN",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "سرویس فعال اتصال Strong VPN"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            manager?.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(contentText: String = "اتصال امن برقرار است"): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName) ?: Intent(this, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_UPDATE_CURRENT
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, NOTIF_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle("Strong VPN")
            .setContentText(contentText)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()
    }

    private fun startForegroundCompat(contentText: String = "اتصال امن برقرار است") {
        createNotificationChannel()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(NOTIF_ID, buildNotification(contentText),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
            } else {
                startForeground(NOTIF_ID, buildNotification(contentText))
            }
        } catch (e: Exception) {
            Log.e(TAG, "startForeground failed: ${e.message}")
        }
    }

    private fun updateNotification(contentText: String) {
        try {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            manager?.notify(NOTIF_ID, buildNotification(contentText))
        } catch (_: Exception) {}
    }

    private fun stopForegroundCompat() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {}
    }

    override fun onCreate() {
        super.onCreate()
        activeService = this
        try {
            Xraymobile.registerSocketProtector(object : com.strongvpn.xraycore.xraymobile.SocketProtector {
                override fun protect(fd: Long): Boolean {
                    return protectSocket(fd.toInt())
                }
            })
        } catch (_: Exception) {}
        registerNetworkCallback()
    }

    /** Detects WiFi <-> mobile switches and re-establishes the tunnel in-place. */
    private fun registerNetworkCallback() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
            networkCallback = object : ConnectivityManager.NetworkCallback() {
                override fun onLost(network: Network) {
                    networkLost = true
                }
                override fun onAvailable(network: Network) {
                    if (!networkLost || !running || manualDisconnect) return
                    networkLost = false
                    val cfg = lastConfig ?: return
                    // Debounce: only re-establish once the network has been stable for 3s.
                    // Transient cell-tower/WiFi handoffs must NOT tear down and rebuild the TUN
                    // (that is the "blinking VPN icon" flap).
                    val h = networkReconnectHandler ?: Handler(Looper.getMainLooper()).also { networkReconnectHandler = it }
                    h.removeCallbacksAndMessages(null)
                    h.postDelayed({
                        if (running && !manualDisconnect && !networkLost) {
                            Log.i(TAG, "Network stable — re-establishing tunnel in-place")
                            vpnExecutor.execute {
                                try {
                                    doSwitch(cfg, lastDisallowed, lastAllowed, lastSplitMode)
                                } catch (t: Throwable) {
                                    Log.e(TAG, "network-change re-establish failed", t)
                                }
                            }
                        }
                    }, 3000)
                }
            }
            cm.registerDefaultNetworkCallback(networkCallback!!)
        } catch (_: Exception) {}
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        activeService = this
        if (intent == null || intent.action == null) {
            // System restarted the service (START_STICKY) — resume the last connection
            val cfg = lastConfig
            if (cfg != null && !manualDisconnect) {
                startForegroundCompat("بازگردانی اتصال...")
                vpnExecutor.execute {
                    try {
                        doConnect(cfg, lastDisallowed, lastAllowed, lastSplitMode)
                    } catch (t: Throwable) {
                        Log.e(TAG, "restart reconnect failed", t)
                        lastError = t.message ?: "خطا در بازگردانی اتصال"
                        running = false
                        stopForegroundCompat()
                        stopSelf()
                    }
                }
                return START_NOT_STICKY
            }
            stopSelf()
            return START_NOT_STICKY
        }
        when (intent.action) {
            ACTION_CONNECT -> {
                val config = intent.getStringExtra("config") ?: ""
                val disallowed = intent.getStringArrayListExtra("disallowedPackages") ?: arrayListOf()
                val allowed = intent.getStringArrayListExtra("allowedPackages") ?: arrayListOf()
                val splitMode = intent.getStringExtra("splitTunnelMode") ?: "bypass"
                manualDisconnect = false
                resetErrorState()
                startForegroundCompat("در حال برقراری اتصال...")
                vpnExecutor.execute {
                    try {
                        doConnect(config, disallowed, allowed, splitMode)
                    } catch (t: Throwable) {
                        Log.e(TAG, "connect failed", t)
                        lastError = t.message ?: "خطا در برقراری اتصال"
                        running = false
                        stopForegroundCompat()
                        stopSelf()
                        StrongVpnTileService.requestUpdate(this@StrongVpnService)
                    }
                }
            }
            ACTION_SWITCH -> {
                val config = intent.getStringExtra("config") ?: ""
                val disallowed = intent.getStringArrayListExtra("disallowedPackages") ?: arrayListOf()
                val allowed = intent.getStringArrayListExtra("allowedPackages") ?: arrayListOf()
                val splitMode = intent.getStringExtra("splitTunnelMode") ?: "bypass"
                manualDisconnect = false
                resetErrorState()
                // Seamless In-Place switch: NEVER kill foreground service or call stopSelf!
                startForegroundCompat("در حال سوییچ به سرور جدید...")
                vpnExecutor.execute {
                    try {
                        doSwitch(config, disallowed, allowed, splitMode)
                    } catch (t: Throwable) {
                        Log.e(TAG, "switch failed", t)
                        lastError = t.message ?: "خطا در سوییچ سرور"
                        running = false
                        updateNotification("خطا در برقراری اتصال")
                        StrongVpnTileService.requestUpdate(this@StrongVpnService)
                    }
                }
            }
            ACTION_DISCONNECT -> {
                manualDisconnect = true
                resetErrorState()
                vpnExecutor.execute {
                    doDisconnect()
                    stopForegroundCompat()
                    stopSelf()
                }
            }
        }
        // VpnService must never ask the OS to resurrect it with a null intent:
        // a restarted VPN service has no config/tun and only leaves stale state.
        return START_NOT_STICKY
    }


    /**
     * Calls a native gomobile entry point with a hard timeout. A blocked native
     * call (dead TUN read, revoked interface) must never freeze the connect flow —
     * that used to leave the app needing a full restart before it could reconnect.
     * Returns -1 when the native call did not answer in time.
     */
    private fun nativeWithTimeout(timeoutMs: Long, block: () -> Int): Int {
        val exec = Executors.newSingleThreadExecutor()
        return try {
            val fut = exec.submit(Callable { block() })
            try {
                fut.get(timeoutMs, TimeUnit.MILLISECONDS)
            } catch (te: TimeoutException) {
                try { fut.cancel(true) } catch (_: Throwable) {}
                Log.w(TAG, "native call timed out after ${timeoutMs}ms")
                -1
            } catch (t: Throwable) {
                Log.w(TAG, "native call failed: ${t.message}")
                -1
            }
        } catch (t: Throwable) {
            -1
        } finally {
            try { exec.shutdownNow() } catch (_: Throwable) {}
        }
    }

    /** Starts Xray-core with a bounded wait; -1 means "no answer". */
    private fun startCoreTimed(config: String, fd: Int): Int =
        nativeWithTimeout(7000) { Xraymobile.start(config, fd) }

    /** Force-clears any running / half-dead core. Never blocks longer than ~3s. */
    private fun hardResetCore() {
        try {
            Xraymobile.hardReset()
        } catch (_: Throwable) {}
    }

    private fun establishTun(disallowed: List<String>, allowed: List<String> = emptyList(), splitMode: String = "bypass"): ParcelFileDescriptor? {
        val builder = Builder()
            .setSession("Strong VPN")
            .setMtu(1360)
            .addAddress("172.19.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("1.1.1.1")
            .addDnsServer("8.8.8.8")

        var addedAppsCount = 0
        if (splitMode == "only_selected" && allowed.isNotEmpty()) {
            for (pkg in allowed) {
                if (pkg == packageName) continue
                try {
                    builder.addAllowedApplication(pkg)
                    addedAppsCount++
                } catch (e: Exception) {
                    Log.w(TAG, "addAllowedApplication skipped $pkg: ${e.message}")
                }
            }
        } else {
            builder.addDisallowedApplication(packageName)
            for (pkg in disallowed) {
                try {
                    builder.addDisallowedApplication(pkg)
                    addedAppsCount++
                } catch (e: Exception) {
                    Log.w(TAG, "addDisallowedApplication skipped $pkg: ${e.message}")
                }
            }
        }

        try {
            builder.addAddress("fdfe:dcba:9876::1", 126)
            builder.addRoute("::", 0)
            builder.addDnsServer("2606:4700:4700::1111")
        } catch (e: Exception) {
            Log.w(TAG, "IPv6 address/route setup failed, continuing with IPv4: ${e.message}")
        }

        var pfd: ParcelFileDescriptor? = null
        for (attempt in 1..4) {
            try {
                pfd = builder.establish()
                if (pfd != null) {
                    Log.i(TAG, "Primary dual-stack TUN established on attempt $attempt")
                    break
                }
            } catch (e: Exception) {
                Log.w(TAG, "Primary builder.establish() attempt $attempt threw: ${e.message}")
            }
            if (attempt < 4) {
                try {
                    Thread.sleep(150)
                } catch (_: InterruptedException) {}
            }
        }

        if (pfd == null) {
            Log.w(TAG, "Primary TUN returned null; attempting clean IPv4-only fallback...")
            for (attempt in 1..3) {
                try {
                    val ipv4Builder = Builder()
                        .setSession("Strong VPN")
                        .setMtu(1360)
                        .addAddress("172.19.0.1", 30)
                        .addRoute("0.0.0.0", 0)
                        .addDnsServer("1.1.1.1")
                        .addDnsServer("8.8.8.8")

                    if (splitMode == "only_selected" && allowed.isNotEmpty()) {
                        for (pkg in allowed) {
                            if (pkg == packageName) continue
                            try {
                                ipv4Builder.addAllowedApplication(pkg)
                            } catch (_: Exception) {}
                        }
                    } else {
                        ipv4Builder.addDisallowedApplication(packageName)
                        for (pkg in disallowed) {
                            try {
                                ipv4Builder.addDisallowedApplication(pkg)
                            } catch (_: Exception) {}
                        }
                    }
                    pfd = ipv4Builder.establish()
                    if (pfd != null) {
                        Log.i(TAG, "IPv4 fallback TUN established on attempt $attempt")
                        break
                    }
                } catch (e2: Exception) {
                    Log.e(TAG, "IPv4 fallback attempt $attempt threw: ${e2.message}")
                }
                if (attempt < 3) {
                    try {
                        Thread.sleep(150)
                    } catch (_: InterruptedException) {}
                }
            }
        }
        return pfd
    }

    private fun doConnect(config: String, disallowed: List<String>, allowed: List<String> = emptyList(), splitMode: String = "bypass") {
        lastConfig = config
        lastDisallowed = disallowed
        lastAllowed = allowed
        lastSplitMode = splitMode
        networkLost = false
        // After a system revoke (another VPN took the tunnel) the old core may be
        // half-dead: force-clear it so this attempt always starts from a clean slate.
        nativeHardReset()
        closeTun()

        try {
            Thread.sleep(100)
        } catch (_: InterruptedException) {}

        val pfd = establishTun(disallowed, allowed, splitMode)
        if (pfd == null) {
            lastError = "امکان برقراری تونل VPN در این دستگاه وجود ندارد (خطای هسته سیستم‌عامل)"
            running = false
            stopForegroundCompat()
            stopSelf()
            StrongVpnTileService.requestUpdate(this@StrongVpnService)
            return
        }
        tunPfd = pfd

        val started = startCoreTimed(config, pfd.fd)
        if (started == 1) {
            running = true
            sinceMs = System.currentTimeMillis()
            lastError = ""
            wasRevoked = false
            Log.i(TAG, "xray started with tun fd")
            updateNotification("اتصال امن برقرار است")
            StrongVpnTileService.requestUpdate(this@StrongVpnService)
        } else {
            val err = if (started == -1) "هستهٔ تونل پاسخ نداد" else Xraymobile.lastError()
            lastError = if (err.isNullOrEmpty()) "خطای ناشناخته هسته Xray" else err
            running = false
            closeTun()
            hardResetCore()
            stopForegroundCompat()
            stopSelf()
            Log.e(TAG, "xray start failed: $lastError")
            StrongVpnTileService.requestUpdate(this@StrongVpnService)
        }
    }

    private fun doSwitch(config: String, disallowed: List<String>, allowed: List<String> = emptyList(), splitMode: String = "bypass") {
        lastConfig = config
        lastDisallowed = disallowed
        lastAllowed = allowed
        lastSplitMode = splitMode
        networkLost = false
        Log.i(TAG, "doSwitch: In-place switching without killing Foreground Service")
        // 1. Cleanly stop old Xray instance first (bounded, cannot hang)
        nativeHardReset()
        closeTun()

        try {
            Thread.sleep(80)
        } catch (_: InterruptedException) {}

        // 2. Establish new TUN interface seamlessly
        val pfd = establishTun(disallowed, allowed, splitMode)
        if (pfd == null) {
            lastError = "امکان برقراری مجدد تونل VPN در این دستگاه وجود ندارد"
            running = false
            updateNotification("خطا در برقراری اتصال")
            StrongVpnTileService.requestUpdate(this@StrongVpnService)
            return
        }
        tunPfd = pfd

        // 3. Start Xray-core with new config (bounded wait)
        val newStarted = startCoreTimed(config, pfd.fd)
        if (newStarted == 1) {
            running = true
            sinceMs = System.currentTimeMillis()
            lastError = ""
            wasRevoked = false
            Log.i(TAG, "doSwitch: Xray in-place switch successful")
            updateNotification("اتصال امن برقرار است")
            StrongVpnTileService.requestUpdate(this@StrongVpnService)
        } else {
            val err = if (newStarted == -1) "هستهٔ تونل پاسخ نداد" else Xraymobile.lastError()
            lastError = if (err.isNullOrEmpty()) "خطای ناشناخته هسته Xray" else err
            running = false
            closeTun()
            hardResetCore()
            updateNotification("خطا در اتصال به سرور جدید")
            Log.e(TAG, "doSwitch failed: $lastError")
            StrongVpnTileService.requestUpdate(this@StrongVpnService)
        }
    }

    private fun doDisconnect() {
        stopCore()
        closeTun()
        running = false
        if (activeService == this) {
            activeService = null
        }
        stopForegroundCompat()
        StrongVpnTileService.requestUpdate(this)
    }

    /** Bounded hard reset of the native core (never blocks more than ~3s). */
    private fun nativeHardReset() {
        try {
            Xraymobile.hardReset()
        } catch (t: Throwable) {
            Log.w(TAG, "hardReset failed: ${t.message}")
            stopCore()
        }
    }

    private fun stopCore() {
        try {
            Xraymobile.stop()
        } catch (t: Throwable) {
            Log.e(TAG, "stop failed", t)
        }
    }

    private fun closeTun() {
        try {
            tunPfd?.close()
        } catch (_: Throwable) {
        }
        tunPfd = null
    }

    override fun onRevoke() {
        Log.i(TAG, "VPN service revoked by system or other app")
        wasRevoked = true
        manualDisconnect = true
        running = false
        // Drop the dead TUN + core immediately so the NEXT connect does not inherit
        // a half-dead netstack (that is what used to require an app restart).
        closeTun()
        vpnExecutor.execute {
            hardResetCore()
            doDisconnect()
            stopSelf()
        }
    }

    override fun onDestroy() {
        try {
            networkReconnectHandler?.removeCallbacksAndMessages(null)
            networkReconnectHandler = null
        } catch (_: Throwable) {}
        try {
            networkCallback?.let { cb ->
                try {
                    (getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager)?.unregisterNetworkCallback(cb)
                } catch (_: Throwable) {}
            }
            networkCallback = null
        } catch (_: Throwable) {}
        // Never run native teardown on the main thread and never interrupt an
        // in-flight connect (shutdownNow used to cut it mid-establish).
        try {
            Thread {
                try { Xraymobile.hardReset() } catch (_: Throwable) {}
                try { tunPfd?.close() } catch (_: Throwable) {}
                tunPfd = null
                running = false
                try { StrongVpnTileService.requestUpdate(this@StrongVpnService) } catch (_: Throwable) {}
            }.start()
        } catch (_: Throwable) {}
        if (activeService == this) activeService = null
        try {
            vpnExecutor.shutdown()
        } catch (_: Throwable) {}
        super.onDestroy()
    }
}
