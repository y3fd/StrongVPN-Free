import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Global application settings manager (Theme, Language, Speed display, Split Tunneling, Auto-Failover).
class AppSettings extends ChangeNotifier {
  static final AppSettings instance = AppSettings._();
  AppSettings._();

  /// Native window channel (Windows): syncs the title bar with the app theme.
  static const MethodChannel _windowChannel = MethodChannel('strongvpn/window');

  /// Tells the native window (Windows) to render its title bar dark or light.
  /// No-op on platforms without the native handler.
  static Future<void> syncWindowTheme(bool dark) async {
    // Fire-and-forget: must never block callers. In widget tests an unmocked
    // channel future never completes, so awaiting it would deadlock the test.
    _windowChannel.invokeMethod('setDarkTheme', dark).then((_) {}, onError: (_) {});
  }

  bool _isDarkMode = false;
  String _language = 'fa'; // 'fa' or 'en'
  bool _showSpeed = true;
  bool _autoFailover = false;
  bool _bypassDomesticApps = true;
  String _splitTunnelMode = 'bypass'; // 'bypass' (دور زدن) or 'only_selected' (فقط برنامه‌های انتخابی)
  List<String> _customBypassApps = [];
  List<String> _customOnlySelectedApps = [];
  bool _useRealHttpPing = true;
  String _fontSizeLevel = 'standard'; // 'small', 'standard', 'large'
  bool _enableFragment = false;
  bool _rejectQuic = true;
  bool _tunMode = false; // Windows: System Proxy mode is default (works without Admin/UAC)
  int _autoUpdateIntervalHours = 1; // 0 = disabled (manual), 1 (default), 3, 6, 12, 24

  bool get isDarkMode => _isDarkMode;
  String get language => _language;
  bool get isPersian => _language == 'fa';
  bool get showSpeed => _showSpeed;
  bool get autoFailover => _autoFailover;
  bool get bypassDomesticApps => _bypassDomesticApps;
  String get splitTunnelMode => _splitTunnelMode;
  bool get isSplitTunnelOnlySelected => _splitTunnelMode == 'only_selected';
  List<String> get customBypassApps => List.unmodifiable(_customBypassApps);
  List<String> get customOnlySelectedApps => List.unmodifiable(_customOnlySelectedApps);
  bool get useRealHttpPing => _useRealHttpPing;
  String get fontSizeLevel => _fontSizeLevel;
  bool get enableFragment => _enableFragment;
  bool get rejectQuic => _rejectQuic;
  bool get tunMode => _tunMode;
  int get autoUpdateIntervalHours => _autoUpdateIntervalHours;

  double get fontSizeMultiplier {
    switch (_fontSizeLevel) {
      case 'small':
        return 0.88;
      case 'large':
        return 1.15;
      case 'standard':
      default:
        return 1.0;
    }
  }

  // Well-known Iranian banking, telecom, taxi and service apps to bypass
  static const List<String> domesticIranianPackages = [
    // Banking & Financial
    'ir.resalat.mb',
    'com.bmi.bam',
    'com.tejaratbank.mbt',
    'ir.bankmellat.mobilebank',
    'com.parsianbank.mobile',
    'com.samanpr.mobilebank',
    'ir.sep.mobile',
    'com.bki.mobilebank',
    'ir.gardeshgari.mobile',
    'com.ayandeh.keylid',
    'com.asanpardakht',
    'com.bpi.mobilebank',
    'ir.mizban.ap',
    'com.sadadpsp.eva',
    'ir.shaparak.mobile',
    'com.tosan.shahr',
    'ir.saderat.mobilebank',
    'com.sinabank.mbank',
    'ir.postbank.mbank',
    'ir.refah.mobilebank',
    'com.karafarin.mobilebank',
    'com.fanap.pod',
    'com.blubank',
    // Transportation & Navigation
    'cab.snapp.passenger',
    'com.tapsi.passenger',
    'com.neshan.maps',
    'ir.balad.navigation',
    // Marketplace & Telecom & Services
    'ir.divar',
    'com.rubika',
    'com.digikala',
    'ir.bazaar',
    'ir.myket',
    'com.torob',
    'ir.mci.ecareapp',
    'com.mtnirancell.myirancell',
    'ir.rightel.myrightel',
  ];

  /// Popular international apps for quick-selection in only_selected mode
  static const List<String> popularProxyPackages = [
    'org.telegram.messenger',
    'org.telegram.plus',
    'org.thunderdog.challegram',
    'com.instagram.android',
    'com.whatsapp',
    'com.whatsapp.w4b',
    'com.google.android.youtube',
    'com.twitter.android',
    'com.android.chrome',
    'org.mozilla.firefox',
  ];

  /// Get the list of packages that should bypass the VPN tunnel (Bypass mode)
  List<String> getEffectiveDisallowedPackages() {
    if (_splitTunnelMode == 'only_selected') {
      return const [];
    }
    final set = <String>{};
    if (_bypassDomesticApps) {
      set.addAll(domesticIranianPackages);
    }
    set.addAll(_customBypassApps);
    return set.toList();
  }

