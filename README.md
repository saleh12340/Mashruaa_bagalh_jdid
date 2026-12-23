# Ruboto2-Android11-Test

مشروع تجريبي تقني مستقل باسم **Ruboto Ruby Test** (`com.ruboto.android11.test`) للتحقق العملي من تشغيل لغة **Ruby** عبر بيئة **JRuby 10.1.3.1** و**Ruboto 2 (`Largo/ruboto`)** لبناء واجهات Android الأصلية والتعامل مع قاعدة بيانات **SQLite** على نظام **Android 11 (API 30)**، دون استخدام Kotlin أو WebView أو HTML/CSS/JS.

---

## وظيفة المشروع

يمثل هذا المشروع اختباراً تقنياً تمهيدياً لإثبات النقاط التالية داخل تطبيق Android أصلي يعمل بـ Ruby:

1. تهيئة وتشغيل مفسر **Ruby / JRuby** المدمج داخل ملف APK عند إقلاع التطبيق.
2. إنشاء وإدارة عناصر واجهة Android الأصلية (`ScrollView`, `LinearLayout`, `EditText`, `Button`, `TextView`, `ListView`, `AlertDialog`, `Toast`) من ملفات Ruby مباشرة بواجهة عربية واتجاه **RTL** كامل.
3. التفاعل مع أحداث الضغط، وقراءة النصوص من الحقول، وتحديث الواجهة ديناميكياً، وحفظ الحالة عند تدوير الشاشة.
4. حفظ واسترجاع البيانات محلياً في قاعدة بيانات **SQLite** عبر `SQLiteDatabase` و`ContentValues` من Ruby.
5. التنقل بين شاشتين أصليتين (`RubotoRubyTestActivity` و`SavedRecordsActivity`) مع عرض قياسات الأداء الفعلية عند التشغيل.

---

## البنية التقنية

- **اسم التطبيق الظاهر**: `Ruboto Ruby Test`
- **معرّف الحزمة (`applicationId`)**: `com.ruboto.android11.test`
- **توافق النظام**: `minSdk = 30` و`targetSdk = 30` (Android 11)، مع `compileSdk = 36`
- **بيئة Ruby**: JRuby `10.1.3.1` (`libs/jruby-core-10.1.3.1.jar` المُعدّل لتوافق API 30 و`libs/jruby-stdlib-10.1.3.1.jar`)
- **ملفات Ruby الرئيسية (`app/src/main/resources/`)**:
  - `environment.rb`: نقطة تهيئة قياس زمن جاهزية JRuby.
  - `ruboto_ruby_test_activity.rb`: الشاشة الرئيسية لاختبار الإدخال والحفظ والعرض واختبارات Ruby.
  - `saved_records_activity.rb`: الشاشة الثانية لعرض السجلات المحفوظة وتحديثها أو مسحها.
  - `database_manager.rb`: طبقة التعامل مع SQLite.
  - `ruby_runtime_probe.rb`: فحوصات بيئة Ruby وJRuby والترميز العربي واتجاه RTL.
  - `app_metrics.rb`: تسجيل قياسات الأداء الحقيقية بالمللي ثانية.

---

## متطلبات البناء المحلي

- **JDK 21** (أو JDK 17+)
- **Android SDK** مع الحزم:
  - `platforms;android-36`
  - `platforms;android-30`
  - `build-tools;35.0.0`
- **Gradle Wrapper** المرفق في المستودع (`./gradlew`)

> ملاحظة: إذا لم يكن ملف `debug.keystore` موجوداً محلياً في جذر المشروع بعد الاستنساخ، يجب توليده بأمر Android القياسي قبل بناء نسخة Debug:
> ```bash
> keytool -genkeypair -v -keystore debug.keystore -storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
> ```

---

## تشغيل الاختبارات والبناء محلياً

1. **فحص صياغة وتشغيل اختبارات Ruby باستخدام JRuby المدمج**:
   ```bash
   for f in app/src/main/resources/*.rb test/ruby/run_tests.rb; do
     java -cp "libs/*" org.jruby.Main -c "$f"
   done
   java -cp "libs/*" org.jruby.Main test/ruby/run_tests.rb
   ```

2. **تشغيل اختبارات Gradle وبناء ملف APK النظيف**:
   ```bash
   chmod +x gradlew
   ./gradlew clean testDebugUnitTest assembleDebug --no-daemon
   ```
   سيتم إنتاج ملف الحزمة في المسار:
   `app/build/outputs/apk/debug/app-debug.apk`

---

## استخدام GitHub Actions وتنزيل APK

تم إعداد سير العمل التلقائي في المسار `.github/workflows/ruboto-android11-test.yml` بحيث يعمل تلقائياً عند:
- أي عملية `push` إلى الفرع `main`
- أي `pull_request` موجّه إلى الفرع `main`
- التشغيل اليدوي عبر `workflow_dispatch`

### طريقة التشغيل اليدوي من GitHub
1. افتح مستودع المشروع على GitHub وانتقل إلى تبويب **Actions**.
2. اختر سير العمل **Ruboto2 Android 11 Test CI** من القائمة الجانبية.
3. اضغط زر **Run workflow**، واختر الفرع `main`، ثم اضغط **Run workflow**.

### مكان تنزيل ملف APK
بعد انتهاء التشغيل بنجاح:
1. افتح صفحة تشغيل Workflow المكتمل داخل تبويب **Actions**.
2. انتقل إلى قسم **Artifacts** في أسفل الصفحة.
3. نزّل الملف المرفوع باسم **`Ruboto2-Android11-Test`**، وستجد بداخله ملف التثبيت **`Ruboto2-Android11-Test.apk`** الجاهز للنقل والتثبيت على هاتف Android 11.

---

## التوافق مع التحديث فوق النسخة السابقة (In-Place Upgrade)

المشروع مهيأ لقبول تثبيت الإصدارات الجديدة فوق النسخة المثبتة مسبقاً دون حذف البيانات:
- **ثبات المعرّف**: بقاء `applicationId = "com.ruboto.android11.test"` ثابتاً.
- **تصاعد رقم الإصدار**: يزداد `versionCode` تلقائياً في GitHub Actions عبر `GITHUB_RUN_NUMBER` (أو يدوياً محلياً عبر `-PappVersionCode=2 -PappVersionName=1.1`).
- **ثبات مفتاح التوقيع**: يحتفظ سير العمل بنفس `debug.keystore` عبر GitHub Cache (أو عبر سر المستودع `ANDROID_DEBUG_KEYSTORE_BASE64` لضمان ثبات الشهادة بشكل دائم بين جميع الأجهزة والأزمنة).
- **حفظ بيانات SQLite**: تتحقق طبقة `DatabaseManager` من `PRAGMA user_version` وتستخدم `CREATE TABLE IF NOT EXISTS` للحفاظ على السجلات السابقة أثناء الترقية.

---

## تنبيه حول التحقق على الهاتف الفعلي

- تم التحقق آلياً من صياغة وتشغيل نصوص Ruby عبر JRuby 10، واجتياز اختبارات `RubotoJRubyVerificationTest`، وبناء حزمة APK نظيفة متوافقة مع `minSdk=30` و`targetSdk=30` مع التأكد من خلوها التام من Kotlin وWebView وHTML/CSS/JS.
- **الاختبار النهائي للتطبيق على هاتف Android 11 حقيقي أو محاكي لم يُثبت عملياً بعد إلا بعد تثبيت ملف `Ruboto2-Android11-Test.apk` وتجربة جميع الأزرار، والحفظ في SQLite، وتدوير الشاشة، وإعادة فتح التطبيق على الجهاز.**
