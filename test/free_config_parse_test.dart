import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:strongvpn_app/services/free_config_service.dart';

void main() {
  test('extractLinks decodes base64 subscription', () {
    final body = base64.encode(utf8.encode(
        'vmess://eyJhZGQiOiIxLjIuMy40IiwicG9ydCI6IjQ0MyIsInBzIjoidGVzdCJ9\n'
        'vless://11111111-2222-3333-4444-555555555555@example.com:443?security=reality#DE\n'
        'hysteria2://abc@1.2.3.4:8443#hy\n'));
    final links = FreeConfigService.extractLinks(body);
    expect(links.length, 2);
    expect(links.first.startsWith('vmess://'), true);
  });

  test('extractLinks skips comments and unsupported schemes', () {
    const body = '# comment\n//profile-title: x\n'
        'vless://a@h:443#n\n'
        'wireguard://x@h:51820#wg\n'
        'trojan://p@h2:443#t\n';
    final links = FreeConfigService.extractLinks(body);
    expect(links.length, 2);
    expect(links[1].startsWith('trojan://'), true);
  });

  test('parseLink handles vless with percent-encoded remark', () {
    final c = FreeConfigService.parseLink(
        'vless://u@1.2.3.4:8443?security=tls#%F0%9F%87%A9%F0%9F%87%AA%20Test');
    expect(c, isNotNull);
    final cc = c!;
    expect(cc.host, '1.2.3.4');
    expect(cc.port, 8443);
    expect(cc.remark.contains('Test'), true);
  });

  test('parseLink handles vmess base64 json', () {
    final j = base64.encode(utf8.encode(
        jsonEncode({'v': '2', 'add': '5.6.7.8', 'port': '8080', 'ps': 'vm'})));
    final c = FreeConfigService.parseLink('vmess://$j');
    expect(c, isNotNull);
    final cc = c!;
    expect(cc.host, '5.6.7.8');
    expect(cc.port, 8080);
    expect(cc.remark, 'vm');
  });

  test('parseLink handles shadowsocks link', () {
    final c = FreeConfigService.parseLink(
        'ss://YWVzLTI1Ni1nY206cGFzcw==@9.9.9.9:19999#ss-node');
    expect(c, isNotNull);
    final cc = c!;
    expect(cc.host, '9.9.9.9');
    expect(cc.port, 19999);
  });

  test('parseLink rejects garbage', () {
    expect(FreeConfigService.parseLink('not a link'), isNull);
    expect(FreeConfigService.parseLink('vless://@:0'), isNull);
  });
}
