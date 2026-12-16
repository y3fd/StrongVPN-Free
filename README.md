# Strong VPN Free

نسخهٔ رایگان اپلیکیشن Strong VPN — فقط یک دکمهٔ اتصال و یک دکمهٔ بروزرسانی.

اپ کانفیگ‌های رایگان عمومی را از منابع زیر می‌گیرد، آن‌ها را تست و مرتب می‌کند و با هستهٔ Xray (gomobile، درون‌فرآیندی) به سریع‌ترین کانفیگ وصل می‌شود:

| منبع | آدرس |
|---|---|
| مهسا | `mahsanet/MahsaFreeConfig` → `mci/sub_1..4.txt` و `mtn/sub_1..4.txt` |
| پترنی‌ها | `patterniha/Free-Configs` → `configs.txt` |
| انانیموس | `4n0nymou3/multi-proxy-config-fetcher` → `configs/proxy_configs.txt` |

همین منابع در لیست عمومی Hiddify (`hiddify/hiddify-app` → `test.configs/free_configs`) هم استفاده می‌شوند.
فقط پروتکل‌هایی که هستهٔ Xray پشتیبانی می‌کند استفاده می‌شوند: `vless`، `vmess`، `trojan`، `ss`
(کانفیگ‌های `hysteria2` نادیده گرفته می‌شوند).

## رفتار برنامه

- صفحهٔ اصلی: دکمهٔ بزرگ اتصال/قطع + دکمهٔ «بروزرسانی» (بدون تب اشتراک/سرور/کیف پول)
- بروزرسانی: دریافت همهٔ منابع (با میرور: raw.githubusercontent → jsDelivr)، تشخیص خودکار ساب base64،
  حذف تکراری‌ها، تست TCP سریع و سپس تست واقعی از داخل هسته (`batchRealPing`) و مرتب‌سازی بر اساس پینگ
- اتصال: تلاش روی ۴ کاندید برتر به ترتیب و اتصال به اولین موفق

## ساخت (Build)

```bash
flutter pub get
flutter build apk --release --split-per-abi
# خروجی: build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

پکیج: `com.strongvpn.client.strongvpn_free` — نام نمایشی: **Strong VPN Free**

## ساختار کد

- `lib/main.dart` — نقطهٔ ورود و تم
- `lib/screens/free_home_screen.dart` — تنها صفحهٔ برنامه (اتصال + بروزرسانی)
- `lib/services/free_config_service.dart` — دریافت/پارس/تست کانفیگ‌های رایگان
- `lib/services/xray_config_builder.dart` — تبدیل لینک اشتراک به کانفیگ JSON هستهٔ Xray
- `lib/services/vpn_channel.dart` — پل MethodChannel به سرویس VPN اندروید
- `android/app/libs/xraymobile.aar` — هستهٔ Xray (gomobile)

## تست

```bash
flutter analyze
flutter test
```
