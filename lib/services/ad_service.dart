import 'dart:convert';

import 'package:http/http.dart' as http;

/// آگهی/اطلاعیهٔ رایگان که از سرور خوانده می‌شود (بدون نیاز به آپدیت اپ).
class AdBanner {
  final bool enabled;
  final String text;
  final String button;
  final String link;

  const AdBanner({
    this.enabled = false,
    this.text = '',
    this.button = '',
    this.link = '',
  });

  factory AdBanner.fromJson(Map<String, dynamic>? m) {
    if (m == null) return const AdBanner();
    return AdBanner(
      enabled: m['enabled'] == true,
      text: (m['text'] ?? '').toString().trim(),
      button: (m['button'] ?? '').toString().trim(),
      link: (m['link'] ?? '').toString().trim(),
    );
  }

  bool get isVisible => enabled && text.isNotEmpty;
}

class AdPopup {
  final bool enabled;
  final String id;
  final String title;
  final String body;
  final String button;
  final String link;

  const AdPopup({
    this.enabled = false,
    this.id = '',
    this.title = '',
    this.body = '',
    this.button = '',
    this.link = '',
  });

  factory AdPopup.fromJson(Map<String, dynamic>? m) {
    if (m == null) return const AdPopup();
    return AdPopup(
      enabled: m['enabled'] == true,
      id: (m['id'] ?? '').toString().trim(),
      title: (m['title'] ?? '').toString().trim(),
      body: (m['body'] ?? '').toString().trim(),
      button: (m['button'] ?? '').toString().trim(),
      link: (m['link'] ?? '').toString().trim(),
    );
  }

  bool get isVisible => enabled && id.isNotEmpty && body.isNotEmpty;
}

class AdNotice {
  final String id;
  final String title;
  final String body;
  final String link;

  const AdNotice({
    this.id = '',
    this.title = '',
    this.body = '',
    this.link = '',
  });

  factory AdNotice.fromJson(Map<String, dynamic> m) => AdNotice(
        id: (m['id'] ?? '').toString().trim(),
        title: (m['title'] ?? '').toString().trim(),
        body: (m['body'] ?? '').toString().trim(),
        link: (m['link'] ?? '').toString().trim(),
      );
}

/// تبلیغ اجباری: کاربر برای اتصال باید آن را ببیند و تایمر تمام شود.
class AdGate {
  final bool enabled;
  final String title;
  final String body;
  final String image;
  final String button;
  final String link;
  final int seconds;
  final int everyHours;

  const AdGate({
    this.enabled = false,
    this.title = '',
    this.body = '',
    this.image = '',
    this.button = '',
    this.link = '',
    this.seconds = 10,
    this.everyHours = 0,
  });

  factory AdGate.fromJson(Map<String, dynamic>? m) {
    if (m == null) return const AdGate();
    final secs = int.tryParse('${m['seconds'] ?? ''}') ?? 10;
    final every = int.tryParse('${m['every_hours'] ?? ''}') ?? 0;
    return AdGate(
      enabled: m['enabled'] == true,
      title: (m['title'] ?? '').toString().trim(),
      body: (m['body'] ?? '').toString().trim(),
      image: (m['image'] ?? '').toString().trim(),
      button: (m['button'] ?? '').toString().trim(),
      link: (m['link'] ?? '').toString().trim(),
      seconds: secs.clamp(1, 180),
      everyHours: every < 0 ? 0 : every,
    );
  }

  bool get isVisible => enabled && body.isNotEmpty;
}

class AdUpdate {
  final String minVersion;

  const AdUpdate({this.minVersion = ''});

  factory AdUpdate.fromJson(Map<String, dynamic>? m) {
    if (m == null) return const AdUpdate();
    return AdUpdate(minVersion: (m['min_version'] ?? '').toString().trim());
  }
}

class AdPayload {
  final AdBanner banner;
  final AdPopup popup;
  final List<AdNotice> notices;
  final AdGate gate;
  final AdUpdate update;

  const AdPayload({
    this.banner = const AdBanner(),
    this.popup = const AdPopup(),
    this.notices = const <AdNotice>[],
    this.gate = const AdGate(),
    this.update = const AdUpdate(),
  });

  static const AdPayload empty = AdPayload();

