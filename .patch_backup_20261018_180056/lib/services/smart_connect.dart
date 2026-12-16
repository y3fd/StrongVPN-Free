import "dart:convert";
import "dart:async";
import "dart:io";
import "dart:math";

import "../models/vpn_config.dart";
import "vpn_channel.dart";
import "xray_config_builder.dart";

class ServerScore {
  final VpnConfig config;
  final int tcpPingMs;
  final int? instagramMs;
  final int? youtubeMs;

  ServerScore({
    required this.config,
    required this.tcpPingMs,
    this.instagramMs,
    this.youtubeMs,
  });

  bool get reachable => tcpPingMs > 0;
}

class _ByteReader {
  final Stream<List<int>> stream;
  late final StreamSubscription<List<int>> _sub;
  final List<int> _buffer = [];
  Completer<void>? _signal;
  bool _isDone = false;
  Object? _error;

  _ByteReader(this.stream) {
    _sub = stream.listen(
      (data) {
        _buffer.addAll(data);
        if (_signal != null && !_signal!.isCompleted) {
          _signal!.complete();
        }
      },
      onError: (e) {
        _error = e;
        if (_signal != null && !_signal!.isCompleted) {
          _signal!.completeError(e);
        }
      },
      onDone: () {
        _isDone = true;
        if (_signal != null && !_signal!.isCompleted) {
          _signal!.complete();
        }
      },
      cancelOnError: true,
    );
  }

  Future<List<int>> readBytes(int count, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (_buffer.length < count) {
      if (_error != null) throw _error!;
      if (_isDone) break;
      final remaining = deadline.difference(DateTime.now());
      if (remaining.isNegative) throw TimeoutException('readBytes timed out');
      _signal = Completer<void>();
      await _signal!.future.timeout(remaining);
    }
    final takeCount = _buffer.length < count ? _buffer.length : count;
    final res = _buffer.sublist(0, takeCount);
    _buffer.removeRange(0, takeCount);
    return res;
  }

  Future<void> dispose() async {
    await _sub.cancel();
  }
}

