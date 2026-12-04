# توثيق API — الخادم الاختياري

القاعدة: `https://<your-server>` — كل الطلبات JSON. المصادقة: `Authorization: Bearer <token>`. الدور يُقرأ من قاعدة البيانات في كل طلب (لا يُوثق بما في الرمز).

| الطريقة | المسار | الصلاحية | الوصف |
|---|---|---|---|
| GET | `/health` | — | حالة الخادم |
| POST | `/auth/login` | — | `{username, password}` → `{access_token, role}` |
| POST | `/users` | manage_users | `{username, password(≥10), role}` — لا يمنح المدير دور superAdmin/admin |
| GET | `/users` | manage_users | قائمة المستخدمين |
| POST | `/sync/push` | use_app | `{records:[{id, kind, ts, data, source}]}` (حتى 1000) |
| GET | `/sync/pull?since_id=&client_id=&scope=` | ذاتي أو تفويض | بيانات المستخدم أو عميل منح التفويض للنطاق |
| POST | `/consents` | ذاتي | `{grantee_id, scope: training|nutrition|rehab|all}` |
| DELETE | `/consents/{id}` | صاحب التفويض | سحب التفويض |
| PUT | `/content` | حسب الكيان | `{entity, entity_id, data, reason}` → إصدار جديد (approved أو pending) |
| GET | `/content/{entity}` | مسجل | أحدث إصدار لكل عنصر |
| GET | `/audit?limit=` | view_audit | سجل العمليات |
| PUT | `/ai/policy` | edit_ai_policy | `{enabled:[...], system_instructions}` — القدرات المحظورة تُحذف تلقائياً |
| POST | `/ai/advise` | use_app + قدرة مفعلة | `{capability, question, context}` → `{answer, source}`؛ 403 إذا القدرة معطلة، 503 دون مزود |

رموز الأخطاء: 401 غير مصادق، 403 صلاحية/تفويض، 404 غير موجود، 502 خطأ مزود الذكاء الاصطناعي، 503 لا يوجد مزود.

التشغيل: `cp server/.env.example server/.env` ثم عدّل القيم ثم `docker compose -f server/docker-compose.yml up -d`. ضع الخادم خلف HTTPS (التطبيق يرفض العناوين غير https).
