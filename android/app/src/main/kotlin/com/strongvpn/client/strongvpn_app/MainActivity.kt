package com.strongvpn.client.strongvpn_app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.strongvpn.xraycore.xraymobile.Xraymobile
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {

    private val channelName = "strongvpn/vpn"
    private val requestVpnPrepare = 4311

    private fun resolveDirectAddress(host: String): InetAddress? {
        try {
            if (host.matches(Regex("^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+$"))) {
                return InetAddress.getByName(host)
            }
        } catch (_: Exception) {}

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                val networks = cm?.allNetworks ?: emptyArray()
                for (net in networks) {
                    val caps = cm?.getNetworkCapabilities(net) ?: continue
                    if (caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                        !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) {
                        val addrs = net.getAllByName(host)
                        for (addr in addrs) {
                            val ip = addr.hostAddress ?: ""
                            if (!ip.startsWith("198.18.") && !ip.startsWith("198.19.") && !addr.isLoopbackAddress) {
                                return addr
                            }
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        try {
            val addrs = InetAddress.getAllByName(host)
            for (addr in addrs) {
                val ip = addr.hostAddress ?: ""
                if (!ip.startsWith("198.18.") && !ip.startsWith("198.19.") && !addr.isLoopbackAddress) {
                    return addr
                }
            }
        } catch (_: Exception) {}

        return null
    }

    private var prepareResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        try {
            Xraymobile.registerSocketProtector(object : com.strongvpn.xraycore.xraymobile.SocketProtector {
                override fun protect(fd: Long): Boolean {
                    return StrongVpnService.protectSocket(fd.toInt())
                }
            })
        } catch (e: Exception) {
            android.util.Log.w("MainActivity", "Failed to register socket protector: " + e.message)
        }

        // کانال ویجت صفحهٔ اصلی: دریافت وضعیت از Dart → SharedPreferences → رندر ویجت
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "strongvpn/widget")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        try {
                            val map = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                            val prefs = getSharedPreferences(StrongVpnWidget.PREFS, Context.MODE_PRIVATE)
                            val editor = prefs.edit()
                            for ((k, v) in map) {
                                if (k is String) editor.putString(k, v?.toString() ?: "")
                            }
                            editor.putLong("updated_at", System.currentTimeMillis())
                            editor.commit()
                            StrongVpnWidget.updateAll(applicationContext)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDeviceInfo" -> {
                        try {
                            val map = HashMap<String, String>()
                            val manufacturer = Build.MANUFACTURER?.replaceFirstChar { it.uppercase() } ?: ""
                            val model = Build.MODEL ?: ""
                            val fullModel = if (model.startsWith(manufacturer, ignoreCase = true)) model else "$manufacturer $model"
                            map["model"] = fullModel.trim()
                            map["os"] = "Android"
                            map["osVersion"] = Build.VERSION.RELEASE ?: ""
                            map["abi"] = Build.SUPPORTED_ABIS?.firstOrNull() ?: (Build.CPU_ABI ?: "")
                            val androidId = Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: ""
                            map["hwid"] = androidId
                            result.success(map)
                        } catch (e: Exception) {
                            result.success(emptyMap<String, String>())
                        }
                    }
                    "prepare" -> {
                        try {
                            val intent = VpnService.prepare(this)
                            if (intent == null) {
                                result.success(true)
                            } else {
                                prepareResult?.let {
                                    try { it.success(false) } catch (_: Exception) {}
                                }
                                prepareResult = result
                                startActivityForResult(intent, requestVpnPrepare)
                            }
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "start" -> {
                        StrongVpnService.manualDisconnect = false
                        StrongVpnService.resetErrorState()
                        val config = call.argument<String>("config") ?: ""
                        val disallowed = call.argument<List<String>>("disallowedPackages") ?: emptyList()
                        val allowed = call.argument<List<String>>("allowedPackages") ?: emptyList()
                        val splitMode = call.argument<String>("splitTunnelMode") ?: "bypass"
                        val intent = Intent(this, StrongVpnService::class.java).apply {
                            action = StrongVpnService.ACTION_CONNECT
                            putExtra("config", config)
                            putStringArrayListExtra("disallowedPackages", ArrayList(disallowed))
                            putStringArrayListExtra("allowedPackages", ArrayList(allowed))
                            putExtra("splitTunnelMode", splitMode)
                        }
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "switchServer" -> {
                        StrongVpnService.manualDisconnect = false
                        StrongVpnService.resetErrorState()
                        val config = call.argument<String>("config") ?: ""
                        val disallowed = call.argument<List<String>>("disallowedPackages") ?: emptyList()
                        val allowed = call.argument<List<String>>("allowedPackages") ?: emptyList()
                        val splitMode = call.argument<String>("splitTunnelMode") ?: "bypass"
                        val intent = Intent(this, StrongVpnService::class.java).apply {
                            action = StrongVpnService.ACTION_SWITCH
                            putExtra("config", config)
                            putStringArrayListExtra("disallowedPackages", ArrayList(disallowed))
                            putStringArrayListExtra("allowedPackages", ArrayList(allowed))
                            putExtra("splitTunnelMode", splitMode)
                        }
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "stop" -> {
                        StrongVpnService.manualDisconnect = true
                        StrongVpnService.resetErrorState()
                        val intent = Intent(this, StrongVpnService::class.java).apply {
                            action = StrongVpnService.ACTION_DISCONNECT
                        }
                        try {
                            startService(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                            result.success(pm.isIgnoringBatteryOptimizations(packageName))
                        } else {
                            result.success(true)
                        }
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            try {
                                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                    data = Uri.parse("package:$packageName")
                                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                try {
                                    val fallback = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).apply {
                                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                                    }
                                    startActivity(fallback)
                                    result.success(true)
                                } catch (e2: Exception) {
                                    result.success(false)
                                }
                            }
                        } else {
                            result.success(true)
                        }
                    }
                    "openBatterySettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.parse("package:$packageName")
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "getInstalledApps" -> {
                        Thread {
                            try {
                                val pm = packageManager
                                val appList = ArrayList<Map<String, Any>>()
                                val seenPackages = HashSet<String>()

                                // 1. First, query all launchable apps
                                try {
                                    val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
                                        addCategory(Intent.CATEGORY_LAUNCHER)
                                    }
                                    val resolveList = pm.queryIntentActivities(mainIntent, 0)
                                    for (ri in resolveList) {
                                        val pkg = ri.activityInfo.packageName
                                        if (pkg == packageName || seenPackages.contains(pkg)) continue
                                        seenPackages.add(pkg)
                                        val appName = try {
                                            ri.loadLabel(pm).toString()
                                        } catch (_: Exception) { pkg }
                                        val isSystem = (ri.activityInfo.applicationInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0 &&
                                                (ri.activityInfo.applicationInfo.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) == 0
                                        val item = HashMap<String, Any>()
                                        item["packageName"] = pkg
                                        item["appName"] = if (appName.isNotBlank()) appName else pkg
                                        item["isSystem"] = isSystem
                                        appList.add(item)
                                    }
                                } catch (_: Exception) {}

                                appList.sortWith(Comparator { a, b ->
                                    val sysA = a["isSystem"] as? Boolean ?: false
                                    val sysB = b["isSystem"] as? Boolean ?: false
                                    if (sysA != sysB) {
                                        if (!sysA) -1 else 1
                                    } else {
                                        val nameA = (a["appName"] as? String ?: "").lowercase()
                                        val nameB = (b["appName"] as? String ?: "").lowercase()
                                        nameA.compareTo(nameB)
                                    }
                                })

                                runOnUiThread {
                                    try {
                                        result.success(appList)
                                    } catch (_: Exception) {}
                                }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    try {
                                        result.error("ERR", e.message, null)
                                    } catch (_: Exception) {}
                                }
                            }
                        }.start()
                    }
                    "tcpPing" -> {
                        val host = call.argument<String>("host") ?: ""
                        val port = call.argument<Int>("port") ?: 0
                        val timeout = call.argument<Int>("timeout") ?: 1800
                        Thread {
                            val start = System.currentTimeMillis()
                            var socket: Socket? = null
                            try {
                                val address = resolveDirectAddress(host) ?: InetAddress.getByName(host)
                                socket = Socket()
                                // Protect socket from VPN routing so packets bypass the active tunnel entirely
                                StrongVpnService.protectSocket(socket)
                                socket.connect(InetSocketAddress(address, port), timeout)
                                val elapsed = System.currentTimeMillis() - start
                                runOnUiThread {
                                    try {
                                        result.success(elapsed.toInt())
                                    } catch (_: Exception) {}
                                }
                            } catch (_: Exception) {
                                runOnUiThread {
                                    try {
                                        result.success(-1)
                                    } catch (_: Exception) {}
                                }
                            } finally {
                                try {
                                    socket?.close()
                                } catch (_: Exception) {}
                            }
                        }.start()
                    }
                    "batchTcpPing" -> {
                        val targets = call.argument<List<Map<String, Any>>>("targets") ?: emptyList()
                        val timeout = call.argument<Int>("timeout") ?: 2500
                        Thread {
                            val resultMap = ConcurrentHashMap<String, Int>()
                            val pool = Executors.newFixedThreadPool(24)
                            val latch = CountDownLatch(targets.size)

                            for (item in targets) {
                                val key = item["key"] as? String ?: ""
                                val host = item["host"] as? String ?: ""
                                val port = (item["port"] as? Number)?.toInt() ?: 0

                                pool.execute {
                                    if (key.isNotEmpty() && host.isNotEmpty() && port > 0) {
                                        val start = System.currentTimeMillis()
                                        var socket: Socket? = null
                                        try {
                                            val address = resolveDirectAddress(host) ?: InetAddress.getByName(host)
                                            socket = Socket()
                                            StrongVpnService.protectSocket(socket)
                                            socket.connect(InetSocketAddress(address, port), timeout)
                                            val elapsed = System.currentTimeMillis() - start
                                            resultMap[key] = elapsed.toInt()
                                        } catch (_: Exception) {
                                            resultMap[key] = -1
                                        } finally {
                                            try { socket?.close() } catch (_: Exception) {}
                                        }
                                    } else if (key.isNotEmpty()) {
                                        resultMap[key] = -1
                                    }
                                    latch.countDown()
                                }
                            }

                            try {
                                latch.await((timeout + 1200).toLong(), TimeUnit.MILLISECONDS)
                            } catch (_: Exception) {}
                            pool.shutdown()

                            for (item in targets) {
                                val key = item["key"] as? String ?: ""
                                if (key.isNotEmpty() && !resultMap.containsKey(key)) {
                                    resultMap[key] = -1
                                }
                            }

                            val finalMap = HashMap<String, Int>(resultMap)
                            runOnUiThread {
                                try {
                                    result.success(finalMap)
                                } catch (_: Exception) {}
                            }
                        }.start()
                    }
                    "measureRealPing" -> {
                        val config = call.argument<String>("config") ?: ""
                        val url = call.argument<String>("url") ?: "https://www.gstatic.com/generate_204"
                        val timeout = (call.argument<Int>("timeout") ?: 7000).toLong()
                        Thread {
                            try {
                                val delay = Xraymobile.measureOutboundDelay(config, url, timeout)
                                runOnUiThread {
                                    result.success(delay.toInt())
                                }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.success(-1)
                                }
                            }
                        }.start()
                    }
                    "batchRealPing" -> {
                        val targets = call.argument<List<Map<String, Any>>>("targets") ?: emptyList()
                        val url = call.argument<String>("url") ?: "http://www.gstatic.com/generate_204"
                        val timeout = (call.argument<Int>("timeout") ?: 4500).toLong()
                        Thread {
                            val resultMap = ConcurrentHashMap<String, Int>()
                            val pool = Executors.newFixedThreadPool(8)
                            val latch = CountDownLatch(targets.size)

                            for (item in targets) {
                                val key = item["key"]?.toString() ?: ""
                                val config = item["config"]?.toString() ?: ""
                                pool.execute {
                                    if (key.isNotEmpty() && config.isNotEmpty()) {
                                        try {
                                            val delay = Xraymobile.measureOutboundDelay(config, url, timeout)
                                            resultMap[key] = delay.toInt()
                                        } catch (_: Exception) {
                                            resultMap[key] = -1
                                        }
                                    } else if (key.isNotEmpty()) {
                                        resultMap[key] = -1
                                    }
                                    latch.countDown()
                                }
                            }
                            try {
                                latch.await(timeout + 2000, TimeUnit.MILLISECONDS)
                            } catch (_: Exception) {}
                            pool.shutdown()

                            for (item in targets) {
                                val key = item["key"]?.toString() ?: ""
                                if (key.isNotEmpty() && !resultMap.containsKey(key)) {
                                    resultMap[key] = -1
                                }
                            }

                            val finalMap = HashMap<String, Int>(resultMap)
                            runOnUiThread {
                                try {
                                    result.success(finalMap)
                                } catch (_: Exception) {}
                            }
                        }.start()
                    }

                    "status" -> result.success(StrongVpnService.statusMap())
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        try {
                            val browserIntent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(browserIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "outboundFetch" -> {
                        val config = call.argument<String>("config") ?: ""
                        val url = call.argument<String>("url") ?: ""
                        val timeout = (call.argument<Int>("timeout") ?: 9000).toLong()
                        val maxBytes = (call.argument<Int>("maxBytes") ?: 4096).toLong()
                        Thread {
                            var out = ""
                            try {
                                out = Xraymobile.outboundFetch(config, url, timeout, maxBytes) ?: ""
                            } catch (_: Exception) {
                                out = ""
                            }
                            runOnUiThread { result.success(out) }
                        }.start()
                    }
                    "notify" -> {
                        try {
                            val title = call.argument<String>("title") ?: "Strong VPN Free"
                            val body = call.argument<String>("body") ?: ""
                            val link = call.argument<String>("link") ?: ""
                            val nid = call.argument<Int>("id") ?: 2001
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                            val chId = "freeapp_ads"
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                nm.createNotificationChannel(
                                    android.app.NotificationChannel(
                                        chId, "اطلاعیه‌ها",
                                        android.app.NotificationManager.IMPORTANCE_DEFAULT
                                    )
                                )
                            }
                            val intent: Intent = if (link.isNotBlank()) {
                                Intent(Intent.ACTION_VIEW, Uri.parse(link))
                            } else {
                                packageManager.getLaunchIntentForPackage(packageName) ?: Intent()
                            }
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                            val piFlags = android.app.PendingIntent.FLAG_UPDATE_CURRENT or
                                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) android.app.PendingIntent.FLAG_IMMUTABLE else 0)
                            val pi = android.app.PendingIntent.getActivity(this, nid, intent, piFlags)
                            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                                android.app.Notification.Builder(this, chId)
                            else
                                @Suppress("DEPRECATION") android.app.Notification.Builder(this)
                            val notif = builder
                                .setSmallIcon(android.R.drawable.ic_dialog_info)
                                .setContentTitle(title)
                                .setContentText(body)
                                .setStyle(android.app.Notification.BigTextStyle().bigText(body))
                                .setAutoCancel(true)
                                .setContentIntent(pi)
                                .build()
                            if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission("android.permission.POST_NOTIFICATIONS") !=
                                android.content.pm.PackageManager.PERMISSION_GRANTED
                            ) {
                                requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 1003)
                            }
                            nm.notify(nid, notif)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == requestVpnPrepare) {
            val res = prepareResult
            prepareResult = null
            res?.success(resultCode == Activity.RESULT_OK)
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
