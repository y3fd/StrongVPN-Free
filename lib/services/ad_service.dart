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

class AdPayload {
  final AdBanner banner;
  final AdPopup popup;
  final List<AdNotice> notices;

  const AdPayload({
    this.banner = const AdBanner(),
    this.popup = const AdPopup(),
    this.notices = const <AdNotice>[],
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
    );
  }
}

/// خواندن تبلیغ‌های نسخهٔ رایگان از سرور خودمان.
///
/// فایل JSON روی `https://hrms.strongdev.space/download/freeapp/ads.json`
/// قرار دارد و با پنل `https://hrms.strongdev.space/freeapp-admin/` ویرایش می‌شود.
class AdService {
  static const String adsUrl =
      'https://hrms.strongdev.space/download/freeapp/ads.json';

  static Future<AdPayload?> fetch({Duration timeout = const Duration(seconds: 9)}) async {
    try {
      final res = await http
          .get(Uri.parse(adsUrl), headers: const {'Cache-Control': 'no-cache'})
          .timeout(timeout);
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) return null;
      return AdPayload.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }
}
