# دليل التثبيت وإعادة البناء

## 1) الحصول على APK/AAB تلقائياً (موصى به)
1. ارفع مجلد المشروع إلى مستودع GitHub خاص بك.
2. يعمل مسار `.github/workflows/build.yml` تلقائياً: اختبارات المرجع والخادم ← `flutter create` ← تطبيق `tool/patch_android.py` ← `flutter analyze` ← `flutter test` ← بناء APK وAAB.
3. من تبويب **Actions** ← آخر تشغيل ← **Artifacts** نزّل `ame-smart-fitness-ai-1.2.0`. بداخله:
   - `ame-smart-fitness-ai-arm64-v8a.apk` ← **هذا لمعظم الهواتف الحديثة** (أصغر حجماً).
   - `ame-smart-fitness-ai-armeabi-v7a.apk` ← للهواتف القديمة 32-bit.
   - `ame-smart-fitness-ai-universal.apk` ← يعمل على كل الهواتف لكنه كبير (~190 MB).
   - `ame-smart-fitness-ai.aab` ← للنشر في Google Play، و`SHA256SUMS.txt` وتقارير التحليل والاختبار.

## 2) البناء على جهازك
المتطلبات: Flutter 3.32.x، JDK 17، Android SDK (API 35)، Python 3.10+.
```bash
cd ame_smart_fitness_ai
./tool/build_local.sh
# الناتج:
# build/app/outputs/flutter-apk/app-release.apk
# build/app/outputs/bundle/release/app-release.aab
```
إذا فشل `flutter pub get` بسبب تعارض إصدارات حديثة: `flutter pub upgrade --major-versions` (السكربت يفعل ذلك تلقائياً)، ثم أعد `flutter analyze` لمعالجة أي تغيّر في واجهات الإضافات.

## 3) تثبيت APK على الهاتف
فعّل «تثبيت التطبيقات من مصادر غير معروفة» لمدير الملفات، ثم افتح `app-release.apk`. أقل إصدار Android: 8.0 (API 26).
عند أول تشغيل: أنشئ حساب **مالك النظام** برمز من 6 أرقام على الأقل، ثم أنشئ ملفك الشخصي.

## 4) iOS
مجلد iOS يُنشأ بـ `flutter create` ويُضاف وصف الأذونات تلقائياً. البناء يتطلب macOS وXcode وحساب Apple Developer: `flutter build ipa`. (لم يُبنَ أو يُختبر في هذه المرحلة.) ملاحظة: Health Connect خاص بـ Android؛ على iOS يقرأ إضافة health من Apple Health بعد إعداد الصلاحيات في Xcode.

## 5) الخادم (اختياري)
انظر `docs/API.md`.
