package com.strongvpn.client.strongvpn_app

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.annotation.RequiresApi

@RequiresApi(Build.VERSION_CODES.N)
class StrongVpnTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        updateTileState()
    }

    override fun onClick() {
        super.onClick()
        if (StrongVpnService.running) {
            val intent = Intent(this, StrongVpnService::class.java).apply {
                action = StrongVpnService.ACTION_DISCONNECT
            }
            try {
                startService(intent)
            } catch (_: Exception) {}
        } else {
            val prepareIntent = VpnService.prepare(this)
            if (prepareIntent != null) {
                val appIntent = Intent(this, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                }
                startActivityAndCollapse(appIntent)
                return
            }

            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val lastConfig = prefs.getString("flutter.last_vpn_config_json", "") ?: ""

            if (lastConfig.isNotEmpty()) {
                val splitMode = prefs.getString("flutter.cached_split_mode", "bypass") ?: "bypass"
                val disallowedList = ArrayList<String>()
                val allowedList = ArrayList<String>()

                val rawDisallowed = prefs.getString("flutter.cached_disallowed_packages", "") ?: ""
                if (rawDisallowed.startsWith("[")) {
                    try {
                        val arr = org.json.JSONArray(rawDisallowed)
                        for (i in 0 until arr.length()) {
                            disallowedList.add(arr.getString(i))
                        }
                    } catch (_: Exception) {}
                }

                val rawAllowed = prefs.getString("flutter.cached_allowed_packages", "") ?: ""
                if (rawAllowed.startsWith("[")) {
                    try {
                        val arr = org.json.JSONArray(rawAllowed)
                        for (i in 0 until arr.length()) {
                            allowedList.add(arr.getString(i))
                        }
                    } catch (_: Exception) {}
                }

                val intent = Intent(this, StrongVpnService::class.java).apply {
                    action = StrongVpnService.ACTION_CONNECT
                    putExtra("config", lastConfig)
                    putExtra("splitTunnelMode", splitMode)
                    putStringArrayListExtra("disallowedPackages", disallowedList)
                    putStringArrayListExtra("allowedPackages", allowedList)
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                } catch (e: Exception) {
                    val appIntent = Intent(this, MainActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    startActivityAndCollapse(appIntent)
                    return
                }
            } else {
                val appIntent = Intent(this, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK
                }
                startActivityAndCollapse(appIntent)
                return
            }
        }
        updateTileState()
    }

    private fun updateTileState() {
        val tile = qsTile ?: return
        if (StrongVpnService.running) {
            tile.state = Tile.STATE_ACTIVE
            tile.label = "Strong VPN"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                tile.subtitle = "متصل"
            }
        } else {
            tile.state = Tile.STATE_INACTIVE
            tile.label = "Strong VPN"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                tile.subtitle = "قطع اتصال"
            }
        }
        tile.updateTile()
    }

    companion object {
        fun requestUpdate(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                try {
                    requestListeningState(
                        context,
                        ComponentName(context, StrongVpnTileService::class.java)
                    )
                } catch (_: Exception) {}
            }
        }
    }
}
