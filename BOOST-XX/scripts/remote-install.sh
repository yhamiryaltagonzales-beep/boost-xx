#!/bin/bash
# Instalación con un solo comando (descarga el DMG de la última release de GitHub):
#   curl -fsSL https://raw.githubusercontent.com/TU_USUARIO/boost-xx/main/scripts/remote-install.sh | bash
set -e
REPO="${BOOSTXX_REPO:-TU_USUARIO/boost-xx}"
[ "$(uname)" = "Darwin" ] || { echo "Solo macOS"; exit 1; }
TMP=$(mktemp -d); trap 'hdiutil detach "$TMP/mnt" -quiet 2>/dev/null; rm -rf "$TMP"' EXIT
echo "▶ Descargando BOOST-XX.dmg…"
curl -fL "https://github.com/$REPO/releases/latest/download/BOOST-XX.dmg" -o "$TMP/BOOST-XX.dmg"
mkdir "$TMP/mnt"; hdiutil attach "$TMP/BOOST-XX.dmg" -mountpoint "$TMP/mnt" -nobrowse -quiet
cd "$TMP/mnt" && bash install.command
