# التوقيع الرقمي للإصدارات

دون توقيع خاص يُوقَّع إصدار release بمفتاح debug: صالح للتثبيت والتجربة، **غير مقبول في Google Play**.

## إنشاء مفتاح (مرة واحدة — احتفظ به ونسخة احتياطية منه؛ فقدانه يمنع تحديث التطبيق)
```bash
keytool -genkey -v -keystore ame-release.jks -keyalg RSA -keysize 4096 -validity 10000 -alias ame
```

## البناء المحلي
أنشئ `android/key.properties` (لا ترفعه إلى Git):
```
storeFile=/absolute/path/ame-release.jks
storePassword=****
keyAlias=ame
keyPassword=****
```
السكربت `tool/patch_android.py` يضبط `build.gradle(.kts)` لاستخدامه تلقائياً عند وجوده.

## البناء في GitHub Actions
أضف أسرار المستودع (Settings → Secrets → Actions):
- `ANDROID_KEYSTORE_BASE64` = ناتج `base64 -w0 ame-release.jks`
- `ANDROID_KEYSTORE_PASSWORD`، `ANDROID_KEY_ALIAS`، `ANDROID_KEY_PASSWORD`

للنشر في Google Play فعّل **Play App Signing** وارفع `app-release.aab`.
