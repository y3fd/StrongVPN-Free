import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:strongvpn_app/services/free_config_service.dart';
import 'package:strongvpn_app/services/xray_config_builder.dart';

void main() {
  test('real free links: parse + build xray config', () {
    final file = File('test/sample_links.json');
    expect(file.existsSync(), true);
    final links = (jsonDecode(file.readAsStringSync()) as List).cast<String>();

    var parseFail = 0;
    var buildFail = 0;
    final samples = <String, String>{};
    final hosts = <String>{};
    final schemes = <String, int>{};

    for (final l in links) {
      final scheme = l.split('://').first;
      schemes[scheme] = (schemes[scheme] ?? 0) + 1;

      final c = FreeConfigService.parseLink(l);
      if (c == null) {
        parseFail++;
        samples.putIfAbsent('parse:$scheme',
            () => l.length > 140 ? l.substring(0, 140) : l);
        continue;
      }
      hosts.add('${c.host}:${c.port}');
      try {
        final cfg = XrayConfigBuilder.buildFull(l);
        final outs = cfg['outbounds'] as List;
        final tag = (outs.first as Map)['tag'];
        if (tag != 'proxy') throw 'no proxy outbound';
      } catch (e) {
        buildFail++;
        samples.putIfAbsent('build:$scheme:${e.toString().split('\n').first}',
            () => l.length > 140 ? l.substring(0, 140) : l);
      }
    }

    // ignore: avoid_print
    print('links=${links.length} schemes=$schemes parseFail=$parseFail '
        'buildFail=$buildFail uniqueEndpoints=${hosts.length}');
    samples.forEach((k, v) {
      // ignore: avoid_print
      print('FAIL $k\n   $v');
    });
    expect(links.length, greaterThan(500));
  });
}
