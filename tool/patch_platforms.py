"""CI'da `flutter create` sonrası platform dosyalarını Pikselhane'ye göre ayarlar."""
import base64
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
icons = json.load(open(os.path.join(ROOT, 'tool', 'icons.json')))


def rw(path, fn):
    full = os.path.join(ROOT, path)
    if not os.path.exists(full):
        print('yok:', path)
        return
    s = open(full, encoding='utf-8').read()
    n = fn(s)
    open(full, 'w', encoding='utf-8').write(n)
    print('güncellendi:', path)


def write_bin(path, b64):
    full = os.path.join(ROOT, path)
    if not os.path.isdir(os.path.dirname(full)):
        return
    open(full, 'wb').write(base64.b64decode(b64))
    print('simge:', path)


# ---------- Android ----------
PERMS = '''    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />
    <uses-permission android:name="android.permission.READ_MEDIA_VIDEO" />
    <uses-permission android:name="android.permission.READ_MEDIA_VISUAL_USER_SELECTED" />
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />
    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29" />
    <uses-permission android:name="android.permission.ACCESS_MEDIA_LOCATION" />
'''


def manifest(s):
    if 'READ_MEDIA_IMAGES' not in s:
        s = s.replace('<application', PERMS + '    <application', 1)
    s = re.sub(r'android:label="[^"]*"', 'android:label="Pikselhane"', s, count=1)
    if 'requestLegacyExternalStorage' not in s:
        s = s.replace('<application', '<application\n        android:requestLegacyExternalStorage="true"', 1)
    return s


rw('android/app/src/main/AndroidManifest.xml', manifest)

for d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']:
    write_bin(f'android/app/src/main/res/mipmap-{d}/ic_launcher.png', icons[d])


def gradle_kts(s):
    s = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24', s)
    return s


rw('android/app/build.gradle.kts', gradle_kts)
rw('android/app/build.gradle', lambda s: re.sub(r'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 24', s))

# ---------- Windows ----------
rw('windows/runner/main.cpp', lambda s: s.replace('L"pikselhane"', 'L"Pikselhane"'))


def rc(s):
    s = s.replace('"FileDescription", "pikselhane"', '"FileDescription", "Pikselhane"')
    s = s.replace('"ProductName", "pikselhane"', '"ProductName", "Pikselhane"')
    return s


rw('windows/runner/Runner.rc', rc)
write_bin('windows/runner/resources/app_icon.ico', icons['ico'])
print('tamam')
