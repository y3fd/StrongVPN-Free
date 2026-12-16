import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'vpn_channel.dart';
import 'xray_config_builder.dart';

/// یک کانفیگ رایگان که از منابع عمومی (مهسا / پترنی‌ها / انانیموس) گرفته شده است.
class FreeConfig {
  final String link;
  final String host;
  final int port;
  final String remark;
  int tcpPingMs;
  int realPingMs;

  FreeConfig({
    required this.link,
    required this.host,
    required this.port,
    required this.remark,
    this.tcpPingMs = -1,
    this.realPingMs = -1,
  });

  Map<String, dynamic> toJson() => {
        'l': link,
        'h': host,
        'p': port,
        'r': remark,
        't': tcpPingMs,
        'x': realPingMs,
      };

  static FreeConfig? fromJson(dynamic raw) {
    try {
      final m = raw as Map<String, dynamic>;
      final link = (m['l'] ?? '').toString();
      if (link.isEmpty) return null;
      return FreeConfig(
        link: link,
        host: (m['h'] ?? '').toString(),
        port: (m['p'] as num?)?.toInt() ?? 0,
        remark: (m['r'] ?? '').toString(),
        tcpPingMs: (m['t'] as num?)?.toInt() ?? -1,
        realPingMs: (m['x'] as num?)?.toInt() ?? -1,
      );
    } catch (_) {
      return null;
    }
  }

  int get bestPing => realPingMs > 0 ? realPingMs : tcpPingMs;
}

/// دریافت و تست کانفیگ‌های رایگان — همان منابعی که Hiddify در لیست free_configs خود استفاده می‌کند:
///  * مهسا (mahsanet/MahsaFreeConfig) — ۸ فایل sub
///  * پترنی‌ها (patterniha/Free-Configs)
///  * انانیموس (4n0nymou3/multi-proxy-config-fetcher)
class FreeConfigService {
  static const String prefsKey = 'free_cfg_list_v1';
  static const String stampKey = 'free_cfg_stamp_v1';

  /// فقط پروتکل‌هایی که هستهٔ Xray این اپ (XrayConfigBuilder) پشتیبانی می‌کند.
  static const List<String> _supportedSchemes = [
    'vless://',
    'vmess://',
    'trojan://',
    'ss://',
  ];

  static const List<Map<String, String>> sources = [
    {'o': 'mahsanet', 'r': 'MahsaFreeConfig', 'p': 'mci/sub_1.txt'},
    {'o': 'mahsanet', 'r': 'MahsaFreeConfig', 'p': 'mci/sub_2.txt'},
    {'o': 'mahsanet', 'r': 'MahsaFreeConfig', 'p': 'mci/sub_3.txt'},
    {'o': 'mahsanet', 'r': 'MahsaFreeConfig', 'p': 'mci/sub_4.txt'},
    {'o': 'mahsanet', 'r': 'MahsaFreeConfig', 'p': 'mtn/sub_1.txt'},
    {'o': 'mahsanet', 'r': 'MahsaFreeConfig', 'p': 'mtn/sub_2.txt'},
    {'o': 'mahsanet', 'r': 'MahsaFreeConfig', 'p': 'mtn/sub_3.txt'},
    {'o': 'mahsanet', 'r': 'MahsaFreeConfig', 'p': 'mtn/sub_4.txt'},
    {'o': 'patterniha', 'r': 'Free-Configs', 'p': 'configs.txt'},
    {
      'o': '4n0nymou3',
      'r': 'multi-proxy-config-fetcher',
      'p': 'configs/proxy_configs.txt'
    },
  ];

  static List<String> _urls(Map<String, String> s) {
    final o = s['o']!;
    final r = s['r']!;
    final p = s['p']!;
    return [
      'https://raw.githubusercontent.com/$o/$r/refs/heads/main/$p',
      'https://raw.githubusercontent.com/$o/$r/main/$p',
      'https://cdn.jsdelivr.net/gh/$o/$r@main/$p',
      'https://ghfast.top/https://raw.githubusercontent.com/$o/$r/main/$p',
    ];
  }

