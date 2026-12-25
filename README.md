# بقالة العزي — تطبيق Android باستخدام Python وKivy وSQLite

تطبيق إدارة **بقالة العزي للمواد الغذائية** يعمل دون إنترنت بواجهة عربية **RTL** باستخدام **Python 3** و**Kivy** وقاعدة بيانات **SQLite** المحلية، مع ترحيل غير هدّام يحافظ على نفس هوية الحزمة (`com.ruboto.android11.test`) ونفس ملف قاعدة البيانات (`ruboto_android11_test.db`).

## التقنية المستخدمة
- **Python 3.11+** و**Kivy 2.3.0** (بدون WebView أو HTML أو إنترنت)
- **SQLite** (ترحيل آمن `v1 → v2 → v3`، 13 جدولاً شاملاً `idempotency_keys` و`cash_entries`)
- **Decimal** للحسابات المالية الدقيقة وتوحيد الأرقام الإنجليزية (`0-9`)
- **PBKDF2-HMAC-SHA256** لتشفير رمز قفل التطبيق (لا يُخزن كنص مكشوف)
- **Buildozer / python-for-android** لبناء APK يستهدف **Android 11 (API 30)**
- **ReportLab + Pillow + arabic-reshaper + python-bidi + pyjnius** لتصدير PDF ومشاركة WhatsApp وطباعة عربية نقطية عبر Bluetooth ESC/POS

## بنية المشروع
- `main.py`: نقطة التشغيل الجذرية لحزمة Buildozer.
- `buildozer.spec`: إعدادات بناء APK (دون صلاحية `INTERNET`).
- `kivy_app/main.py`: التطبيق الرئيسي ومدير الشاشات الـ10.
- `kivy_app/core/`: الحسابات الدقيقة (`money.py`)، التشفير (`security.py`)، تشكيل العربية (`arabic_text.py`).
- `kivy_app/data/`: المخطط والترحيلات (`schema.py`)، مدير الاتصال والنسخ الاحتياطي (`database.py`)، ومنطق العمل الكامل (`repository.py`).
- `kivy_app/services/export_print.py`: تصدير PDF، مشاركة WhatsApp، وطباعة Bluetooth ESC/POS.
- `kivy_app/ui/`: الشاشات الـ10 والعناصر المساعدة العربية RTL.
- `kivy_app/assets/`: خط `amiri.ttf` وأيقونة التطبيق `icon.png`.
- `kivy_app/tests/test_business_logic.py`: اختبارات الوحدة والتكامل الشاملة.
- `.github/workflows/kivy-buildozer-android11.yml`: سير عمل GitHub Actions لاختبار Python وبناء APK عبر Buildozer.

## التشغيل والاختبار محلياً
```bash
python3 -m compileall -q main.py kivy_app
python3 -m unittest discover -s kivy_app/tests -v
```

## بناء APK عبر GitHub Actions
1. ارفع التغييرات إلى الفرع `main` على GitHub.
2. افتح تبويب **Actions** وشغّل **`Python Kivy Buildozer Android 11 CI`**.
3. بعد نجاح البناء، نزّل ملف **`AlIzzi-Kivy-Android11.apk`** من قسم **Artifacts**.

> **ملاحظة حول ملفات Gradle المتبقية**: تم الإبقاء على ملفات الهيكل الأساسي لنظام Android/Gradle (`build.gradle.kts`، `settings.gradle.kts`، `app/src/main/AndroidManifest.xml`، `debug.keystore`، `metadata.json`) لأنها مطلوبة للحفاظ على توافق بيئة البناء، ولا تؤثر على حزمة Buildozer (`source.exclude_dirs` يستبعدها بالكامل).
