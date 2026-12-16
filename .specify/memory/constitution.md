<!--
Sync Impact Report
- Version change: template(unversioned) → 1.0.0
- Modified principles: (initial adoption — all sections new)
- Added sections:
  - Core Principles (5 principles)
  - Security & Infrastructure Requirements
  - Development Workflow & Quality Gates
  - Governance
- Removed sections: (none)
- Follow-up TODOs: (none)
-->

# Strong VPN Constitution

## Core Principles

### I. امنیت اول (Security First — غیرقابل مذاکره)

- هیچ توکن، کلید API، رمز یا secret جدیدی نباید در کد hardcode شود؛ مقادیر حساس
  فقط از config/remote-config یا محیط اجرا خوانده می‌شوند.
- تمام endpoint‌ها باید با اعتبارسنجی (X-App-Key / Bearer) و اتصال معتبر محافظت شوند؛
  اتصال بدون verify موقت (badCertificateCallback) فقط برای دامنه‌های کنترل‌شده پذیرفته است.
- کد/اسکریپت خام از منابع ناشناخته اجرا نمی‌شود؛ وابستگی‌ها pin و بررسی می‌شوند.
- **ریتیشن:** کلیدهای موجود در panel_api_service در اولین بازسازی امنیتی باید به
  remote-config منتقل و rotate شوند.

### II. تست اول (Test-First — غیرقابل مذاکره)

- هر رفتار جدید قبل از پیاده‌سازی، تست دارد (unit + golden برای UI)؛ چرخه
  RED → GREEN → REFACTOR رعایت می‌شود.
- بدون تست سبز، merge/build نهایی ممنوع است: `flutter analyze` و `flutter test`
  هر دو باید صفر خطا بدهند.
- تست‌های موجود (golden_screens, announcement, flag_parse) نباید بدون دلیل حذف یا
  skip شوند.

### III. حریم خصوصی کاربر (Data Minimalism)

- اپ فقط شماره تلفن (هویت ورود) را نگه می‌دارد؛ هیچ لاگ/تله‌متری از محتوای ترافیک،
  تاریخچه مرور یا داده شخصی کاربر جمع‌آوری نمی‌شود.
- دامنه ساب/پنل/کانفیگ کاربر در حافظه محلی (SharedPreferences) می‌ماند و به
  سرویس ثالث فرستاده نمی‌شود.
- مخزن پروژه خصوصی (closed-source) می‌ماند؛ هیچ بخشی از کد یا metadata پروژه در
  پروفایل/مخزن عمومی منتشر نمی‌شود.

### IV. تجربه فارسی و پایداری بصری (Persian-First RTL)

- تمام UI فارسی و RTL است؛ فونت Vazirmatn و تم تیره ثابت پروژه است.
- رابط کاربری باید بدون متن انگلیسی رهاشده، بدون overflow و با پشتیبانی از
  اعداد فارسی/شمسی باشد.

### V. پایداری در برابر فیلترینگ (Resilience by Design)

- هیچ تک‌نقطه شکستی برای دریافت کانفیگ/اعلان باقی نمی‌ماند: remote-config از
  GitHub خوانده می‌شود و در دسترس نبودنش باید به fallback (shop server) بیفتد.
- تغییر دامنه/پورت/اسکیما بدون انتشار نسخه جدید APK باید ممکن باشد.
- هر قابلیت جدید نباید وابستگی به سرور ایران را بیشتر کند؛ در صورت لزوم،
  میرور/فال‌بک روی سرور خارج تعریف می‌شود.

## Security & Infrastructure Requirements

- پشته فناوری: Flutter/Dart، هسته Xray-core با نسخه پین‌شده (v26.3.27)، پنل 3x-ui،
  سرور فروشگاه `shop.strongdev.space` و remote-config در `y3fd/strongvpn-config`.
- توزیع APK فقط از مسیر رسمی shop.strongdev.space؛ لینک دانلود باید در
  remote-config قابل به‌روزرسانی باشد.
- سرور بیلد: `65.109.190.199` (کاربر dev، SSH کلیدی). سرور ایران (45.89.223.63)
  حساس‌ترین گلوگاه است — هر تغییر باید اثر خاموشی آن را بسنجد.
- fail2ban و محدودسازی دسترسی (IP whitelist/پورت غیراستاندارد) روی سرورها
  بدون تغییر باقی می‌مانند.

## Development Workflow & Quality Gates

- هر قابلیت از مسیر Spec-Kit طی می‌شود: `/speckit-specify` → (clarify) →
  `/speckit-plan` → `/speckit-tasks` → `/speckit-implement` → `/speckit-converge`
  تا گزارش Converged؛ هیچ کدی بدون spec پذیرفته نمی‌شود.
- کیفیت‌گیت اجباری هر تغییر: `flutter analyze` صفر خطا → `flutter test` سبز →
  `flutter build apk --release` موفق → آپلود نسخه جدید روی سرور شاپ.
- پیکربندی‌های محیطی و آدرس‌های داینامیک فقط از remote-config خوانده می‌شوند،
  نه از hardcode در صفحات UI.
- هر تغییر باید خاموشی سرور ایران، قطعی پنل و فیلتر شدن دامنه را تحمل کند
  (تست fallback اجباری است).

## Governance

- این قانون اساسی بر همه تصمیم‌های توسعه Strong VPN اولویت دارد؛ هر تعارض بین
  سرعت تحویل و یکی از اصول بالا، به نفع اصل حل می‌شود.
- اصلاح اصول: فقط با `/speckit-constitution` + ثبت نسخه جدید semver
  (MAJOR=حذف/تغییر معنای اصل، MINOR=اضافه شدن اصل، PATCH=شفاف‌سازی متن).
- هر `/speckit-plan` باید انطباق با این قانون را صراحتاً بررسی و ذکر کند؛
  انحراف بدون ثبت amendment ممنوع است.
- پیچیدگی جدید باید توجیه داشته باشد (YAGNI)؛ راه‌حل ساده‌تر در صورت امکان انتخاب
  می‌شود.

**Version**: 1.0.0 | **Ratified**: 2026-09-22 | **Last Amended**: 2026-09-22
