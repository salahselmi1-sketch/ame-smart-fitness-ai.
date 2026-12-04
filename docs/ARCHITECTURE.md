# البنية الهندسية — Architecture

## المبادئ
1. **Offline-first:** كل الوظائف الأساسية تعمل دون إنترنت (SQLite محلي، نموذج كشف الوضعية على الجهاز، قواعد استنتاج محلية، تنبيهات محلية). الخادم والذكاء الاصطناعي اختياريان.
2. **فصل المنطق عن الواجهة:** المحركات في `lib/engines/` مكتوبة بـ Dart نقي (لا تستورد Flutter أو الإضافات) لذا تُختبر مباشرة، ومكررة في `reference/ame_ref/` بـ Python للتحقق المتقاطع.
3. **لا قيم وهمية:** أي مؤشر غير متوفر يُعرض «—» ولا يُستخدم في القرار. القاعدة التي ينقصها مؤشر لا تُفعَّل.
4. **المالك يتحكم:** المحتوى والقواعد ومعايير الكاميرا وصلاحيات الذكاء الاصطناعي قابلة للتعديل من لوحة التحكم مع إصدارات وتدقيق وتراجع. حدود السلامة وقائمة القدرات المحظورة على الذكاء الاصطناعي ثابتة في الكود.

## المحركات (Engines)
| المحرك | الملف | المسؤولية |
|---|---|---|
| AME Fitness Engine | `engines/calc_engine.dart`, `engines/plan_engine.dart` | المعادلات، إنشاء الخطط وتكييفها، التدرج |
| AME Nutrition Engine | `engines/nutrition_engine.dart` | السعرات والمغذيات، الجدول اليومي/الأسبوعي، المشتريات والتكلفة، الوصفات، اقتراحات الصورة/الباركود |
| AME Pose Analysis Engine | `engines/pose/pose_core.dart`, `engines/pose/posture.dart` + `services/pose_service.dart` | الزوايا، عدّ التكرارات، المراحل، المدى والسرعة، الأخطاء والتعويضات، الثبات، القوام |
| AME Rehabilitation Engine | `engines/rehab_engine.dart` | ملفات المرضى، الجلسات، التقدم، اعتماد البروتوكولات |
| AME Sensor Engine | `engines/sensor_math.dart` + `services/sensor_service.dart` | اكتشاف المستشعرات، الخطوات، GPS، نبض Bluetooth، Health Connect |
| AME Home Program (ضمن Rehabilitation) | `engines/home_program_engine.dart` | تحليل الجرعات، الإنجاز اليومي، التقرير الأسبوعي للمعالج |
| AME Ramadan Engine | `engines/ramadan_engine.dart` | أوقات الصلاة فلكياً على الجهاز، خطة يوم الصيام (التمرين، الوجبات، الماء، عوامل الخطورة) |
| AME Inference Engine | `engines/inference_engine.dart` + `assets/data/rules.json` | قواعد قابلة للتعديل، ثقة، شرح |
| AME Safety Engine | `engines/safety_engine.dart` | التقييم الأولي، الأعراض الطارئة، الألم، موانع التمارين، بوابة HIIT |
| AME Progress Engine | `engines/progress_engine.dart` | المؤشرات المجمعة، الجاهزية |
| AME Voice Coach Engine | `services/voice_service.dart` | TTS عربي/إنجليزي، أوامر صوتية |
| AME Knowledge Engine | `core/app_state.dart` (reloadKnowledge) + `assets/data/*.json` | دمج المحتوى المدمج مع تعديلات المالك المعتمدة |
| AME Administration Engine | `engines/admin_engine.dart` | RBAC، PBKDF2، سياسة الذكاء الاصطناعي، الإصدارات |
| AME Reporting Engine | `engines/reporting_engine.dart` | CSV / XLSX / PDF (عربي RTL) |

## تدفق تحليل الكاميرا
```
CameraImage (NV21/BGRA) ──► ML Kit Pose Detection (on-device, 33 landmarks)
  ──► Pose{name: (x, y, likelihood)} ──► RepCounter.process(t, pose)
        ├─ إخفاء المفاصل ذات الثقة < 0.5؛ 8 إطارات غير مرئية → توقف التحليل
        ├─ تنعيم EMA للزاوية؛ hysteresis 5°
        ├─ waitingStart → active → (rep | partial) ؛ الخطأ الكبير → pausedFault
        └─ events → واجهة (هيكل، تنبيه مرئي، اهتزاز) + صوت + سجل الأخطاء
```
لا يُخزّن أي إطار ولا يُسجَّل فيديو. الإطارات تُسقط أثناء انشغال المعالج للحفاظ على الأداء في الهواتف الضعيفة.

## التخزين
- `SQLite` (`core/db.dart`): users, profiles, records (سلسلة زمنية مرنة JSON)، plans، content (إصدارات)، audit، settings، grants، contacts، reminders، rehab_cases، photos، error_log.
- الأسرار (رمز الخادم) في `flutter_secure_storage`. الحقول الحساسة والنسخ الاحتياطية بـ AES-256-GCM (مفتاح PBKDF2-HMAC-SHA256، 60000 تكرار).
- صور التقدم داخل مجلد التطبيق الخاص فقط.

## الخادم (اختياري) — `server/`
FastAPI + SQLAlchemy (PostgreSQL، أو SQLite للتجربة). مصادقة JWT، كلمات مرور PBKDF2 بنفس صيغة التطبيق، RBAC مطابق (اختبار آلي يقارن الجدولين)، مزامنة، موافقات، محتوى بإصدارات، سجل تدقيق، ووسيط للذكاء الاصطناعي يحتفظ بمفتاح API ويفرض السياسة من جهة الخادم.

## الذكاء الاصطناعي
- القرار دائماً من القواعد المحلية. الذكاء الاصطناعي **يشرح ويلخّص فقط**.
- قدرات محظورة نهائياً: تعديل القواعد/الصلاحيات/حدود السلامة، إسناد بروتوكولات تأهيل، التشخيص، وصف الأدوية، تعديل الخطة مباشرة.
- مقدمة نظام ثابتة لا يمكن لتعليمات المالك تجاوزها؛ الخادم يتجاهل أي «system» يرسله العميل.

## أسباب اختيار التقنيات
- **Google ML Kit Pose Detection** بدل MediaPipe المباشر: نفس طوبولوجيا BlazePose (33 نقطة)، يعمل على الجهاز دون إنترنت، وتكامل Flutter ناضج. يمكن استبداله عبر `PoseService` فقط دون تغيير المحرك.
- **Dart نقي للمحركات** لتمكين الاختبار دون جهاز.
- **بيانات المحتوى JSON** ليستطيع المالك تعديلها دون إصدار جديد.
