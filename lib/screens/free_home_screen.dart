import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/ad_service.dart';
import '../services/app_settings.dart';
import '../services/free_config_service.dart';
import '../services/secure_storage_service.dart';
import '../services/vpn_channel.dart';
import '../services/xray_config_builder.dart';
import '../widgets/ad_gate_dialog.dart';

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
  String _exitIp = '';
  String _exitCountry = '';
  String _exitCity = '';
  String _exitCc = '';
  bool _geoLoading = false;
  Timer? _ticker;
  AdPayload? _ads;
  Timer? _adTimer;
  Set<String> _seenNotices = <String>{};
  bool _popupShown = false;
  bool _gateBusy = false;
  DateTime? _gateLastOk;
  bool _updateBusy = false;
  DateTime? _updateCheckedAt;
  String _appVersion = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _adTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncStatus();
      unawaited(_loadAds());
      unawaited(_checkForUpdate());
    }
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
    await _loadSeen();
    _gateLastOk = await _loadGateLastOk();
    unawaited(_loadAds());
    unawaited(_checkForUpdate());
    _adTimer?.cancel();
    _adTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      unawaited(_loadAds());
    });
  }

  Future<void> _loadSeen() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _seenNotices = (sp.getStringList('ad_seen_notices') ?? const <String>[]).toSet();
    } catch (_) {}
  }

  Future<void> _saveSeen() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList('ad_seen_notices', _seenNotices.toList());
    } catch (_) {}
  }

  /// دریافت آگهی‌ها از سرور: بنر + پنجره + نوتیفیکیشن جدید.
  Future<void> _loadAds() async {
    final payload = await AdService.fetch();
    if (payload == null || !mounted) return;
    setState(() => _ads = payload);

    var dirty = false;
    for (final n in payload.notices) {
      if (_seenNotices.contains(n.id)) continue;
      _seenNotices.add(n.id);
      dirty = true;
      final numId = int.tryParse(n.id.replaceAll(RegExp(r'[^0-9]'), '')) ?? 2001;
      unawaited(VpnChannel.showSystemNotification(
        title: n.title,
        body: n.body,
        link: n.link,
        id: numId,
      ));
    }
    if (dirty) {
      // فقط ۳۰ شناسهٔ آخر نگه داشته می‌شود
      if (_seenNotices.length > 30) {
        final list = _seenNotices.toList();
        _seenNotices = list.sublist(list.length - 30).toSet();
      }
      await _saveSeen();
    }

    final popup = payload.popup;
    if (!_popupShown && popup.isVisible) {
      _popupShown = true;
      _showPopup(popup);
    }
  }

  void _showPopup(AdPopup popup) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF0E1A2E),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            popup.title.isEmpty ? 'Strong VPN Free' : popup.title,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Text(
              popup.body,
              style: const TextStyle(color: Color(0xFFCBD5E1), height: 1.8),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('بستن', style: TextStyle(color: Color(0xFF8A96A6))),
            ),
            if (popup.link.isNotEmpty)
              TextButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  unawaited(VpnChannel.openUrl(popup.link));
                },
                child: Text(
                  popup.button.isEmpty ? 'مشاهده' : popup.button,
                  style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// نمایش لوکیشن و IP خروجی بعد از اتصال
  Widget _geoWidget() {
    final flag = _flagEmoji(_exitCc);
    final place = [
      if (_exitCountry.isNotEmpty) _exitCountry,
      if (_exitCity.isNotEmpty) _exitCity,
    ].join(' · ');

    String label;
    if (_geoLoading) {
      label = 'در حال تشخیص موقعیت...';
    } else if (_exitIp.isEmpty) {
      label = 'موقعیت خروجی مشخص نشد';
    } else {
      label = place.isEmpty ? 'خروجی' : place;
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 28),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: const Color(0xFF0E1A2E),
        border: Border.all(color: const Color(0xFF00E676).withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (flag.isNotEmpty) ...[
            Text(flag, style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white),
                ),
                if (_exitIp.isNotEmpty)
                  Text(
                    'IP: $_exitIp',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF8A96A6)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bannerWidget(AdBanner b) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: GestureDetector(
        onTap: b.link.isEmpty ? null : () => unawaited(VpnChannel.openUrl(b.link)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: const LinearGradient(
              colors: [Color(0xFF12203A), Color(0xFF0E2A33)],
            ),
            border: Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              const Icon(Icons.campaign_rounded, color: Color(0xFF00E5FF), size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  b.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.6),
                ),
              ),
              if (b.link.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  b.button.isEmpty ? 'مشاهده' : b.button,
                  style: const TextStyle(
                      color: Color(0xFF00E5FF), fontSize: 12.5, fontWeight: FontWeight.bold),
                ),
              ],
            ],
          ),
        ),
      ),
    );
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

  /// پرچم یونیکد از کد دو حرفی کشور
  String _flagEmoji(String cc) {
    final code = cc.trim().toUpperCase();
    if (code.length != 2) return '';
    const base = 0x1F1E6;
    final a = code.codeUnitAt(0) - 0x41;
    final b = code.codeUnitAt(1) - 0x41;
    if (a < 0 || a > 25 || b < 0 || b > 25) return '';
    return String.fromCharCodes([base + a, base + b]);
  }

  /// تشخیص IP و موقعیت خروجی از داخل تونلِ کانفیگ متصل‌شده
  Future<void> _detectGeo(String cfgJson) async {
    if (!mounted) return;
    setState(() {
      _geoLoading = true;
      _exitIp = '';
      _exitCountry = '';
      _exitCity = '';
      _exitCc = '';
    });

    String ip = '';
    String country = '';
    String city = '';
    String cc = '';

    // ۱) ipwho.is (HTTPS, شامل شهر و کد کشور)
    final body1 = await VpnChannel.fetchThroughConfig(
        cfgJson, 'https://ipwho.is/');
    if (body1 != null) {
      try {
        final m = jsonDecode(body1) as Map<String, dynamic>;
        if (m['success'] != false) {
          ip = (m['ip'] ?? '').toString();
          country = (m['country'] ?? '').toString();
          city = (m['city'] ?? '').toString();
          cc = (m['country_code'] ?? '').toString();
        }
      } catch (_) {}
    }

    // ۲) پشتیبان: api.myip.com
    if (ip.isEmpty) {
      final body2 = await VpnChannel.fetchThroughConfig(
          cfgJson, 'https://api.myip.com');
      if (body2 != null) {
        try {
          final m = jsonDecode(body2) as Map<String, dynamic>;
          ip = (m['ip'] ?? '').toString();
          country = (m['country'] ?? '').toString();
          cc = (m['cc'] ?? '').toString();
        } catch (_) {}
      }
    }

    if (!mounted) return;
    setState(() {
      _geoLoading = false;
      _exitIp = ip;
      _exitCountry = country;
      _exitCity = city;
      _exitCc = cc;
    });
  }

  Future<void> _onConnectPressed() async {
    if (_connecting) return;
    if (_connected) {
      await _disconnect();
      return;
    }
    if (_ads == null) {
      final payload = await AdService.fetch();
      if (payload != null && mounted) setState(() => _ads = payload);
    }
    final gate = _ads?.gate;
    if (gate != null && gate.isVisible) {
      final satisfied = await _gateSatisfied(gate);
      if (!satisfied) {
        await _runGateAndConnect(gate);
        return;
      }
    }
    await _connect();
  }

  // ---------- تبلیغ اجباری با تایمر (Gate) ----------

  static const String _gateLastOkKey = 'free_gate_last_ok';

  Future<DateTime?> _loadGateLastOk() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final ms = sp.getInt(_gateLastOkKey) ?? 0;
      if (ms <= 0) return null;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveGateLastOk() async {
    final now = DateTime.now();
    _gateLastOk = now;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt(_gateLastOkKey, now.millisecondsSinceEpoch);
    } catch (_) {}
  }

  Future<bool> _gateSatisfied(AdGate gate) async {
    if (gate.everyHours <= 0) return false; // هر بار اتصال
    final last = _gateLastOk ?? await _loadGateLastOk();
    if (last == null) return false;
    return DateTime.now().difference(last).inMinutes < gate.everyHours * 60;
  }

  Future<void> _runGateAndConnect(AdGate gate) async {
    if (_gateBusy) return;
    _gateBusy = true;
    try {
      final proceed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AdGateDialog(gate: gate),
        ),
      );
      if (proceed == true) {
        await _saveGateLastOk();
        if (!mounted) return;
        await _connect();
      }
    } finally {
      _gateBusy = false;
    }
  }

  // ---------- بررسی نسخهٔ جدید از GitHub Releases ----------

  Future<void> _checkForUpdate() async {
    if (_updateBusy) return;
    final last = _updateCheckedAt;
    if (last != null && DateTime.now().difference(last).inMinutes < 30) return;
    _updateBusy = true;
    _updateCheckedAt = DateTime.now();
    try {
      final rel = await AdService.fetchLatestRelease();
      if (rel == null) return;
      var current = _appVersion;
      if (current.isEmpty) {
        try {
          final info = await PackageInfo.fromPlatform();
          current = info.version;
          _appVersion = current;
        } catch (_) {}
      }
      if (current.isEmpty) return;
      if (!AdService.isNewer(rel.version, current)) return;
      if (!mounted) return;
      final ads = _ads ?? await AdService.fetch();
      final minV = ads?.update.minVersion ?? '';
      final forced = minV.isNotEmpty && AdService.isNewer(minV, current);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: !forced,
        builder: (ctx) => PopScope(
          canPop: !forced,
          child: AppUpdateDialog(
            release: rel,
            currentVersion: current,
            forced: forced,
          ),
        ),
      );
    } catch (_) {
      // بی‌صدا نادیده گرفته می‌شود؛ اتصال کاربر نباید به این وابسته باشد
    } finally {
      _updateBusy = false;
    }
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
      _exitIp = '';
      _exitCountry = '';
      _exitCity = '';
      _exitCc = '';
      _geoLoading = false;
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
          unawaited(_detectGeo(json));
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
                if (_ads?.banner.isVisible == true)
                  _bannerWidget(_ads!.banner),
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
                        if (_connected) _geoWidget(),
                        if (_connected) const SizedBox(height: 10),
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
