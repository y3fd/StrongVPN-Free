import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/app_settings.dart';
import '../services/free_config_service.dart';
import '../services/secure_storage_service.dart';
import '../services/vpn_channel.dart';
import '../services/xray_config_builder.dart';

String _fa(Object? v) {
  const en = '0123456789';
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  final s = '${v ?? ''}';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = en.indexOf(ch);
    b.write(i >= 0 ? fa[i] : ch);
  }
  return b.toString();
}

/// نسخهٔ رایگان Strong VPN — صفحهٔ اصلی فقط دکمهٔ اتصال و دکمهٔ بروزرسانی.
class FreeHomeScreen extends StatefulWidget {
  const FreeHomeScreen({super.key});

  @override
  State<FreeHomeScreen> createState() => _FreeHomeScreenState();
}

class _FreeHomeScreenState extends State<FreeHomeScreen>
    with WidgetsBindingObserver {
  final FreeConfigService _svc = FreeConfigService();
  List<FreeConfig> _configs = <FreeConfig>[];
  FreeConfig? _current;
  bool _refreshing = false;
  bool _connecting = false;
  bool _connected = false;
  String _status = 'آماده';
  String _progress = '';
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncStatus();
  }

  Future<void> _boot() async {
    final cached = await FreeConfigService.load();
    if (!mounted) return;
    setState(() => _configs = cached);
    await _syncStatus();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      _syncStatus();
    });
    if (cached.isEmpty) {
      unawaited(_refresh());
    }
  }

  Future<void> _syncStatus() async {
    try {
      final st = await VpnChannel.status();
      if (!mounted) return;
      if (st.running != _connected && !_connecting) {
        setState(() {
          _connected = st.running;
          _status = st.running ? 'متصل' : 'آماده';
        });
      }
    } catch (_) {}
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    if (_connected) {
      // تست کانفیگ‌ها یک هستهٔ جدا می‌سازد و با تونل فعال قاطی می‌شود
      setState(() => _status = 'برای بروزرسانی اول اتصال را قطع کنید');
      return;
    }
    setState(() {
      _refreshing = true;
      _progress = 'دریافت کانفیگ‌های رایگان...';
    });
    try {
      final list = await _svc.refresh(onProgress: (m) {
        if (mounted) setState(() => _progress = m);
      });
      if (!mounted) return;
      setState(() {
        _configs = list;
        _refreshing = false;
        _progress = '';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _refreshing = false;
        _progress = '';
      });
    }
  }

  Future<void> _onConnectPressed() async {
    if (_connecting) return;
    if (_connected) {
      await _disconnect();
      return;
    }
    await _connect();
  }

  Future<void> _disconnect() async {
    setState(() => _status = 'در حال قطع...');
    try {
      await VpnChannel.stop();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _connected = false;
      _status = 'آماده';
    });
  }

  Future<void> _connect() async {
    if (_configs.isEmpty) await _refresh();
    if (!mounted) return;
    if (_configs.isEmpty) {
      setState(() => _status = 'کانفیگ رایگانی پیدا نشد؛ بروزرسانی را بزنید');
      return;
    }

    setState(() {
      _connecting = true;
      _status = 'در حال اتصال...';
    });

    try {
      final granted = await VpnChannel.prepare();
      if (!granted) {
        if (mounted) {
          setState(() {
            _connecting = false;
            _status = 'اجازهٔ اتصال VPN داده نشد';
          });
        }
        return;
      }

      final candidates = _configs.take(4).toList();
      for (final c in candidates) {
        String json;
        try {
          json = jsonEncode(XrayConfigBuilder.buildFull(
            c.link,
            enableFragment: AppSettings.instance.enableFragment,
            bypassDomestic: AppSettings.instance.bypassDomesticApps,
            rejectQuic: AppSettings.instance.rejectQuic,
          ));
        } catch (_) {
          continue;
        }

        unawaited(
            SecureStorageService.setLastVpnConfig(json).catchError((_) {}));

        try {
          await VpnChannel.stop();
        } catch (_) {}
        await Future.delayed(const Duration(milliseconds: 150));

        try {
          await VpnChannel.start(
            json,
            disallowedPackages:
                AppSettings.instance.getEffectiveDisallowedPackages(),
          );
        } catch (_) {
          continue;
        }

        var ok = false;
        for (var i = 0; i < 24; i++) {
          await Future.delayed(const Duration(milliseconds: 250));
          VpnStatus st;
          try {
            st = await VpnChannel.status();
          } catch (_) {
            break;
          }
          if (st.running) {
            ok = true;
            break;
          }
          if (st.error.isNotEmpty && i >= 8) break;
        }

        if (ok) {
          if (!mounted) return;
          setState(() {
            _connected = true;
            _connecting = false;
            _current = c;
            _status = 'متصل';
          });
          return;
        }
        try {
          await VpnChannel.stop();
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _connecting = false;
        _status = 'اتصال ناموفق بود؛ دکمهٔ بروزرسانی را بزنید';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _status = 'اتصال ناموفق بود';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final best = _configs.isNotEmpty ? _configs.first : null;
    final ping = _current?.bestPing ?? best?.bestPing ?? -1;
    final accent = _connected
        ? const Color(0xFF00E676)
        : (_connecting ? const Color(0xFFF59E0B) : const Color(0xFF00E5FF));

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF060B18),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF060B18), Color(0xFF0A1224)],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [Color(0xFF00F5FF), Color(0xFFA855F7)],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                              blurRadius: 14,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: const Icon(Icons.bolt_rounded,
                            color: Colors.white, size: 20),
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'Strong VPN Free',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: _onConnectPressed,
                          behavior: HitTestBehavior.opaque,
                          child: Semantics(
                            label: _connected
                                ? 'قطع اتصال'
                                : (_connecting ? 'در حال اتصال' : 'اتصال'),
                            button: true,
                            child: Container(
                              width: 154,
                              height: 154,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF0E1A2E),
                                border: Border.all(color: accent, width: 3),
                                boxShadow: [
                                  BoxShadow(
                                    color: accent.withValues(alpha: 0.45),
                                    blurRadius: 42,
                                    spreadRadius: 4,
                                  ),
                                ],
                              ),
                              child: Center(
                                child: _connecting
                                    ? SizedBox(
                                        width: 54,
                                        height: 54,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 3.5,
                                          color: accent,
                                        ),
                                      )
                                    : Icon(Icons.power_settings_new_rounded,
                                        size: 66, color: accent),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 26),
                        Text(
                          _status,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: accent,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_progress.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Text(
                              _progress,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 12.5, color: Color(0xFF8A96A6)),
                            ),
                          )
                        else
                          Text(
                            _configs.isEmpty
                                ? 'هنوز کانفیگی ذخیره نشده'
                                : '${_fa(_configs.length)} کانفیگ رایگان • پینگ ${ping > 0 ? '${_fa(ping)} ms' : '—'}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 12.5, color: Color(0xFF8A96A6)),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 26),
                  child: SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: OutlinedButton.icon(
                      onPressed: (_refreshing || _connecting) ? null : _refresh,
                      icon: _refreshing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2.2),
                            )
                          : const Icon(Icons.refresh_rounded),
                      label: Text(_refreshing ? 'در حال بروزرسانی...' : 'بروزرسانی'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: const Color(0xFF00E5FF).withValues(alpha: 0.4),
                        ),
                        backgroundColor: const Color(0xFF111B2E),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