  static Future<String?> _fetchText(String url) async {
    try {
      final r = await http.get(
        Uri.parse(url),
        headers: const {'User-Agent': 'StrongVPNFree/1.0'},
      ).timeout(const Duration(seconds: 12));
      if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
        return utf8.decode(r.bodyBytes, allowMalformed: true);
      }
    } catch (_) {}
    return null;
  }

  static Future<List<String>> _fetchSource(Map<String, String> s) async {
    for (final u in _urls(s)) {
      final body = await _fetchText(u);
      if (body == null) continue;
      final links = extractLinks(body);
      if (links.isNotEmpty) return links;
    }
    return const <String>[];
  }

  /// متن خام (یا base64 ساب) را به لیست لینک‌های قابل استفاده تبدیل می‌کند.
  static List<String> extractLinks(String body) {
    var text = body;
    if (!text.contains('://')) {
      try {
        final norm = text.replaceAll(RegExp(r'\s+'), '');
        final dec = utf8.decode(base64.decode(base64.normalize(norm)),
            allowMalformed: true);
        if (dec.contains('://')) text = dec;
      } catch (_) {}
    }
    final out = <String>[];
    for (final raw in const LineSplitter().convert(text)) {
      final l = raw.trim();
      if (l.isEmpty || l.startsWith('//') || l.startsWith('#')) continue;
      final low = l.toLowerCase();
      for (final s in _supportedSchemes) {
        if (low.startsWith(s)) {
          out.add(l);
          break;
        }
      }
    }
    return out;
  }

  static FreeConfig? parseLink(String link) {
    try {
      String host = '';
      int? port;
      String remark = '';
      if (link.startsWith('vmess://')) {
        final b64 = link.substring(8).split('#').first;
        final j = jsonDecode(utf8.decode(base64.decode(base64.normalize(b64)),
            allowMalformed: true));
        if (j is Map) {
          host = (j['add'] ?? '').toString().trim();
          port = int.tryParse('${j['port'] ?? ''}'.trim());
          remark = (j['ps'] ?? '').toString();
        }
      } else {
        final u = Uri.parse(link);
        host = u.host;
        port = u.hasPort ? u.port : null;
        if (u.fragment.isNotEmpty) {
          try {
            remark = Uri.decodeComponent(u.fragment);
          } catch (_) {
            remark = u.fragment;
          }
        }
      }
      if (host.isEmpty || port == null || port <= 0 || port > 65535) return null;
      return FreeConfig(link: link, host: host, port: port, remark: remark);
    } catch (_) {
      return null;
    }
  }

  /// دریافت از همهٔ منابع + تست پینگ (اول TCP سریع، بعد تست واقعی از داخل هسته).
  Future<List<FreeConfig>> refresh({void Function(String)? onProgress}) async {
    onProgress?.call('دریافت کانفیگ‌های رایگان...');
    final chunks = await Future.wait(sources.map(_fetchSource));

    final seen = <String>{};
    final perEndpoint = <String, int>{};
    final configs = <FreeConfig>[];
    for (final chunk in chunks) {
      for (final l in chunk) {
        if (!seen.add(l)) continue;
        final c = parseLink(l);
        if (c == null) continue;
        final k = '${c.host}:${c.port}';
        if ((perEndpoint[k] ?? 0) >= 2) continue;
        perEndpoint[k] = (perEndpoint[k] ?? 0) + 1;
        configs.add(c);
      }
    }
    if (configs.isEmpty) return configs;

    configs.shuffle(Random());
    onProgress?.call('تست سریع ${configs.length} کانفیگ...');
    final sample = configs.take(150).toList();
    final targets = <Map<String, dynamic>>[];
    final byKey = <String, FreeConfig>{};
    for (var i = 0; i < sample.length; i++) {
      targets.add({'key': '$i', 'host': sample[i].host, 'port': sample[i].port});
      byKey['$i'] = sample[i];
    }
    var tcp = const <String, int>{};
    try {
      tcp = await VpnChannel.batchTcpPing(targets, timeoutMs: 1200);
    } catch (_) {}

    final alive = <FreeConfig>[];
    for (final e in tcp.entries) {
      final c = byKey[e.key];
      if (c == null) continue;
      c.tcpPingMs = e.value;
      if (e.value > 0) alive.add(c);
    }
    alive.sort((a, b) => a.tcpPingMs.compareTo(b.tcpPingMs));

    var ranked = alive.take(12).toList();
    if (ranked.isNotEmpty && Platform.isAndroid) {
      onProgress?.call('تست کیفیت ${ranked.length} کانفیگ...');
      final probeTargets = <Map<String, dynamic>>[];
      for (var i = 0; i < ranked.length; i++) {
        try {
          probeTargets.add({
            'key': '$i',
            'config': jsonEncode(XrayConfigBuilder.buildProbe(ranked[i].link)),
          });
        } catch (_) {}
      }
      Map<String, int> real = const <String, int>{};
      try {
        real = await VpnChannel.batchRealPing(probeTargets, timeoutMs: 5000);
      } catch (_) {}
      final ok = <FreeConfig>[];
      for (var i = 0; i < ranked.length; i++) {
        final ms = real['$i'];
        if (ms != null) ranked[i].realPingMs = ms;
        if (ms != null && ms > 0) ok.add(ranked[i]);
      }
      if (ok.isNotEmpty) {
        ok.sort((a, b) => a.realPingMs.compareTo(b.realPingMs));
        ranked = ok;
      }
    }

    final result = ranked.isNotEmpty ? ranked : alive.take(12).toList();
    if (result.isEmpty) {
      // چیزی زنده نبود: لیست قبلی را پاک نکن
      return await load();
    }
    await save(result);
    onProgress?.call('');
    return result;
  }

  static Future<List<FreeConfig>> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(prefsKey);
      if (raw == null || raw.isEmpty) return <FreeConfig>[];
      final list = jsonDecode(raw);
      if (list is! List) return <FreeConfig>[];
      return list.map(FreeConfig.fromJson).whereType<FreeConfig>().toList();
    } catch (_) {
      return <FreeConfig>[];
    }
  }

  static Future<void> save(List<FreeConfig> list) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
          prefsKey, jsonEncode(list.map((e) => e.toJson()).toList()));
      await p.setInt(stampKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  static Future<int> lastUpdatedMs() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getInt(stampKey) ?? 0;
    } catch (_) {
      return 0;
    }
  }
}
