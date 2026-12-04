#!/usr/bin/env python3
"""Render docs/INFERENCE_RULES.md directly from assets/data/rules.json and
assets/data/pose_rules.json so the documentation can never drift."""
import json, pathlib
root = pathlib.Path(__file__).resolve().parents[1]
rules = json.loads((root / 'assets/data/rules.json').read_text())['rules']
pose = json.loads((root / 'assets/data/pose_rules.json').read_text())


def cond(c):
    if 'all' in c: return ' **و** '.join(f'({cond(x)})' for x in c['all'])
    if 'any' in c: return ' **أو** '.join(f'({cond(x)})' for x in c['any'])
    if 'not' in c: return f"**ليس** ({cond(c['not'])})"
    v = '' if c['op'] == 'exists' else f" {json.dumps(c.get('value'), ensure_ascii=False)}"
    return f"`{c['metric']}` {c['op']}{v}"


out = ['# قواعد الاستنتاج — Inference rules', '',
       '> مولَّد تلقائياً من `assets/data/rules.json` بواسطة `tools/gen_rules_doc.py`. لا تعدّله يدوياً.', '',
       '## آلية العمل', '',
       '- كل قاعدة = شرط (`when`) + إجراء (`action`) + نص عربي/إنجليزي + أولوية + ثقة أساسية.',
       '- **المؤشر المفقود يجعل الشرط خاطئاً** — النظام لا يخمّن أبداً.',
       '- الثقة = `confidence_base` × (نسبة المؤشرات المتوفرة من قائمة الأدلة)، مقرّبة لمنزلتين.',
       '- يُعرض للمستخدم: السبب، والبيانات المستخدمة وقيمها، والبيانات الناقصة، ودرجة الثقة.',
       '- الترتيب: الأولوية تنازلياً ثم معرّف القاعدة.',
       '- المالك يعدّل القواعد من لوحة التحكم (مع التحقق، الإصدارات، الاعتماد، والتراجع). الذكاء الاصطناعي لا يستطيع تعديلها.',
       '- الإجراءات القابلة للتطبيق على الخطة بعد موافقة المستخدم: `deload_or_rest`، `regress_exercise`، `stop_exercise_refer`، `reorganize_plan`. بقية الإجراءات إرشادية.', '',
       '## القواعد', '']
for r in sorted(rules, key=lambda x: -x.get('priority', 1)):
    out += [f"### `{r['id']}` — أولوية {r.get('priority', 1)} — ثقة أساسية {r.get('confidence_base', 0.6)}", '',
            f"- **الشرط:** {cond(r['when'])}",
            f"- **الإجراء:** `{r['action']}`",
            f"- **الأدلة المعروضة:** {', '.join(f'`{e}`' for e in r.get('evidence', [])) or '—'}",
            f"- **النص:** {r['text_ar']}",
            f"- *EN:* {r['text_en']}", '']
out += ['## معايير تحليل الكاميرا (pose_rules.json)', '',
        '| التمرين | النوع | المفاصل | البداية → الهدف | أقل مدة تكرار | الأخطاء (الخطورة) |', '|---|---|---|---|---|---|']
for k, v in pose['rules'].items():
    rng = f"ثبات {v.get('hold_range')}" if v.get('type') == 'hold' else f"{v.get('start')}° → {v.get('target')}° ({v.get('direction')})"
    faults = ', '.join(f"{f['code']} ({f.get('severity', 'minor')})" for f in v.get('faults', [])) or '—'
    out.append(f"| `{k}` | {v.get('type', 'reps')} | {'-'.join(v['joints'])} | {rng} | {v.get('min_rep_s', '—')} | {faults} |")
out += ['', '**major** = يوقف العد حتى يضغط المستخدم «استكمال بعد التصحيح» ثم يتحقق النظام من وضع البداية. **minor** = تنبيه فقط.',
        'الخطأ يجب أن يستمر 3 إطارات متتالية لتجنب الإنذارات الكاذبة. عند غياب المفاصل 8 إطارات يتوقف التحليل.', '']
(root / 'docs/INFERENCE_RULES.md').write_text('\n'.join(out), encoding='utf-8')
print('docs/INFERENCE_RULES.md', len(rules), 'rules')
