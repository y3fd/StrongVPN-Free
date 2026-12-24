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

## تبلیغ اجباری و بروزرسانی خودکار (از نسخهٔ ۱٫۳٫۰)

### ۱) تبلیغ اجباری با تایمر
پیش از هر اتصال، پیام تبلیغاتی نمایش داده می‌شود و دکمهٔ «اتصال» تا پایان تایمر قفل است.
همهٔ تنظیمات از فایل `ads.json` خوانده می‌شود (بدون نیاز به آپدیت اپ):

```json
"gate": {
  "enabled": true,
  "title": "پیام تبلیغاتی",
  "body": "متن تبلیغ ...",
  "image": "https://.../banner.jpg",
  "button": "مشاهده",
  "link": "https://t.me/...",
  "seconds": 10,
  "every_hours": 0
}
```

- `seconds` : طول تایمر (ثانیه) — تا اتمام آن دکمهٔ اتصال غیرفعال است.
- `every_hours` : `0` = هر بار اتصال، عدد بزرگ‌تر = هر چند ساعت یک‌بار.
- اگر `body` خالی باشد، تبلیغ نمایش داده نمی‌شود.

### ۲) بروزرسانی خودکار از GitHub Releases
اپ هنگام باز شدن، آخرین Release همین مخزن را می‌خواند؛ اگر نسخهٔ جدیدتر باشد به کاربر نشان
می‌دهد و دکمهٔ «دانلود و نصب» را به فایل APK همان Release وصل می‌کند.
اگر در `ads.json` مقدار `update.min_version` تنظیم شود و نسخهٔ کاربر کمتر از آن باشد،
پیام **اجباری** می‌شود (دکمهٔ «بعداً» حذف می‌شود):

```json
"update": { "min_version": "1.3.0" }
```

### ۳) پنل مدیریت تبلیغ
- آدرس پنل (GitHub Pages): <https://y3fd.github.io/StrongVPN-Free/panel.html>
- در پنل، توکن گیت‌هاب (Fine-grained با دسترسی Contents: Read and write روی همین مخزن) را وارد کنید؛
  توکن فقط در `localStorage` همان مرورگر ذخیره می‌شود.
- با «ذخیره در گیت‌هاب»، فایل `ads.json` کامیت می‌شود و در چند ثانیه برای همهٔ کاربران اعمال می‌شود.

### منابع خواندن ads.json (به ترتیب اولویت)
1. `https://freeads2.yousof-janahi-006.workers.dev/ads.json` (پروکسی زندهٔ کلادفلر روی همین مخزن)
2. `https://raw.githubusercontent.com/y3fd/StrongVPN-Free/main/ads.json`
3. `https://cdn.jsdelivr.net/gh/y3fd/StrongVPN-Free@main/ads.json`
