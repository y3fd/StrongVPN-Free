import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'app_settings.dart';
import 'vpn_channel.dart';

/// Windows VPN / Proxy Service using bundled Xray-core executable.
///
/// Features:
/// - Starts and manages the native xray.exe process.
/// - Sets up local HTTP (10809) and SOCKS5 (10808) inbounds.
/// - Configures Windows System Proxy via registry and WinINet API.
/// - Gracefully resets proxy on disconnect or app exit to prevent internet disruption.
/// - Automatic fallback: if TUN mode fails (e.g. non-admin user), auto-recovers into System Proxy mode.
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

      // 4. In windows/xray development path (for VSCode / flutter run)
      final pathDevDir = '${Directory.current.path}\\windows\\xray\\xray.exe';
      if (File(pathDevDir).existsSync()) return pathDevDir;
    } catch (_) {}

    return 'xray.exe';
  }

  static Future<void> start(String configJson) async {
    if (_isRunning) {
      await stop();
    }

    try {
      final configMap = jsonDecode(configJson) as Map<String, dynamic>;
      final tunModeRequested = AppSettings.instance.tunMode;

      bool startedOk = false;

      if (tunModeRequested) {
        // Try TUN mode first
        startedOk = await _launchXray(configMap, useTun: true);
        if (!startedOk) {
          debugPrint('[WindowsVpnService] TUN failed (likely non-admin). Falling back to System Proxy mode...');
        }
      }

      if (!startedOk) {
        // Run in System Proxy mode (standard, safe for all Windows users)
        startedOk = await _launchXray(configMap, useTun: false);
      }

      if (!startedOk) {
        throw Exception('Failed to start Xray process on Windows');
      }
    } catch (e) {
      debugPrint('Failed to start Windows VPN: $e');
      _isRunning = false;
      await _setSystemProxy(false);
      rethrow;
    }
  }

  /// Launches Xray with or without TUN inbound.
  /// If [useTun] is true, checks if process stays alive for 1.2s; returns false if it dies.
  static Future<bool> _launchXray(Map<String, dynamic> rawConfig, {required bool useTun}) async {
    try {
      final configMap = jsonDecode(jsonEncode(rawConfig)) as Map<String, dynamic>;
      final inbounds = (configMap['inbounds'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      if (useTun) {
        // Keep or ensure TUN inbound exists
        if (!inbounds.any((inb) => inb['protocol'] == 'tun')) {
          inbounds.add({
            'tag': 'tun-in',
            'protocol': 'tun',
            'settings': {
              'name': 'strong0',
              'desc': 'Strong VPN',
              'mtu': 1360,
            },
            'sniffing': {
              'enabled': true,
              'destOverride': ['http', 'tls', 'fakedns'],
              'routeOnly': false,
            },
          });
        }
      } else {
        // Strip TUN inbound for pure system proxy mode
        inbounds.removeWhere((inb) => inb['protocol'] == 'tun' || inb['tag'] == 'tun-in');
      }

      // Always ensure HTTP inbound is present (port 10809)
      if (!inbounds.any((inb) => inb['protocol'] == 'http')) {
        inbounds.add({
          'tag': 'http-in',
          'listen': '127.0.0.1',
          'port': httpPort,
          'protocol': 'http',
          'settings': {'timeout': 300},
          'sniffing': {
            'enabled': true,
            'destOverride': ['http', 'tls'],
            'routeOnly': false,
          },
        });
      }

      // Always ensure SOCKS5 inbound is present (port 10808) for SmartConnect probes
      inbounds.removeWhere((inb) => inb['protocol'] == 'socks');
      inbounds.add({
        'tag': 'socks-in',
        'listen': '127.0.0.1',
        'port': socksPort,
        'protocol': 'socks',
        'settings': {
          'auth': 'noauth',
          'udp': true,
        },
      });

      configMap['inbounds'] = inbounds;

      // Ensure routing uses AsIs domainStrategy on Windows to prevent DNS hanging
      final routing = Map<String, dynamic>.from(configMap['routing'] as Map? ?? {});
      routing['domainStrategy'] = 'AsIs';
      configMap['routing'] = routing;

      // Clean fakedns on Windows proxy mode to avoid proxy stalls
      configMap.remove('fakedns');

      _cleanupTempConfig();
      _activeTempDir = Directory.systemTemp.createTempSync('strongvpn_');
      _activeConfigFile = File('${_activeTempDir!.path}\\config.json');
      await _activeConfigFile!.writeAsString(jsonEncode(configMap));

      final xrayPath = _getXrayExecutablePath();
      debugPrint('Starting Xray on Windows (tun: $useTun): $xrayPath');

      final proc = await Process.start(
        xrayPath,
        ['run', '-c', _activeConfigFile!.path],
        workingDirectory: File(xrayPath).parent.path,
        mode: ProcessStartMode.normal,
      );

      _xrayProcess = proc;
      _startTimeMs = DateTime.now().millisecondsSinceEpoch;
      _isRunning = true;

      bool processExitedEarly = false;
      int? earlyExitCode;

      proc.exitCode.then((code) {
        debugPrint('[Xray exited] code: $code');
        processExitedEarly = true;
        earlyExitCode = code;
        if (_xrayProcess == proc) {
          _isRunning = false;
          _setSystemProxy(false);
        }
      });

      proc.stdout.transform(utf8.decoder).listen((data) {
        debugPrint('[Xray stdout] $data');
      });

      proc.stderr.transform(utf8.decoder).listen((data) {
        debugPrint('[Xray stderr] $data');
      });

      if (useTun) {
        // Wait 1200ms to see if Wintun driver creation fails due to non-admin permissions
        await Future.delayed(const Duration(milliseconds: 1200));
        if (processExitedEarly || !_isRunning) {
          debugPrint('[Xray] TUN process exited early with code $earlyExitCode');
          try {
            proc.kill();
          } catch (_) {}
          _xrayProcess = null;
          _isRunning = false;
          return false;
        }
      }

      // Enable Windows System Proxy when in Proxy mode
      if (!useTun) {
        await _setSystemProxy(true);
      }

      return true;
    } catch (e) {
      debugPrint('[WindowsVpnService] Launch error: $e');
      return false;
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
          '/d', '127.0.0.1:$httpPort',
          '/f'
        ]);
        await Process.run('reg', [
          'add',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
          '/v', 'ProxyOverride',
          '/t', 'REG_SZ',
          '/d', 'localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.20.*;172.21.*;172.22.*;172.23.*;172.24.*;172.25.*;172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*;192.168.*;<local>;*.ir',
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

      _notifyWinINet();
    } catch (e) {
      debugPrint('Error updating system proxy: $e');
    }
  }

  static void _notifyWinINet() {
    if (!Platform.isWindows) return;
    try {
      final wininet = DynamicLibrary.open('wininet.dll');
      final setOption = wininet.lookupFunction<
          Int32 Function(IntPtr, Uint32, Pointer, Uint32),
          int Function(int, int, Pointer, int)>('InternetSetOptionW');
      setOption(0, 39, nullptr, 0); // INTERNET_OPTION_SETTINGS_CHANGED
      setOption(0, 37, nullptr, 0); // INTERNET_OPTION_REFRESH
    } catch (e) {
      debugPrint('[WindowsVpnService] WinINet notification error: $e');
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
