import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'vpn_channel.dart';

/// Windows VPN / Proxy Service using bundled Xray-core executable.
///
/// Features:
/// - Starts and manages the native xray.exe process.
/// - Sets up local HTTP (10809) and SOCKS5 (10808) inbounds.
/// - Configures Windows System Proxy via registry and WinINet API.
/// - Gracefully resets proxy on disconnect or app exit to prevent internet disruption.
class WindowsVpnService {
  static Process? _xrayProcess;
  static int _startTimeMs = 0;
  static bool _isRunning = false;

  static Directory? _activeTempDir;
  static File? _activeConfigFile;

  static void _cleanupTempConfig() {
    try {
      if (_activeConfigFile != null && _activeConfigFile!.existsSync()) {
        _activeConfigFile!.deleteSync();
      }
    } catch (_) {}
    _activeConfigFile = null;

    try {
      if (_activeTempDir != null && _activeTempDir!.existsSync()) {
        _activeTempDir!.deleteSync(recursive: true);
      }
    } catch (_) {}
    _activeTempDir = null;
  }

  /// Cleans up any stale system proxy setting left over from a previous crashed session
  static Future<void> cleanStaleProxyOnStartup() async {
    if (!Platform.isWindows) return;
    try {
      final res = await Process.run('reg', [
        'query',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        '/v',
        'ProxyServer',
      ]);
      final output = res.stdout.toString();
      if (output.contains('127.0.0.1:$httpPort') || output.contains('127.0.0.1:$socksPort')) {
        debugPrint('Detected stale system proxy from prior crash; resetting ProxyEnable to 0');
        await _setSystemProxy(false);
      }
    } catch (_) {}
  }

  static const int httpPort = 10809;
  static const int socksPort = 10808;

  static Future<bool> prepare() async {
    return true; // No special device consent needed on Windows
  }

  static String _getXrayExecutablePath() {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;

      // 1. Next to executable
      final pathSameDir = '$exeDir\\xray.exe';
      if (File(pathSameDir).existsSync()) return pathSameDir;

      // 2. In core subdirectory
      final pathCoreDir = '$exeDir\\core\\xray.exe';
      if (File(pathCoreDir).existsSync()) return pathCoreDir;

      // 3. In data subdirectory
      final pathDataDir = '$exeDir\\data\\flutter_assets\\assets\\core\\xray.exe';
      if (File(pathDataDir).existsSync()) return pathDataDir;
    } catch (_) {}

    return 'xray.exe';
  }

  static Future<void> start(String configJson) async {
    if (_isRunning) {
      await stop();
    }

    try {
      final configMap = jsonDecode(configJson) as Map<String, dynamic>;

      // Ensure Windows-compatible inbounds (HTTP on 10809 + SOCKS on 10808)
      final inbounds = (configMap['inbounds'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      // Remove Android-specific TUN if present
      inbounds.removeWhere((inb) => inb['protocol'] == 'tun');

      // Add HTTP inbound for Windows system proxy
      if (!inbounds.any((inb) => inb['protocol'] == 'http')) {
        inbounds.add({
          'tag': 'http-in',
          'listen': '127.0.0.1',
          'port': httpPort,
          'protocol': 'http',
          'settings': {'timeout': 300},
        });
      }

      // Add SOCKS inbound with per-session password auth
      if (!inbounds.any((inb) => inb['protocol'] == 'socks')) {
        final rand = Random.secure();
        const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
        final user = List.generate(12, (_) => chars[rand.nextInt(chars.length)]).join();
        final pass = List.generate(16, (_) => chars[rand.nextInt(chars.length)]).join();
        inbounds.add({
          'tag': 'socks-in',
          'listen': '127.0.0.1',
          'port': socksPort,
          'protocol': 'socks',
          'settings': {
            'auth': 'password',
            'accounts': [
              {'user': user, 'pass': pass}
            ],
            'udp': true,
          },
        });
      }

      configMap['inbounds'] = inbounds;

      // Write config to temp file
      final tempDir = Directory.systemTemp.createTempSync('strongvpn_');
      final configFile = File('${tempDir.path}\\config.json');
      await configFile.writeAsString(jsonEncode(configMap));

      final xrayPath = _getXrayExecutablePath();
      debugPrint('Starting Xray on Windows: $xrayPath');

      _xrayProcess = await Process.start(
        xrayPath,
        ['run', '-c', configFile.path],
        mode: ProcessStartMode.normal,
      );

      _xrayProcess?.stdout.transform(utf8.decoder).listen((data) {
        debugPrint('[Xray stdout] $data');
      });

      _xrayProcess?.stderr.transform(utf8.decoder).listen((data) {
        debugPrint('[Xray stderr] $data');
      });

      _xrayProcess?.exitCode.then((code) {
        debugPrint('[Xray exited] code: $code');
        _isRunning = false;
        _setSystemProxy(false);
      });

      _startTimeMs = DateTime.now().millisecondsSinceEpoch;
      _isRunning = true;

      // Enable Windows System Proxy
      await _setSystemProxy(true);
    } catch (e) {
      debugPrint('Failed to start Windows VPN: $e');
      _isRunning = false;
      await _setSystemProxy(false);
      rethrow;
    }
  }

  static Future<void> stop() async {
    _isRunning = false;

    if (_xrayProcess != null) {
      try {
        _xrayProcess?.kill(ProcessSignal.sigterm);
      } catch (_) {
        _xrayProcess?.kill();
      }
      _xrayProcess = null;
    }

    _cleanupTempConfig();
    await _setSystemProxy(false);
  }

  static Future<void> _setSystemProxy(bool enable) async {
    try {
      if (enable) {
        await Process.run('reg', [
          'add',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
          '/v', 'ProxyServer',
          '/t', 'REG_SZ',
          '/d', 'http=127.0.0.1:$httpPort;https=127.0.0.1:$httpPort',
          '/f'
        ]);
        await Process.run('reg', [
          'add',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
          '/v', 'ProxyEnable',
          '/t', 'REG_DWORD',
          '/d', '1',
          '/f'
        ]);
      } else {
        await Process.run('reg', [
          'add',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
          '/v', 'ProxyEnable',
          '/t', 'REG_DWORD',
          '/d', '0',
          '/f'
        ]);
      }

      // Notify WinINet (Internet Explorer, Edge, Chrome) of proxy change
      await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        '''
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class WinINet {
    [DllImport("wininet.dll", SetLastError = true)]
    public static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);
}
"@
[WinINet]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
[WinINet]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
'''
      ]);
    } catch (e) {
      debugPrint('Error updating system proxy: $e');
    }
  }

  static Future<VpnStatus> status() async {
    if (!_isRunning || _xrayProcess == null) {
      return VpnStatus(running: false, sinceMs: 0, error: '', tx: 0, rx: 0);
    }
    return VpnStatus(
      running: true,
      sinceMs: _startTimeMs,
      error: '',
      tx: 0,
      rx: 0,
    );
  }
}
