#!/usr/bin/env bash
# Baut einmal und verpackt alle Linux-Formate: DEB, RPM, AppImage und die Plasmoid-Datei (ab 0.5.1).
# Für Linux Mint, Ubuntu und Fedora zugleich am besten in Ubuntu 22.04 ausführen (build_in_container.sh).
source "$(dirname "$0")/common.sh"
ensure_bundle "$@"
# ab 0.7.0: Ein Fehler in einem Format bricht die anderen nicht ab; am Ende steht, was fehlt.
FAILED=()
step() {
  local name="$1"; shift
  echo; echo "== $name"
  if ! "$@"; then FAILED+=("$name"); echo "!! $name fehlgeschlagen"; fi
}
step DEB packaging/linux/build_deb.sh --no-build
if command -v rpmbuild >/dev/null; then
  step RPM packaging/linux/build_rpm.sh --no-build
else
  echo "rpmbuild fehlt – RPM übersprungen (Ubuntu: sudo apt install rpm, Fedora: sudo dnf install rpm-build)"
  FAILED+=("RPM (rpmbuild fehlt)")
fi
step AppImage packaging/linux/build_appimage.sh --no-build
step Plasmoid packaging/linux/build_plasmoid.sh
echo
ls -1 dist/
if ((${#FAILED[@]})); then
  echo; echo "Nicht gebaut: ${FAILED[*]}"
  exit 1
fi