  factory AdPayload.fromJson(Map<String, dynamic> m) {
    final rawNotices = m['notices'];
    final notices = <AdNotice>[];
    if (rawNotices is List) {
      for (final it in rawNotices) {
        if (it is Map) {
          final n = AdNotice.fromJson(Map<String, dynamic>.from(it));
          if (n.id.isNotEmpty && n.body.isNotEmpty) notices.add(n);
        }
      }
    }
    return AdPayload(
      banner: AdBanner.fromJson(m['banner'] is Map
          ? Map<String, dynamic>.from(m['banner'] as Map)
          : null),
      popup: AdPopup.fromJson(m['popup'] is Map
          ? Map<String, dynamic>.from(m['popup'] as Map)
          : null),
      notices: notices,
      gate: AdGate.fromJson(
          m['gate'] is Map ? Map<String, dynamic>.from(m['gate'] as Map) : null),
      update: AdUpdate.fromJson(m['update'] is Map
          ? Map<String, dynamic>.from(m['update'] as Map)
          : null),
    );
  }
}

/// نسخهٔ منتشرشده در گیت‌هاب (برای اطلاع‌رسانی خودکار نسخهٔ جدید).
class AdRelease {
  final String version; // بدون v ابتدایی، مثل 1.3.0
  final String tag;
  final String notes;
  final String apkUrl;
  final String pageUrl;

  const AdRelease({
    this.version = '',
    this.tag = '',
    this.notes = '',
    this.apkUrl = '',
    this.pageUrl = '',
  });

  bool get hasApk => apkUrl.isNotEmpty;
}

/// خواندن تبلیغ‌های نسخهٔ رایگان از سرور (بدون هیچ دامنهٔ شخصی).
///
/// منابع به ترتیب امتحان می‌شوند تا اگر یکی در دسترس نبود، بعدی جواب بدهد.
class AdService {
  static const List<String> sources = <String>[
    'https://freeads2.yousof-janahi-006.workers.dev/ads.json',
    'https://raw.githubusercontent.com/y3fd/StrongVPN-Free/main/ads.json',
    'https://cdn.jsdelivr.net/gh/y3fd/StrongVPN-Free@main/ads.json',
  ];

  static const String repoApiBase = 'https://api.github.com/repos/y3fd/StrongVPN-Free';

  static Future<AdPayload?> fetch({Duration timeout = const Duration(seconds: 7)}) async {
    for (final url in sources) {
      try {
        final res = await http
            .get(Uri.parse(url), headers: const {'Cache-Control': 'no-cache'})
            .timeout(timeout);
        if (res.statusCode != 200) continue;
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is! Map) continue;
        return AdPayload.fromJson(Map<String, dynamic>.from(decoded));
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// آخرین نسخهٔ منتشرشده در گیت‌هاب (GitHub Releases).
  static Future<AdRelease?> fetchLatestRelease(
      {Duration timeout = const Duration(seconds: 8)}) async {
    try {
      final res = await http.get(
        Uri.parse('$repoApiBase/releases/latest'),
        headers: const {'Accept': 'application/vnd.github+json'},
      ).timeout(timeout);
      if (res.statusCode != 200) return null;
      final m = jsonDecode(utf8.decode(res.bodyBytes));
      if (m is! Map) return null;
      final tag = (m['tag_name'] ?? '').toString().trim();
      if (tag.isEmpty) return null;

      var apkUrl = '';
      final assets = m['assets'];
      if (assets is List) {
        // اولویت: arm64، سپس هر فایل APK
        for (final a in assets) {
          if (a is! Map) continue;
          final name = (a['name'] ?? '').toString();
          if (name.toLowerCase().endsWith('.apk') && name.toLowerCase().contains('arm64')) {
            apkUrl = (a['browser_download_url'] ?? '').toString();
            break;
          }
        }
        if (apkUrl.isEmpty) {
          for (final a in assets) {
            if (a is! Map) continue;
            final name = (a['name'] ?? '').toString();
            if (name.toLowerCase().endsWith('.apk')) {
              apkUrl = (a['browser_download_url'] ?? '').toString();
              break;
            }
          }
        }
      }

      return AdRelease(
        version: normalizeVersion(tag),
        tag: tag,
        notes: (m['body'] ?? '').toString().trim(),
        apkUrl: apkUrl,
        pageUrl: (m['html_url'] ?? '').toString().trim(),
      );
    } catch (_) {
      return null;
    }
  }

  /// "v1.3.0" یا "1.3.0+7" → "1.3.0"
  static String normalizeVersion(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    final plus = s.indexOf('+');
    if (plus >= 0) s = s.substring(0, plus);
    return s;
  }

  static List<int> _parts(String v) {
    final out = <int>[];
    for (final p in normalizeVersion(v).split('.')) {
      final n = int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), ''));
      out.add(n ?? 0);
    }
    while (out.length < 3) {
      out.add(0);
    }
    return out;
  }

  /// آیا [a] جدیدتر از [b] است؟
  static bool isNewer(String a, String b) {
    final pa = _parts(a);
    final pb = _parts(b);
    for (var i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) return pa[i] > pb[i];
    }
    return false;
  }
}
