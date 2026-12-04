#!/usr/bin/env python3
"""Patch the Android project produced by `flutter create` with everything this
app needs. Idempotent; works with Kotlin (build.gradle.kts) and Groovy
templates. Run from the app root after `flutter create --platforms=android .`"""
import pathlib, re, sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else '.')
app = root / 'android' / 'app'
man = app / 'src' / 'main' / 'AndroidManifest.xml'
if not man.exists():
    sys.exit('AndroidManifest.xml not found — run flutter create first')

PERMS = [
    'android.permission.INTERNET',
    'android.permission.CAMERA',
    'android.permission.RECORD_AUDIO',
    'android.permission.ACTIVITY_RECOGNITION',
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.POST_NOTIFICATIONS',
    'android.permission.RECEIVE_BOOT_COMPLETED',
    'android.permission.VIBRATE',
    'android.permission.BLUETOOTH_CONNECT',
    'android.permission.health.READ_STEPS',
    'android.permission.health.READ_HEART_RATE',
    'android.permission.health.READ_RESTING_HEART_RATE',
    'android.permission.health.READ_SLEEP',
]
EXTRA = '''    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30"/>
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30"/>
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation"/>
    <uses-feature android:name="android.hardware.camera" android:required="false"/>
    <uses-feature android:name="android.hardware.bluetooth_le" android:required="false"/>
    <uses-feature android:name="android.hardware.sensor.stepcounter" android:required="false"/>
    <queries>
        <package android:name="com.google.android.apps.healthdata"/>
        <intent><action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"/></intent>
        <intent><action android:name="android.speech.RecognitionService"/></intent>
        <intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>
        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent>
        <intent><action android:name="android.intent.action.DIAL"/><data android:scheme="tel"/></intent>
        <intent><action android:name="android.intent.action.SENDTO"/><data android:scheme="sms"/></intent>
    </queries>
'''
APP_EXTRA = '''        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
        <activity-alias android:name="ViewPermissionUsageActivity" android:exported="true"
            android:targetActivity=".MainActivity" android:permission="android.permission.START_VIEW_PERMISSION_USAGE">
            <intent-filter>
                <action android:name="android.intent.action.VIEW_PERMISSION_USAGE"/>
                <category android:name="android.intent.category.HEALTH_PERMISSIONS"/>
            </intent-filter>
        </activity-alias>
'''
m = man.read_text()
if 'AME-PATCHED' not in m:
    perms = ''.join(f'    <uses-permission android:name="{p}"/>\n' for p in PERMS)
    m = m.replace('<application', '<!-- AME-PATCHED -->\n' + perms + EXTRA + '    <application', 1)
    m = re.sub(r'android:label="[^"]*"', 'android:label="AME Smart Fitness AI"', m, count=1)
    # Health Connect permission rationale on the main activity
    m = m.replace('</activity>', '''    <intent-filter>
                <action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"/>
            </intent-filter>
        </activity>''', 1)
    m = m.replace('</application>', APP_EXTRA + '    </application>', 1)
    man.write_text(m)
    print('manifest patched')

# MainActivity → FlutterFragmentActivity (required by the health plugin)
for f in (app / 'src' / 'main').rglob('MainActivity.kt'):
    s = f.read_text()
    if 'FlutterFragmentActivity' not in s:
        s = s.replace('io.flutter.embedding.android.FlutterActivity', 'io.flutter.embedding.android.FlutterFragmentActivity')
        s = s.replace(': FlutterActivity()', ': FlutterFragmentActivity()')
        f.write_text(s); print('MainActivity patched')

kts = app / 'build.gradle.kts'
groovy = app / 'build.gradle'
if kts.exists():
    s = kts.read_text()
    if 'AME-PATCHED' not in s:
        s = re.sub(r'minSdk\s*=\s*[^\n]+', 'minSdk = 26', s, count=1)
        s = s.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
        s = 'import java.util.Properties\nimport java.io.FileInputStream\n// AME-PATCHED\n' + s
        s = s.replace('android {', '''val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) keystoreProperties.load(FileInputStream(keystorePropertiesFile))

android {
    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }''', 1)
        s = s.replace('signingConfig = signingConfigs.getByName("debug")',
                      'signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")')
        s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
        kts.write_text(s); print('build.gradle.kts patched')
elif groovy.exists():
    s = groovy.read_text()
    if 'AME-PATCHED' not in s:
        s = re.sub(r'minSdk(?:Version)?\s*(?:=\s*)?[^\n]+', 'minSdk = 26', s, count=1)
        s = s.replace('compileOptions {', 'compileOptions {\n        coreLibraryDesugaringEnabled true', 1)
        s = '// AME-PATCHED\n' + s.replace('android {', '''def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) { keystoreProperties.load(new FileInputStream(keystorePropertiesFile)) }

android {
    signingConfigs {
        release {
            if (keystorePropertiesFile.exists()) {
                keyAlias keystoreProperties['keyAlias']
                keyPassword keystoreProperties['keyPassword']
                storeFile file(keystoreProperties['storeFile'])
                storePassword keystoreProperties['storePassword']
            }
        }
    }''', 1)
        s = s.replace('signingConfig = signingConfigs.debug', 'signingConfig = keystorePropertiesFile.exists() ? signingConfigs.release : signingConfigs.debug')
        s = s.replace('signingConfig signingConfigs.debug', 'signingConfig keystorePropertiesFile.exists() ? signingConfigs.release : signingConfigs.debug')
        s += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
        groovy.write_text(s); print('build.gradle patched')
else:
    sys.exit('app build.gradle not found')

# iOS usage strings (only if the ios folder exists)
plist = root / 'ios' / 'Runner' / 'Info.plist'
if plist.exists():
    p = plist.read_text()
    if 'NSCameraUsageDescription' not in p:
        keys = {
            'NSCameraUsageDescription': 'Camera is used on-device to analyse your exercise form. Nothing is recorded or uploaded.',
            'NSMicrophoneUsageDescription': 'Microphone is used for voice commands during workouts.',
            'NSSpeechRecognitionUsageDescription': 'Speech recognition is used for hands-free workout commands.',
            'NSMotionUsageDescription': 'Motion data is used to count steps.',
            'NSLocationWhenInUseUsageDescription': 'Location is used to measure distance of outdoor walks and runs.',
            'NSBluetoothAlwaysUsageDescription': 'Bluetooth connects to heart-rate straps and watches.',
            'NSPhotoLibraryUsageDescription': 'Choose a photo for posture or food logging.',
            'NSHealthShareUsageDescription': 'Read steps, sleep and heart rate you choose to share.',
        }
        add = ''.join(f'\t<key>{k}</key>\n\t<string>{v}</string>\n' for k, v in keys.items())
        plist.write_text(p.replace('<dict>', '<dict>\n' + add, 1)); print('Info.plist patched')
print('done')
