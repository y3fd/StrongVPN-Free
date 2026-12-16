import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import '../models/subscription_info.dart';
import '../services/app_settings.dart';
import '../services/vpn_channel.dart';
import '../utils/app_strings.dart';
import '../utils/app_theme.dart';
import 'profile_tab.dart';
import 'split_tunneling_screen.dart';
import '../models/app_announcement.dart';
import '../services/panel_api_service.dart';
import '../widgets/announcement_bell_icon.dart';
import '../utils/shamsi_date.dart';


class SettingsTab extends StatefulWidget {
  final SubscriptionInfo subscription;
  final String phone;
  final VoidCallback? onBack;

  const SettingsTab({
    super.key,
    required this.subscription,
    required this.phone,
    this.onBack,
  });

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  bool _checkingUpdate = false;


  Future<void> _showAnnouncementsDialog() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(
        child: CircularProgressIndicator(color: Color(0xFFF59E0B)),
      ),
    );

    AppAnnouncement? ann;
    try {
      ann = await PanelApiService.fetchAnnouncement();
    } catch (_) {}

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // dismiss loading

    final isDark = AppSettings.instance.isDarkMode;
    final hasActive = ann != null && (ann.active || ann.message.isNotEmpty);

    showDialog(
      context: context,
      builder: (ctx) {
        return Directionality(
          textDirection: AppSettings.instance.isPersian ? TextDirection.rtl : TextDirection.ltr,
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0D1527) : Colors.white,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: (hasActive ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8)).withValues(alpha: 0.5),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (hasActive ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8)).withValues(alpha: 0.2),
                    blurRadius: 30,
                    spreadRadius: 2,
                  ),
                ],
              ),
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (hasActive ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8)).withValues(alpha: 0.15),
                      border: Border.all(
                        color: (hasActive ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8)).withValues(alpha: 0.6),
                        width: 2,
                      ),
                    ),
                    child: Center(
                      child: AnnouncementBellIcon(
                        size: 28,
                        color: hasActive ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    hasActive ? ann!.title : AppStrings.tr('پیام‌ها و اعلان‌ها', 'Announcements'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    hasActive
                        ? ann!.message
                        : AppStrings.tr(
                            'در حال حاضر هیچ پیام یا اعلان خوانده‌نشده‌ای وجود ندارد.\nتمامی سرورها در وضعیت مطلوب و پایدار قرار دارند.',
                            'No new announcements at this time.\nAll network connections are running stably.',
                          ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                      fontSize: 13.5,
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: hasActive ? const Color(0xFFF59E0B) : const Color(0xFF38BDF8),
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: Text(
                        AppStrings.tr('متوجه شدم', 'Got it'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _checkForUpdate() async {
    setState(() => _checkingUpdate = true);
    try {
      final announcement = await PanelApiService.fetchAnnouncement();
      if (!mounted) return;
      if (announcement != null && announcement.active && announcement.type == 'update') {
        _showUpdateDialog(announcement);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppSettings.instance.isPersian
                  ? 'شما از آخرین نسخه Strong VPN (${PanelApiService.currentAppVersion}) استفاده می‌کنید ✅'
                  : 'You are using the latest version of Strong VPN (${PanelApiService.currentAppVersion}) ✅',
              style: const TextStyle(fontFamily: 'Arad'),
            ),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppSettings.instance.isPersian
                ? 'نسخه فعال: ${PanelApiService.currentAppVersion}'
                : 'Current version: ${PanelApiService.currentAppVersion}',
            style: const TextStyle(fontFamily: 'Arad'),
          ),
          backgroundColor: AppColors.card,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  void _showUpdateDialog(AppAnnouncement ann) {
    final isFa = AppSettings.instance.isPersian;
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: isFa ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          backgroundColor: AppColors.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.system_update_rounded, color: Color(0xFF10B981)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ann.title.isNotEmpty ? ann.title : 'نسخه جدید Strong VPN',
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 16),
                ),
              ),
            ],
          ),
          content: Text(
            ann.message,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(AppStrings.tr('بعداً', 'Later'), style: TextStyle(color: AppColors.textSecondary)),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                if (ann.actionUrl.isNotEmpty) {
                  VpnChannel.openUrl(ann.actionUrl);
                }
              },
              style: FilledButton.styleFrom(backgroundColor: AppColors.accent),
              child: Text(
                ann.actionText.isNotEmpty ? ann.actionText : AppStrings.tr('دانلود و بروزرسانی', 'Download Update'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    final isFa = settings.isPersian;

    return Directionality(
      textDirection: isFa ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.bg,
          elevation: 0,
          leading: widget.onBack != null
              ? IconButton(
                  tooltip: AppStrings.tr('بازگشت', 'Back'),
                  icon: Icon(
                    isFa ? Icons.arrow_back_ios_new_rounded : Icons.arrow_back_ios_rounded,
                    color: AppColors.textPrimary,
                    size: 18,
                  ),
                  onPressed: widget.onBack,
                )
              : null,
          centerTitle: true,
          title: Text(
            AppStrings.tr('تنظیمات', 'Settings'),
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            children: [
              _buildAppInfoCard(),

              // Battery & Background Stability
              if (Platform.isAndroid) ...[
                const SizedBox(height: 18),
                _buildSectionTitle(AppStrings.tr('پایداری اتصال و باتری', 'Stability & Battery')),
                const SizedBox(height: 10),
                _buildBatteryOptimizationTile(),
              ],

              const SizedBox(height: 18),

              // Network Speeds Display Section
              _buildSectionTitle(AppStrings.tr('نمایش و سرعت شبکه', 'Network & Display')),
              const SizedBox(height: 10),
              _buildSwitchTile(
                title: AppStrings.tr('نمایش سرعت دانلود و آپلود', 'Show Download & Upload Speed'),
                subtitle: AppStrings.tr(
                  'نمایش سرعت لحظه‌ای شبکه در صفحه اصلی برنامه',
                  'Display real-time transfer speeds on Home dashboard',
                ),
                value: settings.showSpeed,
                onChanged: (val) async {
                  await settings.setShowSpeed(val);
                  setState(() {});
                },
                icon: Icons.speed_rounded,
              ),

              const SizedBox(height: 18),
              // Tunneling and Smart Routing Section
              _buildSectionTitle(AppStrings.tr('تونل‌بندی و هوشمندی شبکه', 'Tunneling & Smart Routing')),
              const SizedBox(height: 10),

              // Windows TUN Mode Switch
              if (Platform.isWindows) ...[
                _buildSwitchTile(
                  title: AppStrings.tr('حالت تونل سراسری (TUN)', 'Full-System Tunnel (TUN)'),
                  subtitle: AppStrings.tr(
                    'اتصال همه برنامه‌های ویندوز از طریق تونل امن بدون نیاز به تنظیم پروکسی',
                    'Route all Windows apps through the secure tunnel (no proxy setup needed)',
                  ),
                  value: settings.tunMode,
                  onChanged: (val) async {
                    await settings.setTunMode(val);
                    setState(() {});
                  },
                  icon: Icons.lan_rounded,
                ),
                const SizedBox(height: 8),
              ],

              // Split Tunneling Nav Tile
              _buildNavTile(
                title: AppStrings.tr('تونل‌بندی برنامه‌ها (Split Tunneling)', 'Split Tunneling'),
                value: settings.bypassDomesticApps
                    ? AppStrings.tr('فعال (برنامه‌های بانکی)', 'Active (Bypass Banks)')
                    : AppStrings.tr('سفارشی', 'Custom'),
                icon: Icons.call_split_rounded,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SplitTunnelingScreen()),
                  );
                },
              ),
              const SizedBox(height: 8),

              // Auto Failover Switch Tile
              _buildSwitchTile(
                title: AppStrings.tr('سوئیچ هوشمند در قطعی (Auto-Failover)', 'Smart Auto-Failover'),
                subtitle: AppStrings.tr(
                  'انتقال خودکار به بهترین سرور در صورت فیلتر شدن یا اختلال سرور فعلی',
                  'Automatically switch to best server if current server gets blocked',
                ),
                value: settings.autoFailover,
                onChanged: (val) async {
                  await settings.setAutoFailover(val);
                  setState(() {});
                },
                icon: Icons.alt_route_rounded,
              ),
              const SizedBox(height: 8),

              // Real HTTP Ping Switch Tile
              _buildSwitchTile(
                title: AppStrings.tr('پینگ واقعی اینترنت (HTTP 204)', 'Real HTTP Ping (204)'),
                subtitle: AppStrings.tr(
                  'تست دسترسی واقعی به اینترنت آزاد به جای پینگ ساده پورت',
                  'Test actual internet throughput instead of raw TCP port handshake',
                ),
                value: settings.useRealHttpPing,
                onChanged: (val) async {
                  await settings.setUseRealHttpPing(val);
                  setState(() {});
                },
                icon: Icons.public_rounded,
              ),
              const SizedBox(height: 8),

              // Reject QUIC Switch Tile
              _buildSwitchTile(
                title: AppStrings.tr('مسدودسازی ترافیک ناپایدار QUIC (UDP 443)', 'Block Unstable QUIC (UDP 443)'),
                subtitle: AppStrings.tr(
                  'رفع کندی و قطعی ویدیوهای اینستاگرام و یوتیوب با سوییچ آنی به پروتکل TCP',
                  'Instant HTTP/2 fallback for uninterrupted Instagram and YouTube streaming',
                ),
                value: settings.rejectQuic,
                onChanged: (val) async {
                  await settings.setRejectQuic(val);
                  setState(() {});
                },
                icon: Icons.flash_on_rounded,
              ),
              const SizedBox(height: 8),

              // TLS Fragment Switch Tile
              _buildSwitchTile(
                title: AppStrings.tr('ضد فیلترینگ شدید (TLS Fragment)', 'Aggressive Anti-DPI (TLS Fragment)'),
                subtitle: AppStrings.tr(
                  'خرد کردن پکت‌های هندشیک TLS جهت دور زدن فیلترینگ سخت‌گیرانه دکل‌های موبایل',
                  'Split TLS handshake packets to bypass aggressive ISP DPI inspection',
                ),
                value: settings.enableFragment,
                onChanged: (val) async {
                  await settings.setEnableFragment(val);
                  setState(() {});
                },
                icon: Icons.auto_fix_high_rounded,
              ),

              const SizedBox(height: 18),
              // Appearance and Language Section
              _buildSectionTitle(AppStrings.tr('شخصی‌سازی و زبان', 'Appearance & Language')),
              const SizedBox(height: 10),

              // Dark / Light Theme Tile
              _buildNavTile(
                title: AppStrings.tr('تم برنامه', 'App Theme'),
                value: settings.isDarkMode
                    ? AppStrings.tr('حالت تیره (Dark)', 'Dark Mode')
                    : AppStrings.tr('حالت روشن (Light)', 'Light Mode'),
                icon: settings.isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                onTap: () => _showThemeDialog(context),
              ),
              const SizedBox(height: 8),

              // Language Tile
              _buildNavTile(
                title: AppStrings.tr('زبان', 'Language'),
                value: isFa ? 'فارسی' : 'English',
                icon: Icons.language_rounded,
                onTap: () => _showLanguageDialog(context),
              ),
              const SizedBox(height: 8),

              // Font Size Tile
              _buildNavTile(
                title: AppStrings.tr('اندازه قلم (فونت)', 'Font Size'),
                value: _getFontSizeLabel(settings.fontSizeLevel),
                icon: Icons.format_size_rounded,
                onTap: () => _showFontSizeDialog(context),
              ),

              const SizedBox(height: 18),
              // User Account Section
              _buildSectionTitle(AppStrings.tr('حساب کاربری', 'User Account')),
              const SizedBox(height: 10),
              _buildAccountTile(),
              const SizedBox(height: 24),
              Center(
                child: Column(
                  children: [
                    Text(
                      'Strong VPN v${isFa ? ShamsiDate.toPersianDigits(PanelApiService.currentAppVersion) : PanelApiService.currentAppVersion} (Build ${isFa ? ShamsiDate.toPersianDigits("11") : "11"})',
                      style: TextStyle(
                        color: AppColors.textSecondary.withValues(alpha: 0.8),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      AppStrings.tr('طراحی شده با استانداردهای امنیتی بالا', 'Designed with high security standards'),
                      style: TextStyle(
                        color: AppColors.textSecondary.withValues(alpha: 0.5),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Align(
      alignment: AppSettings.instance.isPersian ? Alignment.centerRight : Alignment.centerLeft,
      child: Text(
        title,
        style: TextStyle(
          color: AppColors.textSecondary,
          fontSize: 12.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildAppInfoCard() {
    final isFa = AppSettings.instance.isPersian;
    final ver = PanelApiService.currentAppVersion;
    final versionDisplay = isFa ? ShamsiDate.toPersianDigits(ver) : ver;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF10D876).withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF10D876).withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.accent,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.shield_rounded, color: Colors.white, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Strong VPN',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      AppStrings.tr('کلاینت اختصاصی ضد فیلترینگ', 'Secured Anti-DPI Client'),
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              // Prominent Version Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF10D876).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF10D876).withValues(alpha: 0.6),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFF10D876),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isFa ? 'نسخه $versionDisplay' : 'v$ver',
                      style: const TextStyle(
                        color: Color(0xFF10D876),
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 12),
          // Sub-row: Version status and check update button
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(Icons.verified_rounded, size: 16, color: Color(0xFF10D876)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        AppStrings.tr(
                          'نسخه فعال: $versionDisplay',
                          'Active: v$ver',
                        ),
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: _showAnnouncementsDialog,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Row(
                        children: [
                          const AnnouncementBellIcon(size: 14, color: Color(0xFFF59E0B)),
                          const SizedBox(width: 4),
                          Text(
                            AppStrings.tr('اعلان‌ها', 'Notices'),
                            style: const TextStyle(
                              color: Color(0xFFF59E0B),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: _checkingUpdate ? null : _checkForUpdate,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Row(
                        children: [
                          if (_checkingUpdate)
                            const SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0EA5E9)),
                            )
                          else
                            const Icon(Icons.sync_rounded, size: 14, color: Color(0xFF0EA5E9)),
                          const SizedBox(width: 4),
                          Text(
                            _checkingUpdate
                                ? AppStrings.tr('بررسی...', 'Checking...')
                                : AppStrings.tr('بروزرسانی', 'Update'),
                            style: const TextStyle(
                              color: Color(0xFF0EA5E9),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBatteryOptimizationTile() {
    return FutureBuilder<bool>(
      future: VpnChannel.isIgnoringBatteryOptimizations(),
      builder: (context, snapshot) {
        final isUnrestricted = snapshot.data ?? false;
        return Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isUnrestricted ? AppColors.border : const Color(0xFFF59E0B).withValues(alpha: 0.4),
              width: 1,
            ),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: (isUnrestricted ? const Color(0xFF10B981) : const Color(0xFFF59E0B)).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.battery_charging_full_rounded,
                color: isUnrestricted ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                size: 22,
              ),
            ),
            title: Text(
              AppStrings.tr('بهینه‌سازی باتری (بدون محدودیت)', 'Battery Optimization'),
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.bold,
                fontFamily: 'Arad',
              ),
            ),
            subtitle: Text(
              isUnrestricted
                  ? AppStrings.tr('فعال است — اتصال در پس‌زمینه قطع نمی‌شود', 'Active — connection stays alive in background')
                  : AppStrings.tr('نیاز به تنظیم — برای جلوگیری از بسته شدن خودکار توسط اندروید', 'Action needed — tap to set Unrestricted'),
              style: TextStyle(
                color: isUnrestricted ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                fontSize: 11.5,
                fontFamily: 'Arad',
              ),
            ),
            trailing: Icon(
              isUnrestricted ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
              color: isUnrestricted ? const Color(0xFF10B981) : AppColors.textSecondary,
              size: 20,
            ),
            onTap: () async {
              await VpnChannel.requestIgnoreBatteryOptimizations();
              if (mounted) setState(() {});
            },
          ),
        );
      },
    );
  }

  Widget _buildSwitchTile({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.accent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.accent,
            activeTrackColor: AppColors.accent.withValues(alpha: 0.4),
            inactiveThumbColor: AppColors.textSecondary,
            inactiveTrackColor: AppColors.border,
          ),
        ],
      ),
    );
  }

  Widget _buildNavTile({
    required String title,
    required String value,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final isFa = AppSettings.instance.isPersian;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppColors.accent, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              isFa ? Icons.arrow_back_ios_new_rounded : Icons.arrow_forward_ios_rounded,
              color: AppColors.textSecondary,
              size: 14,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountTile() {
    final isFa = AppSettings.instance.isPersian;

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ProfileTab(
              subscription: widget.subscription,
              phone: widget.phone,
            ),
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF00E676).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.person_outline_rounded,
                  color: Color(0xFF00E676), size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.tr('مشخصات و اشتراک کاربری', 'Profile & Subscription'),
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.phone,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              isFa ? Icons.arrow_back_ios_new_rounded : Icons.arrow_forward_ios_rounded,
              color: AppColors.textSecondary,
              size: 14,
            ),
          ],
        ),
      ),
    );
  }

  void _showThemeDialog(BuildContext context) {
    final settings = AppSettings.instance;
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppStrings.tr('انتخاب تم برنامه', 'Choose App Theme'),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  leading: const Icon(Icons.dark_mode_rounded, color: Color(0xFF1A6DFF)),
                  title: Text(
                    AppStrings.tr('حالت تیره (Dark Mode)', 'Dark Mode'),
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  trailing: settings.isDarkMode
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF1A6DFF))
                      : null,
                  onTap: () async {
                    await settings.setDarkMode(true);
                    if (mounted) setState(() {});
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.light_mode_rounded, color: Colors.orange),
                  title: Text(
                    AppStrings.tr('حالت روشن (Light Mode)', 'Light Mode'),
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  trailing: !settings.isDarkMode
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF1A6DFF))
                      : null,
                  onTap: () async {
                    await settings.setDarkMode(false);
                    if (mounted) setState(() {});
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showLanguageDialog(BuildContext context) {
    final settings = AppSettings.instance;
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppStrings.tr('انتخاب زبان برنامه', 'Choose Language'),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  title: Text(
                    'فارسی',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: settings.isPersian ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  trailing: settings.isPersian
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF1A6DFF))
                      : null,
                  onTap: () async {
                    await settings.setLanguage('fa');
                    if (mounted) setState(() {});
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
                ListTile(
                  title: Text(
                    'English',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: !settings.isPersian ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  trailing: !settings.isPersian
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF1A6DFF))
                      : null,
                  onTap: () async {
                    await settings.setLanguage('en');
                    if (mounted) setState(() {});
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _getFontSizeLabel(String level) {
    switch (level) {
      case 'small':
        return AppStrings.tr('کوچک (۸۸٪)', 'Small (88%)');
      case 'large':
        return AppStrings.tr('بزرگ (۱۱۵٪)', 'Large (115%)');
      case 'standard':
      default:
        return AppStrings.tr('استاندارد (۱۰۰٪)', 'Standard (100%)');
    }
  }

  void _showFontSizeDialog(BuildContext context) {
    final settings = AppSettings.instance;
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppStrings.tr('انتخاب اندازه قلم', 'Choose Font Size'),
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  leading: const Icon(Icons.text_fields_rounded, size: 20, color: Color(0xFF1A6DFF)),
                  title: Text(
                    AppStrings.tr('کوچک (مناسب صفحه‌های شلوغ و ریز)', 'Small (Compact)'),
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                  ),
                  trailing: settings.fontSizeLevel == 'small'
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF1A6DFF))
                      : null,
                  onTap: () async {
                    await settings.setFontSizeLevel('small');
                    if (mounted) setState(() {});
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.format_size_rounded, size: 22, color: Color(0xFF1A6DFF)),
                  title: Text(
                    AppStrings.tr('استاندارد (پیش‌فرض)', 'Standard (Default)'),
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                  ),
                  trailing: settings.fontSizeLevel == 'standard'
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF1A6DFF))
                      : null,
                  onTap: () async {
                    await settings.setFontSizeLevel('standard');
                    if (mounted) setState(() {});
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.title_rounded, size: 26, color: Color(0xFF1A6DFF)),
                  title: Text(
                    AppStrings.tr('بزرگ (خواناتر و درشت)', 'Large (More Readable)'),
                    style: TextStyle(color: AppColors.textPrimary, fontSize: 15),
                  ),
                  trailing: settings.fontSizeLevel == 'large'
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF1A6DFF))
                      : null,
                  onTap: () async {
                    await settings.setFontSizeLevel('large');
                    if (mounted) setState(() {});
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
