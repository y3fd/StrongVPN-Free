import 'dart:convert';
import 'dart:math';

/// Builds Xray-core JSON configs from panel share links.
///
/// Features:
///  * FakeDNS pool (198.18.0.0/15) for zero-latency domain resolution
///  * Encrypted DoH (Cloudflare & Google) inside tunnel
///  * UDP 443 (QUIC) rejection for instant Instagram/YouTube HTTP/2 fallback
///  * 1380 MTU optimization for Iranian cellular carriers (MCI/Irancell)
///  * Direct routing for Iranian .ir domains and private LAN IPs
///  * TCP KeepAlive (15s) against carrier NAT dropouts
///  * Optional TLS ClientHello anti-DPI fragmentation
class XrayConfigBuilder {
  static const int localSocksPort = 10808;

  static String? _activeSocksUser;
  static String? _activeSocksPass;

  static String? get activeSocksUser => _activeSocksUser;
  static String? get activeSocksPass => _activeSocksPass;

  static String _generateSecureRandomToken([int length = 16]) {
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rand = Random.secure();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  static Map<String, dynamic> buildFull(
    String rawUri, {
    bool enableFragment = false,
    bool bypassDomestic = true,
    bool rejectQuic = true,
    String? socksUser,
    String? socksPass,
  }) =>
      _build(
        rawUri,
        withTun: true,
        socksPort: localSocksPort,
        enableFragment: enableFragment,
        bypassDomestic: bypassDomestic,
        rejectQuic: rejectQuic,
        socksUser: socksUser,
        socksPass: socksPass,
      );

  static Map<String, dynamic> buildProbe(String rawUri, [int socksPort = 0]) {
    final outbound = outboundFromShareLink(rawUri, enableFragment: false);
    final inbounds = <Map<String, dynamic>>[];
    if (socksPort > 0) {
      inbounds.add({
        'tag': 'socks-in',
        'listen': '127.0.0.1',
        'port': socksPort,
        'protocol': 'socks',
        'settings': {
          'udp': true,
          'ip': '127.0.0.1',
        },
      });
    }

    return {
      'log': {'loglevel': 'none'},
      'dns': {
        'servers': ['localhost'],
      },
      if (inbounds.isNotEmpty) 'inbounds': inbounds,
      'outbounds': [
        outbound,
      ],
    };
  }

  static Map<String, dynamic> _build(
    String rawUri, {
    required bool withTun,
    required int socksPort,
    required bool enableFragment,
    required bool bypassDomestic,
    required bool rejectQuic,
    String? socksUser,
    String? socksPass,
  }) {
    final outbound = outboundFromShareLink(rawUri, enableFragment: enableFragment);
    final inbounds = <Map<String, dynamic>>[];

    if (withTun) {
      inbounds.add({
        'tag': 'tun-in',
        'protocol': 'tun',
        'settings': {
          'name': 'strong0',
          'desc': 'Strong VPN',
          'mtu': 1360, // Optimized for LTE GTP-U encapsulation (prevents packet fragmentation on Iranian mobile networks)
        },
        'sniffing': {
          'enabled': true,
          'destOverride': ['http', 'tls', 'fakedns'],
          'routeOnly': false,
        },
      });
    }

    final authUser = socksUser ?? _generateSecureRandomToken(12);
    final authPass = socksPass ?? _generateSecureRandomToken(16);
    _activeSocksUser = authUser;
    _activeSocksPass = authPass;

    inbounds.add({
      'tag': 'socks-in',
      'listen': '127.0.0.1',
      'port': socksPort,
      'protocol': 'socks',
      'settings': {
        'auth': 'password',
        'accounts': [
          {'user': authUser, 'pass': authPass}
        ],
        'udp': true,
        'ip': '127.0.0.1',
      },
    });

    final routingRules = <Map<String, dynamic>>[
      {
        'type': 'field',
        'port': 53,
        'outboundTag': 'dns-out',
      },
      if (rejectQuic)
        {
          'type': 'field',
          'port': 443,
          'network': 'udp',
          'outboundTag': 'block',
        },
      if (bypassDomestic)
        {
          'type': 'field',
          'domain': [r'regexp:.*\.ir$'],
          'outboundTag': 'direct',
        },
      {
        'type': 'field',
        'ip': [
          '10.0.0.0/8',
          '172.16.0.0/12',
          '192.168.0.0/16',
          '127.0.0.0/8',
          '169.254.0.0/16',
          '224.0.0.0/4',
          '240.0.0.0/4',
          '::1/128',
          'fc00::/7',
          'fe80::/10',
        ],
        'outboundTag': 'direct',
      },
    ];

    return {
      'log': {'loglevel': 'warning'},
      'fakedns': [
        {
          'ipPool': '198.18.0.0/15',
          'poolSize': 30000,
        }
      ],
      'dns': {
        'servers': [
          if (withTun) 'fakedns',
          'localhost',
          'https://1.1.1.1/dns-query',
          'https://dns.google/dns-query',
          '1.1.1.1',
          '8.8.8.8',
        ],
        'queryStrategy': 'UseIPv4',
      },
      'inbounds': inbounds,
      'outbounds': [
        outbound,
        {
          'tag': 'fragment-out',
          'protocol': 'freedom',
          'settings': {
            'fragment': {
              'packets': '1-3',
              'length': '100-200',
              'interval': '10-20',
            }
          }
        },
        {'tag': 'dns-out', 'protocol': 'dns'},
        {'tag': 'direct', 'protocol': 'freedom'},
        {'tag': 'block', 'protocol': 'blackhole'},
      ],
      'routing': {
        'domainStrategy': 'IPIfNonMatch',
        'rules': routingRules,
        'strategy': 'AsIs',
      },
    };
  }

  /// Parses vless:// vmess:// trojan:// ss:// into an Xray outbound object.
  static Map<String, dynamic> outboundFromShareLink(
    String rawUri, {
    bool enableFragment = false,
  }) {
    final uri = rawUri.trim();
    try {
      if (uri.startsWith('vless://')) return _fromVless(uri, enableFragment: enableFragment);
      if (uri.startsWith('vmess://')) return _fromVmess(uri, enableFragment: enableFragment);
      if (uri.startsWith('trojan://')) return _fromTrojan(uri, enableFragment: enableFragment);
      if (uri.startsWith('ss://')) return _fromSs(uri, enableFragment: enableFragment);
    } catch (e) {
      throw FormatException('Failed to parse share link: $e ($uri)');
    }
    throw FormatException('Unsupported share link protocol: $uri');
  }

  // ---------------------------------------------------------------- vless
  static Map<String, dynamic> _fromVless(String link, {required bool enableFragment}) {
    final u = Uri.parse(link);
    final q = u.queryParameters;
    final uuid = Uri.decodeComponent(u.userInfo);

    final users = <String, dynamic>{
      'id': uuid,
      'encryption': q['encryption']?.isNotEmpty == true ? q['encryption'] : 'none',
    };
    if (q['flow'] != null && q['flow']!.isNotEmpty) users['flow'] = q['flow'];

    return {
      'tag': 'proxy',
      'protocol': 'vless',
      'settings': {
        'vnext': [
          {
            'address': u.host,
            'port': u.port != 0 ? u.port : 443,
            'users': [users],
          },
        ],
      },
      'streamSettings': _streamSettings(q, enableFragment: enableFragment),
    };
  }

  // ---------------------------------------------------------------- vmess
  static Map<String, dynamic> _fromVmess(String link, {required bool enableFragment}) {
    final raw = link.substring('vmess://'.length);
    final hashIndex = raw.indexOf('#');
    final body = hashIndex >= 0 ? raw.substring(0, hashIndex) : raw;
    final jsonStr = utf8.decode(base64.decode(base64.normalize(_pad(body))));
    final m = jsonDecode(jsonStr) as Map<String, dynamic>;

    final host = (m['host'] ?? '').toString();
    final path = (m['path'] ?? '').toString();
    final sni = (m['sni'] ?? host).toString();
    final tls = (m['tls'] ?? '').toString();
    final alpn = (m['alpn'] ?? '').toString();
    final fp = (m['fp'] ?? '').toString();
    final aid = int.tryParse((m['aid'] ?? '0').toString()) ?? 0;
    final scy = (m['scy'] ?? m['security'] ?? 'auto').toString();

    final q = <String, String>{
      'type': (m['net'] ?? 'tcp').toString(),
      if (tls.isNotEmpty) 'security': tls,
      if (sni.isNotEmpty) 'sni': sni,
      if (alpn.isNotEmpty) 'alpn': alpn,
      if (fp.isNotEmpty) 'fp': fp,
      if (host.isNotEmpty) 'host': host,
      if (path.isNotEmpty) 'path': path,
    };

    return {
      'tag': 'proxy',
      'protocol': 'vmess',
      'settings': {
        'vnext': [
          {
            'address': m['add'] ?? '',
            'port': int.tryParse('${m['port']}') ?? 443,
            'users': [
              {
                'id': m['id'] ?? '',
                'alterId': aid,
                'security': scy.isEmpty ? 'auto' : scy,
              },
            ],
          },
        ],
      },
      'streamSettings': _streamSettings(q, enableFragment: enableFragment),
    };
  }

  // --------------------------------------------------------------- trojan
  static Map<String, dynamic> _fromTrojan(String link, {required bool enableFragment}) {
    final u = Uri.parse(link);
    final q = u.queryParameters;

    return {
      'tag': 'proxy',
      'protocol': 'trojan',
      'settings': {
        'servers': [
          {
            'address': u.host,
            'port': u.port != 0 ? u.port : 443,
            'password': Uri.decodeComponent(u.userInfo),
          },
        ],
      },
      'streamSettings': _streamSettings({
        ...q,
        if (!q.containsKey('security')) 'security': 'tls',
        if (!q.containsKey('sni') && u.host.isNotEmpty) 'sni': u.host,
      }, enableFragment: enableFragment),
    };
  }

  // ----------------------------------------------------------- shadowsocks
  static String _safeDecode(String s) {
    try {
      return Uri.decodeComponent(s);
    } catch (_) {
      return s;
    }
  }

  static Map<String, dynamic> _fromSs(String link, {required bool enableFragment}) {
    var raw = link.substring('ss://'.length);
    final hashIndex = raw.indexOf('#');
    if (hashIndex >= 0) raw = raw.substring(0, hashIndex);
    // Query part (?plugin=…&note=…) is not used by the plain shadowsocks outbound,
    // but it can contain '@' (e.g. ?note=@channel) — strip it before locating the host.
    final qIndex = raw.indexOf('?');
    if (qIndex >= 0) raw = raw.substring(0, qIndex);
    raw = raw.trim();

    String userInfo;
    String hostPort;
    final atIndex = raw.lastIndexOf('@');
    if (atIndex >= 0) {
      userInfo = raw.substring(0, atIndex);
      hostPort = raw.substring(atIndex + 1);
    } else {
      // Legacy form: the whole payload is base64("method:pass@host:port")
      final decoded = utf8.decode(
          base64.decode(base64.normalize(_pad(_safeDecode(raw)))));
      final i = decoded.lastIndexOf('@');
      userInfo = decoded.substring(0, i);
      hostPort = decoded.substring(i + 1);
    }

    // SIP002 percent-encodes the base64 userinfo (e.g. '%3D' for '=' padding).
    userInfo = _safeDecode(userInfo);
    String decodedInfo;
    if (userInfo.contains(':')) {
      decodedInfo = userInfo;
    } else {
      decodedInfo = utf8.decode(base64.decode(base64.normalize(_pad(userInfo))));
    }
    final sep = decodedInfo.indexOf(':');
    final method = decodedInfo.substring(0, sep);
    final password = Uri.decodeComponent(decodedInfo.substring(sep + 1));

    final hp = hostPort.split('?').first;
    String host;
    int port = 8388;

    if (hp.startsWith('[')) {
      final closingBracket = hp.indexOf(']');
      if (closingBracket != -1) {
        host = hp.substring(1, closingBracket);
        final rest = hp.substring(closingBracket + 1);
        if (rest.startsWith(':')) {
          port = int.tryParse(rest.substring(1)) ?? 8388;
        }
      } else {
        host = hp;
      }
    } else {
      final lastColon = hp.lastIndexOf(':');
      if (lastColon != -1) {
        host = hp.substring(0, lastColon);
        port = int.tryParse(hp.substring(lastColon + 1)) ?? 8388;
      } else {
        host = hp;
        port = 8388;
      }
    }

    return {
      'tag': 'proxy',
      'protocol': 'shadowsocks',
      'settings': {
        'servers': [
          {
            'address': host,
            'port': port,
            'method': method,
            'password': password,
          },
        ],
      },
      'streamSettings': {
        'sockopt': {
          'tcpKeepAliveInterval': 15,
          'tcpNoDelay': true,
          if (enableFragment) 'dialerProxy': 'fragment-out',
        },
      },
    };
  }

  // -------------------------------------------------------- streamSettings
  static Map<String, dynamic> _streamSettings(Map<String, String> q, {required bool enableFragment}) {
    var network = (q['type'] ?? 'tcp').toLowerCase();
    if (network == 'splithttp') network = 'xhttp';
    const supported = {'tcp', 'ws', 'grpc', 'xhttp', 'httpupgrade', 'kcp'};
    if (!supported.contains(network)) network = 'tcp';

    final security = (q['security'] ?? 'none').toLowerCase();
    final out = <String, dynamic>{
      'network': network,
      if (security == 'tls' || security == 'reality') 'security': security,
      'sockopt': {
        'tcpKeepAliveInterval': 15,
        'tcpNoDelay': true,
        if (enableFragment && (security == 'tls' || security == 'reality'))
          'dialerProxy': 'fragment-out',
      },
    };

    final host = q['host'] ?? '';
    final path = q['path'] ?? '';
    final sni = (q['sni'] ?? '').isNotEmpty
        ? q['sni']!
        : (q['peer'] ?? (security == 'tls' ? host : ''));

    if (security == 'tls') {
      out['tlsSettings'] = {
        if (sni.isNotEmpty) 'serverName': sni,
        if (q['allowInsecure'] == '1' || q['allowInsecure'] == 'true')
          'allowInsecure': true,
        if ((q['alpn'] ?? '').isNotEmpty)
          'alpn': q['alpn']!.split(',').where((s) => s.isNotEmpty).toList(),
        if ((q['fp'] ?? '').isNotEmpty) 'fingerprint': q['fp'],
      };
    } else if (security == 'reality') {
      out['realitySettings'] = {
        'serverName': sni,
        'fingerprint': (q['fp'] ?? '').isNotEmpty ? q['fp'] : 'chrome',
        if ((q['pbk'] ?? '').isNotEmpty) 'publicKey': q['pbk'],
        if ((q['sid'] ?? '').isNotEmpty) 'shortId': q['sid'],
        if ((q['spx'] ?? '').isNotEmpty) 'spiderX': q['spx'],
      };
    }

    switch (network) {
      case 'ws':
        out['wsSettings'] = {
          if (path.isNotEmpty) 'path': path,
          if (host.isNotEmpty) 'headers': {'Host': host},
        };
        break;
      case 'grpc':
        final serviceName = (q['serviceName'] ?? path).replaceAll('/', '');
        out['grpcSettings'] = {
          if (serviceName.isNotEmpty) 'serviceName': serviceName,
          if ((q['mode'] ?? '') == 'multi') 'multiMode': true,
        };
        break;
      case 'xhttp':
        out['xhttpSettings'] = {
          if (path.isNotEmpty) 'path': path,
          if (host.isNotEmpty) 'host': host,
          if ((q['mode'] ?? '').isNotEmpty) 'mode': q['mode'],
          if ((q['extra'] ?? '').isNotEmpty) 'extra': _tryJson(q['extra']!),
        };
        break;
      case 'tcp':
        if ((q['headerType'] ?? '') == 'http') {
          out['tcpSettings'] = {
            'header': {
              'type': 'http',
              if (host.isNotEmpty)
                'request': {
                  'path': [if (path.isNotEmpty) path],
                  'headers': {'Host': [host]},
                },
            },
          };
        }
        break;
    }
    return out;
  }

  static dynamic _tryJson(String s) {
    try {
      return jsonDecode(Uri.decodeComponent(s));
    } catch (_) {
      return s;
    }
  }

  static String _pad(String s) {
    final rem = s.length % 4;
    return rem == 0 ? s : s + '=' * (4 - rem);
  }
}
