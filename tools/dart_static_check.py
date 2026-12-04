#!/usr/bin/env python3
"""Lightweight static checks for the Dart sources when no Dart SDK is present.
NOT a replacement for `flutter analyze`. Checks:
 1. every relative import resolves to an existing file
 2. every package: import is declared in pubspec.yaml (or is flutter sdk)
 3. classes/functions referenced across files are defined somewhere in lib/
 4. balanced (), [], {} per file (ignoring strings/comments roughly)
"""
import os, re, sys, pathlib
root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '.')
lib = root / 'lib'
pub = (root / 'pubspec.yaml').read_text()
deps = set(re.findall(r'^\s{2}([a-z_0-9]+):', pub, re.M))
sdk_pk = {'flutter', 'flutter_test', 'flutter_localizations'}
errors = []
files = sorted(lib.rglob('*.dart')) + sorted((root / 'test').rglob('*.dart'))
defs = set()
src = {}
for f in files:
    s = f.read_text(encoding='utf-8')
    src[f] = s
    defs |= set(re.findall(r'^(?:abstract\s+|final\s+|sealed\s+)?(?:class|enum|mixin|typedef|extension)\s+([A-Z]\w*)', s, re.M))
    defs |= set(re.findall(r'^(?:[\w<>?,\s\[\]]+\s)?([a-zA-Z_]\w*)\s*\([^;{]*\)\s*(?:async\s*)?(?:=>|\{)', s, re.M))
    defs |= set(re.findall(r'^(?:const|final|var)\s+(?:[\w<>?,\s]+\s)?([a-zA-Z_]\w*)\s*=', s, re.M))
    defs |= set(re.findall(r'^typedef\s+([A-Z]\w*)', s, re.M))

def code_only(s):
    """Return only code characters (strings & comments removed), handling
    nested ${...} interpolation, raw and triple-quoted strings."""
    out = []
    i, n = 0, len(s)
    stack = [('code', 0)]  # ('code', depth) | ('str', quote, raw)
    while i < n:
        top = stack[-1]
        c = s[i]
        if top[0] == 'code':
            if s.startswith('//', i):
                j = s.find('\n', i); i = n if j < 0 else j; continue
            if s.startswith('/*', i):
                j = s.find('*/', i + 2); i = n if j < 0 else j + 2; continue
            raw = False
            if c == 'r' and i + 1 < n and s[i+1] in '\'"' and (i == 0 or not (s[i-1].isalnum() or s[i-1] == '_')):
                raw = True; i += 1; c = s[i]
            if c in '\'"':
                q = s[i:i+3] if s[i:i+3] in ("'''", '"""') else c
                stack.append(('str', q, raw)); i += len(q); continue
            if len(stack) > 1 and c == '{':
                stack[-1] = ('code', top[1] + 1)
            elif len(stack) > 1 and c == '}':
                if top[1] == 0:
                    stack.pop(); i += 1; continue
                stack[-1] = ('code', top[1] - 1)
            out.append(c); i += 1
        else:
            _, q, raw = top
            if not raw and c == '\\':
                i += 2; continue
            if s.startswith(q, i):
                stack.pop(); i += len(q); continue
            if not raw and c == '$' and i + 1 < n and s[i+1] == '{':
                stack.append(('code', 0)); i += 2; continue
            i += 1
    return ''.join(out)

