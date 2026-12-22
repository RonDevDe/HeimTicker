#!/usr/bin/env python3
"""Setzt die Android-Mindestversion auf API 24 (Android 7.0), falls niedriger – nötig für webview_flutter
(eingebetteter Online-Chart, ab 0.3.0). Funktioniert für build.gradle und build.gradle.kts; mehrfach ausführbar."""
import re
import sys
from pathlib import Path

base = Path(sys.argv[1] if len(sys.argv) > 1 else "android/app")
for name in ("build.gradle.kts", "build.gradle"):
    p = base / name
    if not p.exists():
        continue
    t = p.read_text(encoding="utf-8")
    if "hometicker-minSdk" in t or "tvlight-minSdk" in t:
        print(f"{p}: bereits angepasst")
        break
    if name.endswith(".kts"):
        t2 = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = maxOf(flutter.minSdkVersion, 24) // hometicker-minSdk", t)
    else:
        t2 = re.sub(r"minSdk(?:Version)?\s+flutter\.minSdkVersion",
                    "minSdkVersion Math.max(flutter.minSdkVersion, 24) // hometicker-minSdk", t)
    if t2 == t:
        print(f"{p}: keine Zeile 'minSdk = flutter.minSdkVersion' gefunden – bitte minSdk 24 von Hand setzen")
    else:
        p.write_text(t2, encoding="utf-8")
        print(f"{p}: minSdk mindestens 24")
    break
