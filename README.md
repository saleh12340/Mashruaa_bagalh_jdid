# بقالة العزي — تطبيق Android باستخدام Python وKivy وSQLite

تطبيق إدارة **بقالة العزي للمواد الغذائية** يعمل دون إنترنت بواجهة عربية **RTL** باستخدام **Python 3.11** و**Kivy 2.3.0** وقاعدة بيانات **SQLite** المحلية.

## الهوية والتقنية
- **الاسم الظاهر**: `بقالة العزي`
- **معرّف الحزمة**: `com.alizzi.grocery` (`minapi = 30` — Android 11، مع دعم `arm64-v8a` و`armeabi-v7a`)
- **قاعدة البيانات**: SQLite (`ruboto_android11_test.db` بترحيل غير هدّام `v1 → v2 → v3`، 13 جدولاً شاملاً `idempotency_keys` و`cash_entries`)
- **تصدير PDF والطباعة**:
  - تصدير PDF على Android عبر واجهة النظام الأصلية **`android.graphics.pdf.PdfDocument`** (من خلال `pyjnius` وخط `amiri.ttf` — بدون `reportlab` لتفادي خطأ `hg.reportlab.com HTTP 403`).
  - مشاركة عبر **WhatsApp** وقائمة المشاركة الأصلية.
  - طباعة عربية نقطية عبر طابعات **Bluetooth ESC/POS** (`58mm` / `80mm`) باستخدام `Pillow`.
- **الأمان والحسابات**: `Decimal` للحسابات المالية الدقيقة، وحماية عدم التكرار (`idempotency_keys`)، وتشفير رمز القفل عبر `PBKDF2-HMAC-SHA256`، وبدون صلاحية `INTERNET` أو WebView أو HTML.

## التشغيل والاختبار محلياً
```bash
python3 -m compileall -q main.py kivy_app
python3 -m unittest discover -s kivy_app/tests -v
```

## بناء APK عبر GitHub Actions
1. ارفع التغييرات إلى الفرع `main` على GitHub.
2. افتح تبويب **Actions** وشغّل **`Python Kivy Buildozer Android 11 CI`**.
3. بعد نجاح البناء، نزّل **`AlIzzi-Grocery-Android11.apk`** من قسم **Artifacts**.

> **تنبيه عند التثبيت لأول مرة بعد تغيير المعرّف**: تغيير معرّف الحزمة في `buildozer.spec` من `com.ruboto.android11.test` إلى `com.alizzi.grocery` يجعل Android يثبّته كتطبيق نهائي مستقل عن نسخة الاختبار القديمة، لذا يُنصح بأخذ نسخة احتياطية من قاعدة البيانات قبل إزالة النسخة التجريبية إن وُجدت بيانات فيها.