for f, s in src.items():
    for imp in re.findall(r"^import\s+'([^']+)'", s, re.M):
        if imp.startswith('package:'):
            pk = imp.split(':')[1].split('/')[0]
            if pk == 'ame_smart_fitness_ai':
                if not (lib / imp.split('/', 1)[1]).exists(): errors.append(f'{f}: missing {imp}')
            elif pk not in deps and pk not in sdk_pk:
                errors.append(f'{f}: package not in pubspec: {pk}')
        elif imp.startswith('dart:'):
            pass
        else:
            if not (f.parent / imp).resolve().exists():
                errors.append(f'{f}: unresolved import {imp}')
    st = code_only(s)
    for a, b in ['()', '[]', '{}']:
        if st.count(a) != st.count(b):
            errors.append(f'{f}: unbalanced {a}{b}: {st.count(a)} vs {st.count(b)}')
    # Capitalised constructors / types used with ( that are project-local candidates
    for name in set(re.findall(r'\b([A-Z][A-Za-z0-9]+(?:Screen|Tab|Engine|Service|Painter|Detail|Picker|Card|Tile|Grid|Field|Chart|Bars|Figure|Scope|State|Box|Db|Decision|Input|Rule|Counter|Record|Result|Recommendation|Log|Entry|Day|Policy|Table|Region|Report|Frame|Indicator|Prescription|Food|Nutrients|Landmark))\b', st)):
        if name not in defs and not name.startswith('_'):
            known_external = {'MapEntry','ConnectionState','LocationAccuracy','CircularProgressIndicator','DropdownButtonFormField','FittedBox','RefreshIndicator','CustomPainter','TimeOfDay','StatefulBuilder','LayoutBuilder','FutureBuilder','ListenableBuilder','SingleChildScrollView','AppLifecycleState','CameraImage','InputImage','TabBar','ScaffoldMessengerState','NavigatorState','FormState','TextEditingValue','BarChart','LineChart','HealthDataPoint','ScanResult','SpeechToText','FlutterTts','ImageLabeler','BarcodeScanner','PoseDetector','CameraController','ThemeData','TextScaler','AlertDialog','DataTable','ColorScheme','ExpansionTile','ListTile','SwitchListTile','CheckboxListTile','RadioListTile','ChoiceChip','FilterChip','ActionChip','InputChip','Chip','Card','GridView','PopupMenuItem','DropdownMenuItem','ButtonSegment','SegmentedButton','AppBar','Scaffold','StepState','TabBarView','BarChartData','LineChartData','FlTitlesData','FlGridData','FlBorderData','BarAreaData','AxisTitles','SideTitles','FlLine','FlSpot','BarChartGroupData','BarChartRodData','LineChartBarData','InheritedNotifier','PdfPageFormat','MultiPage','TextStyle','SnackBar','PosePainter','MaterialPageRoute','AnimatedBuilder','TextPainter','CustomPaint','StepCount','Position','LocationSettings','DeviceOrientation','PoseDetectorOptions','ImageLabelerOptions','InputImageMetadata','ImageFormatGroup','Database','Stopwatch','Timer','LocationPermission','InheritedWidget','PermissionStatus','NumericHealthValue','HealthConnectSdkStatus','HealthDataType','HealthDataAccess','Health','Guid','BluetoothDevice','BluetoothCharacteristic','DateTimeComponents','AndroidScheduleMode','NotificationDetails','AndroidNotificationDetails','DarwinNotificationDetails','InitializationSettings','AndroidInitializationSettings','DarwinInitializationSettings','UILocalNotificationDateInterpretation','FlutterLocalNotificationsPlugin','AndroidFlutterLocalNotificationsPlugin','TZDateTime','ImagePicker','ImageSource','XFile','Share','LaunchMode','SecretKey','AesGcm','Pbkdf2Hmac','SecretBox','Mac','Hmac','Sha256','FlutterSecureStorage','ZipEncoder','ZipDecoder','Archive','ArchiveFile','Font','Document','Header','Paragraph','TableHelper','Directionality','RRect','Rect','Offset','Size','Radius','Paint','Canvas','Path','TextSpan','Curves','Duration','DateTime','Uri','File','Directory','Uint8List','ByteData','StreamController','StreamSubscription','Completer','Future','Stream','Random','Map','List','Set','String','Iterable','JsonEncoder','Exception','StateError','ArgumentError','FormatException','SocketException','RegExp'}
            if name not in known_external:
                errors.append(f'{f}: possibly undefined {name}')
print('\n'.join(errors) if errors else 'OK')
print(f'{len(files)} files checked', file=sys.stderr)
sys.exit(1 if errors else 0)