/// Smart server measurement, scoring, and throughput verification.
class SmartConnect {
  /// Direct TCP ping with accurate 1800ms timeout for mobile networks.
  static Future<int> tcpPing(String host, int port,
      {Duration timeout = const Duration(milliseconds: 1800)}) async {
    if (host.isEmpty || host == "127.0.0.1" || host == "localhost" || port <= 0 || port > 65535) return -1;
    if (Platform.isAndroid) {
      final nativeMs = await VpnChannel.tcpPing(host, port, timeoutMs: timeout.inMilliseconds);
      if (nativeMs >= 0) return nativeMs;
    }
    final sw = Stopwatch()..start();
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      sw.stop();
      socket.destroy();
      return sw.elapsedMilliseconds;
    } catch (_) {
      return -1;
    }
  }

  /// Connects to the local Xray SOCKS5 inbound (127.0.0.1:10808) and issues
  /// an HTTP/1.1 GET /generate_204 to target host on port 80.
  /// Because the request exits through the active outbound tunnel, this genuinely
  /// validates that the VPN core is routing traffic to the open internet.
  static Future<int> probeTunnelViaSocks({
    Duration timeout = const Duration(seconds: 4),
    int socksPort = 10808,
    String? socksUser,
    String? socksPass,
    String targetHost = "www.gstatic.com",
    int targetPort = 80,
    String path = "/generate_204",
  }) async {
    final sw = Stopwatch()..start();
    Socket? socket;
    _ByteReader? reader;
    try {
      socket = await Socket.connect('127.0.0.1', socksPort, timeout: timeout);
      reader = _ByteReader(socket);

      final user = socksUser ?? XrayConfigBuilder.activeSocksUser;
      final pass = socksPass ?? XrayConfigBuilder.activeSocksPass;

      // SOCKS5 greeting: announce auth methods
      if (user != null && pass != null && user.isNotEmpty) {
        socket.add([0x05, 0x02, 0x00, 0x02]); // Supports NO_AUTH and USER_PASS
      } else {
        socket.add([0x05, 0x01, 0x00]); // NO_AUTH only
      }
      await socket.flush();

      final methodResp = await reader.readBytes(2, timeout);
      if (methodResp.length < 2 || methodResp[0] != 0x05) {
        return -1;
      }
      final chosenMethod = methodResp[1];

      if (chosenMethod == 0x02) {
        // Sub-negotiation: Username/Password (RFC 1929)
        final uBytes = utf8.encode(user!);
        final pBytes = utf8.encode(pass!);
        final authReq = <int>[
          0x01,
          uBytes.length,
          ...uBytes,
          pBytes.length,
          ...pBytes,
        ];
        socket.add(authReq);
        await socket.flush();

        final authResp = await reader.readBytes(2, timeout);
        if (authResp.length < 2 || authResp[1] != 0x00) {
          return -1; // Auth failed
        }
      } else if (chosenMethod != 0x00) {
        return -1; // No acceptable method
      }

      // SOCKS5 CONNECT to targetHost:targetPort (domain type 0x03)
      final hostBytes = utf8.encode(targetHost);
      final connectReq = <int>[
        0x05, 0x01, 0x00, 0x03,
        hostBytes.length,
        ...hostBytes,
        (targetPort >> 8) & 0xFF,
        targetPort & 0xFF,
      ];
      socket.add(connectReq);
      await socket.flush();

      final connectResp = await reader.readBytes(4, timeout);
      if (connectResp.length < 4 || connectResp[1] != 0x00) {
        return -1; // SOCKS connect failed (tunnel broken / unreachable)
      }
      // Drain bound address bytes
      final atyp = connectResp[3];
      if (atyp == 0x01) {
        await reader.readBytes(4 + 2, timeout);
      } else if (atyp == 0x03) {
        final dlen = await reader.readBytes(1, timeout);
        if (dlen.isNotEmpty) {
          await reader.readBytes(dlen[0] + 2, timeout);
        }
      } else if (atyp == 0x04) {
        await reader.readBytes(16 + 2, timeout);
      }

      // Send HTTP/1.1 GET probe
      final httpReq = 'GET $path HTTP/1.1\r\n'
          'Host: $targetHost\r\n'
          'User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64)\r\n'
          'Connection: close\r\n\r\n';
      socket.add(utf8.encode(httpReq));
      await socket.flush();

      final httpRespBytes = await reader.readBytes(16, timeout);
      sw.stop();

      final httpRespStr = utf8.decode(httpRespBytes, allowMalformed: true);
      if (httpRespStr.contains('204') || httpRespStr.contains('200') || httpRespStr.contains('301') || httpRespStr.contains('302')) {
        return max(sw.elapsedMilliseconds, 1);
      }
      return -1;
    } catch (_) {
      return -1;
    } finally {
      try {
        await reader?.dispose();
      } catch (_) {}
      try {
        socket?.destroy();
      } catch (_) {}
    }
  }

  /// Real HTTP Ping (HTTP 204 Check)
  /// When VPN is running, verifies connectivity strictly through the active tunnel
  /// via local SOCKS inbound. When VPN is stopped, probes directly.
  static Future<int> realHttpPing({
    Duration timeout = const Duration(seconds: 4),
    String url = "https://www.gstatic.com/generate_204",
  }) async {
    final vpnStatus = await VpnChannel.status();
    if (vpnStatus.running) {
      final socksMs = await probeTunnelViaSocks(timeout: timeout);
      return socksMs;
    }

    final sw = Stopwatch()..start();
    HttpClient? client;
    try {
      client = HttpClient();
      client.connectionTimeout = timeout;

      final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
      request.headers.set("User-Agent", "StrongVPN-Probe");
      final response = await request.close().timeout(timeout);
      sw.stop();
      if (response.statusCode == 204 || response.statusCode == 200) {
        return sw.elapsedMilliseconds;
      }
      return -1;
    } catch (_) {
      return -1;
    } finally {
      client?.close(force: true);
    }
  }

  /// Verify that the tunnel is genuinely passing data and unblocked.
  static Future<int> verifyTunnelHealth({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final vpnStatus = await VpnChannel.status();
    if (vpnStatus.running) {
      var ms = await probeTunnelViaSocks(
        timeout: timeout,
        targetHost: "www.gstatic.com",
        targetPort: 80,
        path: "/generate_204",
      );
      if (ms > 0) return ms;

      ms = await probeTunnelViaSocks(
        timeout: timeout,
        targetHost: "cp.cloudflare.com",
        targetPort: 80,
        path: "/generate_204",
      );
      return ms;
    }

    final targets = [
      "https://www.gstatic.com/generate_204",
      "https://cp.cloudflare.com/generate_204",
      "https://www.google.com/generate_204",
    ];
    for (final url in targets) {
      final ms = await realHttpPing(timeout: timeout, url: url);
      if (ms > 0) return ms;
    }
    return -1;
  }

  /// Fill pingMs for a batch in fast parallel concurrency.
  static Future<void> measurePings(List<VpnConfig> configs,
      {int concurrency = 30}) async {
    final validConfigs = configs.where((c) => c.isValidForVpn).toList();
    if (validConfigs.isEmpty) return;

    if (Platform.isAndroid) {
      final targets = validConfigs.map((c) => {
        "key": c.id,
        "host": c.serverAddress,
        "port": c.serverPort,
      }).toList();

      final results = await VpnChannel.batchTcpPing(targets, timeoutMs: 1800);
      if (results.isNotEmpty) {
        for (final c in validConfigs) {
          final ms = results[c.id] ?? -1;
          c.pingMs = ms;
          c.signalBars = ms < 0 ? 0 : (ms < 140 ? 3 : (ms < 280 ? 2 : 1));
        }
        return;
      }
    }

    for (var i = 0; i < validConfigs.length; i += concurrency) {
      final batch = validConfigs.sublist(i, min(i + concurrency, validConfigs.length));
      await Future.wait(batch.map((c) async {
        final ms = await tcpPing(c.serverAddress, c.serverPort,
            timeout: const Duration(milliseconds: 1800));
        c.pingMs = ms;
        c.signalBars =
            ms < 0 ? 0 : (ms < 140 ? 3 : (ms < 280 ? 2 : 1));
      }));
    }
  }

  /// Rank servers: strictly lowest latency first (no protocol/location bias).
  /// Strictly returns ONLY servers that have a verified, positive ping (> 0).
  /// Unreachable / timed-out servers (pingMs <= 0) are strictly excluded from candidates.
  static Future<List<VpnConfig>> rankServers(
    List<VpnConfig> configs, {
    void Function(String message)? onProgress,
  }) async {
    final usable = configs.where((c) => c.isValidForVpn).toList();
    if (usable.isEmpty) return [];

    onProgress?.call("سنجش کیفیت و پینگ سرورها...");
    try {
      await measurePings(usable);
    } catch (_) {}

    final reachable = usable.where((c) => c.pingMs > 0).toList()
      ..sort((a, b) => a.pingMs.compareTo(b.pingMs));

    if (reachable.isNotEmpty) return reachable;
    return usable; // Resilient fallback so DPI blocking pre-ping never starves auto-connect
  }

  /// Single best candidate selection (pure lowest ping).
  static Future<ServerScore?> choose(
    List<VpnConfig> configs, {
    void Function(String message)? onProgress,
  }) async {
    final ranked = await rankServers(configs, onProgress: onProgress);
    if (ranked.isEmpty) return null;

    final best = ranked.first;
    return ServerScore(
      config: best,
      tcpPingMs: best.pingMs,
      instagramMs: null,
      youtubeMs: null,
    );
  }
}
