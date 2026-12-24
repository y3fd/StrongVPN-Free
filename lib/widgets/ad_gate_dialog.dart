import 'dart:async';

import 'package:flutter/material.dart';

import '../services/ad_service.dart';
import '../services/vpn_channel.dart';

String faDigits(Object? v) {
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

/// تبلیغ اجباری با تایمر: تا تمام‌شدن شمارش، دکمهٔ «اتصال» قفل است.
class AdGateDialog extends StatefulWidget {
  const AdGateDialog({super.key, required this.gate});

  final AdGate gate;

  @override
  State<AdGateDialog> createState() => _AdGateDialogState();
}

class _AdGateDialogState extends State<AdGateDialog> {
  late int _remaining;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _remaining = widget.gate.seconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_remaining <= 1) {
        t.cancel();
        setState(() => _remaining = 0);
      } else {
        setState(() => _remaining -= 1);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.gate;
    final total = g.seconds <= 0 ? 1 : g.seconds;
    final done = _remaining <= 0;
    final progress = (total - _remaining) / total;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: const Color(0xFF0E1A2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.campaign_rounded,
                        color: Color(0xFF00E5FF), size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        g.title.isEmpty ? 'پیام تبلیغاتی' : g.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (g.image.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.network(
                      g.image,
                      height: 150,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                if (g.image.isNotEmpty) const SizedBox(height: 12),
                Text(
                  g.body,
                  style: const TextStyle(
                      color: Color(0xFFCBD5E1), fontSize: 13.5, height: 1.9),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: progress.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: const Color(0xFF16233A),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      done ? const Color(0xFF00E676) : const Color(0xFF00E5FF),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  done
                      ? 'تایمر تمام شد؛ حالا می‌توانید وصل شوید'
                      : '${faDigits(_remaining)} ثانیه تا فعال شدن دکمهٔ اتصال',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: done
                        ? const Color(0xFF00E676)
                        : const Color(0xFF8A96A6),
                  ),
                ),
                if (g.link.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () => unawaited(VpnChannel.openUrl(g.link)),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(g.button.isEmpty ? 'مشاهده' : g.button),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF00E5FF),
                      side: BorderSide(
                        color: const Color(0xFF00E5FF).withValues(alpha: 0.45),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed:
                        done ? () => Navigator.of(context).pop(true) : null,
                    icon: const Icon(Icons.power_settings_new_rounded),
                    label: Text(done
                        ? 'اتصال'
                        : 'لطفاً صبر کنید (${faDigits(_remaining)})'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF00E676),
                      foregroundColor: const Color(0xFF04220F),
                      disabledBackgroundColor: const Color(0xFF1B2A44),
                      disabledForegroundColor: const Color(0xFF7C8AA3),
                      textStyle: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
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

/// پیام نسخهٔ جدید (خوانده‌شده از GitHub Releases).
class AppUpdateDialog extends StatelessWidget {
  const AppUpdateDialog({
    super.key,
    required this.release,
    required this.currentVersion,
    this.forced = false,
  });

  final AdRelease release;
  final String currentVersion;
  final bool forced;

  @override
  Widget build(BuildContext context) {
    final url = release.apkUrl.isNotEmpty ? release.apkUrl : release.pageUrl;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: const Color(0xFF0E1A2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.system_update_rounded,
                color: Color(0xFF00E5FF), size: 22),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'نسخهٔ جدید موجود است',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'نسخهٔ شما: ${faDigits(currentVersion)}  →  نسخهٔ جدید: ${faDigits(release.version)}',
                style: const TextStyle(
                    color: Color(0xFF00E676),
                    fontSize: 13,
                    fontWeight: FontWeight.bold),
              ),
              if (release.notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  release.notes,
                  style: const TextStyle(
                      color: Color(0xFFCBD5E1), fontSize: 13, height: 1.9),
                ),
              ],
              if (forced) ...[
                const SizedBox(height: 12),
                const Text(
                  'این بروزرسانی الزامی است؛ برای ادامهٔ استفاده باید نسخهٔ جدید را نصب کنید.',
                  style: TextStyle(
                      color: Color(0xFFF59E0B),
                      fontSize: 12.5,
                      height: 1.8),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (!forced)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('بعداً',
                  style: TextStyle(color: Color(0xFF8A96A6))),
            ),
          if (url.isNotEmpty)
            TextButton(
              onPressed: () {
                unawaited(VpnChannel.openUrl(url));
                if (!forced) Navigator.of(context).pop();
              },
              child: const Text(
                'دانلود و نصب',
                style: TextStyle(
                    color: Color(0xFF00E5FF), fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}
