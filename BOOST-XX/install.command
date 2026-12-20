#!/bin/bash
# Instalador de BOOST XX. Doble clic o: bash install.command
set -e
cd "$(dirname "$0")"
say() { printf "\n\033[1;34m▶ %s\033[0m\n" "$1"; }
fail() { printf "\n\033[1;31m✗ %s\033[0m\n" "$1"; exit 1; }
say "BOOST XX · instalación"
[ "$(uname)" = "Darwin" ] || fail "Esto solo funciona en macOS."
VER=$(sw_vers -productVersion); MAJOR=${VER%%.*}
[ "$MAJOR" -ge 11 ] 2>/dev/null || fail "Se requiere macOS 11 o superior (detectado $VER)."
echo "  macOS $VER · $(uname -m) · OK"
SRC=""
for c in "./BOOST-XX.app" "./build/BOOST-XX.app"; do [ -d "$c" ] && SRC="$c" && break; done
if [ -z "$SRC" ]; then
  if [ -f scripts/build.sh ] && command -v swiftc >/dev/null; then say "No hay .app precompilada: compilando desde el código fuente"; bash scripts/build.sh; SRC="build/BOOST-XX.app"
  else fail "No encuentro BOOST-XX.app. Usa el .dmg de la release (o instala las Command Line Tools y vuelve a ejecutar)."; fi
fi
say "Verificando archivos"
for f in Contents/MacOS/BoostXX Contents/MacOS/boostxx-helper Contents/Info.plist; do [ -e "$SRC/$f" ] || fail "Paquete incompleto: falta $f"; done
echo "  paquete completo"
say "Instalando en /Applications"
if [ -d /Applications/BOOST-XX.app ]; then pkill -x BoostXX 2>/dev/null || true; rm -rf /Applications/BOOST-XX.app 2>/dev/null || sudo rm -rf /Applications/BOOST-XX.app; fi
ditto "$SRC" /Applications/BOOST-XX.app 2>/dev/null || sudo ditto "$SRC" /Applications/BOOST-XX.app
say "Configurando permisos"
xattr -dr com.apple.quarantine /Applications/BOOST-XX.app 2>/dev/null || true
chmod 755 /Applications/BOOST-XX.app/Contents/MacOS/BoostXX /Applications/BOOST-XX.app/Contents/MacOS/boostxx-helper
codesign --verify --deep /Applications/BOOST-XX.app 2>/dev/null && echo "  firma verificada" || echo "  (firma ad-hoc: normal)"
say "✓ Instalación terminada. Abriendo BOOST XX…"
echo "  Nota: el control de ventiladores pedirá tu contraseña de administrador solo cuando lo actives."
open /Applications/BOOST-XX.app
