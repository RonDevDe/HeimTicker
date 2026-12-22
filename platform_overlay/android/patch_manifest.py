#!/usr/bin/env python3
"""Ergänzt das von 'flutter create' erzeugte AndroidManifest um Internet-Recht, App-Namen „HeimTicker“ und das Startbildschirm-Widget.
Mehrfaches Ausführen ist unschädlich."""
import re
import sys
from pathlib import Path

path = Path(sys.argv[1] if len(sys.argv) > 1 else "android/app/src/main/AndroidManifest.xml")
text = path.read_text(encoding="utf-8")

PERM = '<uses-permission android:name="android.permission.INTERNET"/>'
WIDGET = """
        <!-- HeimTicker: Startbildschirm-Widget -->
        <receiver android:name=".TvlWidgetProvider" android:exported="false">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/tvl_widget_info" />
        </receiver>
        <activity android:name=".TvlWidgetConfigActivity" android:exported="true"
            android:theme="@android:style/Theme.Material.Light.Dialog">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_CONFIGURE" />
            </intent-filter>
        </activity>
"""

if "android.permission.INTERNET" not in text:
    i = text.index(">", text.index("<manifest")) + 1
    text = text[:i] + "\n    " + PERM + text[i:]
# url_launcher (ab 0.3.0): Android 11+ braucht eine Paketsichtbarkeit für Browser-Links.
VIEW = """        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
"""
if 'android:scheme="https"' not in text:
    if "<queries>" in text:
        i = text.index("<queries>") + len("<queries>")
        text = text[:i] + "\n" + VIEW.rstrip("\n") + text[i:]
    else:
        i = text.rindex("</manifest>")
        text = text[:i] + "    <queries>\n" + VIEW + "    </queries>\n" + text[i:]
# App-Name im Launcher (ab 0.4.2): HeimTicker statt des Projektnamens
text = re.sub(r'android:label="[^"]*"', 'android:label="HeimTicker"', text, count=1)
# Datenschutz (ab 0.9.0): keine Android-Sicherung der App-Daten (Google-Konto, adb backup, Geräteübertragung)
m = re.search(r"<application\b[^>]*>", text)
if m and "android:allowBackup" not in m.group(0):
    tag = m.group(0)
    new = tag[:-1].rstrip() + ('\n        android:allowBackup="false"\n        android:fullBackupContent="false"'
                                 '\n        android:dataExtractionRules="@xml/data_extraction_rules">')
    text = text.replace(tag, new, 1)
if "TvlWidgetProvider" not in text:
    i = text.rindex("</application>")
    text = text[:i] + WIDGET.lstrip("\n") + "    " + text[i:]
path.write_text(text, encoding="utf-8")
print(f"Manifest ergänzt: {path}")
