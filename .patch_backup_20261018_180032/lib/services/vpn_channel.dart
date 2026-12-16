import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'app_settings.dart';
import 'dart:io' show Platform, Process;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'windows_vpn_service.dart';

class VpnStatus {
  final bool running;
  final int sinceMs;
  final String error;
  final bool revoked;
  final int tx;
  final int rx;

  VpnStatus({
    required this.running,
    required this.sinceMs,
    required this.error,
    this.revoked = false,
    required this.tx,
    required this.rx,
  });
}

/// Unified cross-platform VPN controller:
/// - Android: StrongVpnService via MethodChannel with in-process Xray-core
/// - Windows: WindowsVpnService managing native xray.exe + Windows System Proxy
class VpnChannel {
  static const MethodChannel _ch = MethodChannel('strongvpn/vpn');

  /// Ask the user for VPN consent. Returns true when granted.
  static Future<bool> prepare() async {
    if (Platform.isWindows) {
      return await WindowsVpnService.prepare();
    }
    try {
      return await _ch.invokeMethod<bool>('prepare') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Establish the tunnel and start Xray-core with the given config JSON.
  /// Accepts optional disallowedPackages for Split Tunneling bypass.
  static Future<void> start(
    String configJson, {
    List<String>? disallowedPackages,
    List<String>? allowedPackages,
    String? splitTunnelMode,
  }) async {
    if (Platform.isWindows) {
      await WindowsVpnService.start(configJson);
      return;
    }
    final splitParams = AppSettings.instance.getSplitTunnelParameters();
    final mode = splitTunnelMode ?? (splitParams['splitTunnelMode'] as String);
    final isOnlySelected = mode == 'only_selected';
    final disallowed = disallowedPackages ?? (splitParams['disallowedPackages'] as List<String>);
    final allowed = allowedPackages ?? (splitParams['allowedPackages'] as List<String>);

    // Cache split tunnel settings for quick settings tile connection
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cached_split_mode', mode);
      await prefs.setString('cached_disallowed_packages', jsonEncode(isOnlySelected ? <String>[] : disallowed));
      await prefs.setString('cached_allowed_packages', jsonEncode(isOnlySelected ? allowed : <String>[]));
    } catch (_) {}

    await _ch.invokeMethod('start', {
      'config': configJson,
      'disallowedPackages': isOnlySelected ? <String>[] : disallowed,
      'allowedPackages': isOnlySelected ? allowed : <String>[],
      'splitTunnelMode': mode,
    });
  }

  /// Stop the tunnel and the core.
  static Future<void> stop() async {
    if (Platform.isWindows) {
      await WindowsVpnService.stop();
      return;
    }
    await _ch.invokeMethod('stop');
  }

  /// Fetch list of installed apps on the Android device for Split Tunneling
  static Future<List<Map<String, dynamic>>> getInstalledApps() async {
    if (Platform.isWindows) {
      return [];
    }
    try {
      final list = await _ch.invokeListMethod<dynamic>('getInstalledApps');
      if (list == null) return [];
      return list.map((item) {
        if (item is Map) {
          return item.map((k, v) => MapEntry(k.toString(), v));
        }
        return <String, dynamic>{};
      }).where((m) => m.isNotEmpty).toList();
    } catch (e) {
      debugPrint('getInstalledApps error: $e');
      return [];
    }
  }

  /// Real direct TCP Ping bypassing active VPN via VpnService.protect()
  static Future<int> tcpPing(String host, int port, {int timeoutMs = 1800}) async {
    if (Platform.isWindows) {
      return -1;
    }
    try {
      final res = await _ch.invokeMethod<int>("tcpPing", {
        "host": host,
        "port": port,
        "timeout": timeoutMs,
      });
      return res ?? -1;
    } catch (_) {
      return -1;
    }
  }

  /// Batch direct TCP Ping bypassing active VPN via VpnService.protect()
  static Future<Map<String, int>> batchTcpPing(List<Map<String, dynamic>> targets, {int timeoutMs = 1800}) async {
    if (Platform.isWindows) {
      return {};
    }
    try {
      final map = await _ch.invokeMapMethod<String, dynamic>("batchTcpPing", {
        "targets": targets,
        "timeout": timeoutMs,
      });
      if (map == null) return {};
      return map.map((k, v) => MapEntry(k, (v as num?)?.toInt() ?? -1));
    } catch (_) {
      return {};
    }
  }



  static Future<bool> openUrl(String url) async {
    if (Platform.isWindows) {
      try {
        await Process.run('cmd', ['/c', 'start', '', url]);
        return true;
      } catch (_) {
        return false;
      }
    }
    try {
      return await _ch.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Check if the app is exempt from Android battery optimizations (Unrestricted)
  static Future<bool> isIgnoringBatteryOptimizations() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _ch.invokeMethod<bool>('isIgnoringBatteryOptimizations') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Request the system dialog to set app battery to Unrestricted
  static Future<bool> requestIgnoreBatteryOptimizations() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _ch.invokeMethod<bool>('requestIgnoreBatteryOptimizations') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Open application details settings (Battery / Permissions)
  static Future<bool> openBatterySettings() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _ch.invokeMethod<bool>('openBatterySettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<VpnStatus> status() async {
    if (Platform.isWindows) {
      return await WindowsVpnService.status();
    }
    try {
      final map = await _ch.invokeMapMethod<String, dynamic>('status');
      if (map == null) return _empty();
      return VpnStatus(
        running: map['running'] == true,
        sinceMs: (map['sinceMs'] as num?)?.toInt() ?? 0,
        error: (map['error'] as String?) ?? '',
        revoked: map['revoked'] == true,
        tx: (map['tx'] as num?)?.toInt() ?? 0,
        rx: (map['rx'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      debugPrint('vpn status error: $e');
      return _empty();
    }
  }

  static VpnStatus _empty() => VpnStatus(
        running: false,
        sinceMs: 0,
        error: '',
        revoked: false,
        tx: 0,
        rx: 0,
      );
}