  /// Get the list of packages that should exclusively route through VPN (Only-Selected mode)
  List<String> getEffectiveAllowedPackages() {
    if (_splitTunnelMode == 'only_selected') {
      return List.unmodifiable(_customOnlySelectedApps);
    }
    return const [];
  }

  /// Combined parameters for VpnChannel start invocation
  Map<String, dynamic> getSplitTunnelParameters() {
    if (_splitTunnelMode == 'only_selected') {
      return {
        'splitTunnelMode': 'only_selected',
        'allowedPackages': List<String>.from(_customOnlySelectedApps),
        'disallowedPackages': <String>[],
      };
    } else {
      return {
        'splitTunnelMode': 'bypass',
        'allowedPackages': <String>[],
        'disallowedPackages': getEffectiveDisallowedPackages(),
      };
    }
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _isDarkMode = prefs.getBool('is_dark_mode') ?? false;
    _language = prefs.getString('app_language') ?? 'fa';
    _showSpeed = prefs.getBool('show_speed_stats') ?? true;
    _autoFailover = prefs.getBool('auto_failover') ?? true;
    _bypassDomesticApps = prefs.getBool('bypass_domestic_apps') ?? true;
    _splitTunnelMode = prefs.getString('split_tunnel_mode') ?? 'bypass';
    _customBypassApps = prefs.getStringList('custom_bypass_apps') ?? [];
    _customOnlySelectedApps = prefs.getStringList('custom_only_selected_apps') ?? [];
    _useRealHttpPing = prefs.getBool('use_real_http_ping') ?? true;
    _fontSizeLevel = prefs.getString('font_size_level') ?? 'standard';
    _enableFragment = prefs.getBool('enable_fragment') ?? false;
    _rejectQuic = prefs.getBool('reject_quic') ?? true;
    _tunMode = prefs.getBool('tun_mode') ?? false;
    _autoUpdateIntervalHours = prefs.getInt('auto_update_sub_interval_hours') ?? 1;
    notifyListeners();
    await syncWindowTheme(_isDarkMode);
  }

  Future<void> setDarkMode(bool dark) async {
    if (_isDarkMode == dark) return;
    _isDarkMode = dark;
    notifyListeners();
    await syncWindowTheme(dark);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_dark_mode', dark);
  }

  Future<void> setLanguage(String lang) async {
    if (_language == lang) return;
    _language = lang;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_language', lang);
  }

  Future<void> setShowSpeed(bool show) async {
    if (_showSpeed == show) return;
    _showSpeed = show;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('show_speed_stats', show);
  }

  Future<void> setAutoFailover(bool enabled) async {
    if (_autoFailover == enabled) return;
    _autoFailover = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('auto_failover', enabled);
  }

  Future<void> setBypassDomesticApps(bool bypass) async {
    if (_bypassDomesticApps == bypass) return;
    _bypassDomesticApps = bypass;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('bypass_domestic_apps', bypass);
  }

  Future<void> setSplitTunnelMode(String mode) async {
    if (_splitTunnelMode == mode) return;
    _splitTunnelMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('split_tunnel_mode', mode);
  }

  Future<void> toggleCustomBypassApp(String packageName) async {
    if (_customBypassApps.contains(packageName)) {
      _customBypassApps.remove(packageName);
    } else {
      _customBypassApps.add(packageName);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('custom_bypass_apps', _customBypassApps);
  }

  Future<void> toggleCustomOnlySelectedApp(String packageName) async {
    if (_customOnlySelectedApps.contains(packageName)) {
      _customOnlySelectedApps.remove(packageName);
    } else {
      _customOnlySelectedApps.add(packageName);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('custom_only_selected_apps', _customOnlySelectedApps);
  }

  Future<void> setCustomOnlySelectedApps(List<String> packages) async {
    _customOnlySelectedApps = List.from(packages);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('custom_only_selected_apps', _customOnlySelectedApps);
  }

  Future<void> setUseRealHttpPing(bool use) async {
    if (_useRealHttpPing == use) return;
    _useRealHttpPing = use;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('use_real_http_ping', use);
  }

  Future<void> setFontSizeLevel(String level) async {
    if (_fontSizeLevel == level) return;
    _fontSizeLevel = level;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('font_size_level', level);
  }

  Future<void> setEnableFragment(bool enable) async {
    if (_enableFragment == enable) return;
    _enableFragment = enable;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enable_fragment', enable);
  }

  Future<void> setRejectQuic(bool reject) async {
    if (_rejectQuic == reject) return;
    _rejectQuic = reject;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('reject_quic', reject);
  }

  Future<void> setTunMode(bool tun) async {
    if (_tunMode == tun) return;
    _tunMode = tun;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('tun_mode', tun);
  }

  Future<void> setAutoUpdateIntervalHours(int hours) async {
    if (_autoUpdateIntervalHours == hours) return;
    _autoUpdateIntervalHours = hours;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('auto_update_sub_interval_hours', hours);
  }
}
